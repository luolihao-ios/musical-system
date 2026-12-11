import Foundation
import StoreKit
import UIKit

/// 在应用生命周期内的积极互动节点适时弹出系统原生 App Store 评分弹窗（StoreKit 2 `AppStore.requestReview`）。
/// 遵循苹果规范：冷启动不打断、弹窗期间不叠加、单会话最多一次、同版本不重复打扰、冷却期 60 天。
@MainActor
final class AppReviewPromptManager {
    static let shared = AppReviewPromptManager()
    static let appStoreWriteReviewURL = URL(string: "https://apps.apple.com/app/id6806107359?action=write-review")!

    private static let launchCountKey = "review.prompt.launchCount"
    private static let playCountKey = "review.prompt.playCount"
    private static let lastPromptDateKey = "review.prompt.lastDate"
    private static let lastPromptVersionKey = "review.prompt.lastVersion"

    private static let cooldownInterval: TimeInterval = 60 * 24 * 3600
    private static let minSessionUptime: TimeInterval = 20

    private let defaults: UserDefaults
    private var sessionStartDate: Date
    private var hasRecordedLaunch = false
    private var hasPromptedThisSession = false
    private var lastCountedTrackID: String?
    private var pendingPromptTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, sessionStartDate: Date = .now) {
        self.defaults = defaults
        self.sessionStartDate = sessionStartDate
    }

    var launchCount: Int {
        defaults.integer(forKey: Self.launchCountKey)
    }

    var playCount: Int {
        defaults.integer(forKey: Self.playCountKey)
    }

    func recordAppLaunch(now: Date = .now) {
        guard !hasRecordedLaunch else { return }
        hasRecordedLaunch = true
        sessionStartDate = now
        defaults.set(launchCount + 1, forKey: Self.launchCountKey)
    }

    func recordTrackPlayed(trackID: String?) {
        guard let trackID, !trackID.isEmpty, trackID != lastCountedTrackID else { return }
        lastCountedTrackID = trackID
        defaults.set(playCount + 1, forKey: Self.playCountKey)
    }

    func shouldPrompt(
        now: Date = .now,
        currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.4",
        isFavoriteMoment: Bool = false
    ) -> Bool {
        guard !hasPromptedThisSession else { return false }
        guard now.timeIntervalSince(sessionStartDate) >= Self.minSessionUptime else { return false }

        if let lastVersion = defaults.string(forKey: Self.lastPromptVersionKey),
           lastVersion == currentVersion {
            return false
        }
        let lastTimestamp = defaults.double(forKey: Self.lastPromptDateKey)
        if lastTimestamp > 0 {
            let lastDate = Date(timeIntervalSince1970: lastTimestamp)
            if now.timeIntervalSince(lastDate) < Self.cooldownInterval {
                return false
            }
        }

        if isFavoriteMoment {
            return playCount >= 1 || launchCount >= 2
        }
        return playCount >= 3 || (launchCount >= 2 && playCount >= 1)
    }

    func markPromptRequested(
        now: Date = .now,
        currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.4"
    ) {
        hasPromptedThisSession = true
        defaults.set(now.timeIntervalSince1970, forKey: Self.lastPromptDateKey)
        defaults.set(currentVersion, forKey: Self.lastPromptVersionKey)
    }

    /// 在非打断时机延迟触发系统原生五星评分弹窗（自动避开 TestFlight 外的系统弹窗叠加）。
    func schedulePromptIfEligible(
        delaySeconds: Double = 1.2,
        isFavoriteMoment: Bool = false,
        canPresent: @escaping @MainActor () -> Bool = { true }
    ) {
        guard shouldPrompt(isFavoriteMoment: isFavoriteMoment) else { return }
        pendingPromptTask?.cancel()
        pendingPromptTask = Task { @MainActor [weak self] in
            if delaySeconds > 0 {
                try? await Task.sleep(for: .seconds(delaySeconds))
            }
            guard let self, !Task.isCancelled else { return }
            guard canPresent(), self.shouldPrompt(isFavoriteMoment: isFavoriteMoment) else { return }
            self.requestNativeReview()
        }
    }

    func requestNativeReview() {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }
        markPromptRequested()
        AppStore.requestReview(in: windowScene)
    }
}
