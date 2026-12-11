import XCTest
@testable import LocalMusicPlayer

@MainActor
final class ProEntitlementStoreTests: XCTestCase {
    func testMonthlySubscriptionGatesAllProFeaturesAndPersists() {
        let suite = "ProEntitlementTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ProEntitlementStore(defaults: defaults)
        XCTAssertEqual(ProEntitlementStore.monthlySubscriptionProductID, "com.luolihao.musicalsystem.pro.monthly")
        XCTAssertEqual(ProFeature.allCases.count, 6)
        XCTAssertFalse(store.isPro)
        for feature in ProFeature.allCases {
            XCTAssertFalse(store.canUse(feature))
        }

        store.applyEntitlement(true)
        let reloaded = ProEntitlementStore(defaults: defaults)
        XCTAssertTrue(reloaded.isPro)
        for feature in ProFeature.allCases {
            XCTAssertTrue(reloaded.canUse(feature))
        }
        XCTAssertEqual(ProEntitlementStore.freeCustomPlaylistLimit, 3)
    }

    func testAccentPaletteFallsBackToTealWhenNotPro() {
        XCTAssertEqual(PlayerAccentPalette.resolved(rawValue: "indigo", isPro: false), .teal)
        XCTAssertEqual(PlayerAccentPalette.resolved(rawValue: "indigo", isPro: true), .indigo)
        XCTAssertEqual(PlayerAccentPalette.resolved(rawValue: "teal", isPro: false), .teal)
        XCTAssertTrue(PlayerVisualMode.cassette.requiresPro)
        XCTAssertFalse(PlayerVisualMode.cover.requiresPro)
        XCTAssertFalse(PlayerVisualMode.vinyl.requiresPro)
        XCTAssertFalse(PlayerVisualMode.classic.requiresPro)
    }

    func testAppReviewPromptTimingAndCooldownRules() {
        let suite = "AppReviewPromptTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let manager = AppReviewPromptManager(defaults: defaults, sessionStartDate: start)
        manager.recordAppLaunch(now: start)
        manager.recordTrackPlayed(trackID: "t1")
        manager.recordTrackPlayed(trackID: "t2")
        manager.recordTrackPlayed(trackID: "t3")

        // 冷启动前 20 秒内不打断
        XCTAssertFalse(manager.shouldPrompt(now: start.addingTimeInterval(5), currentVersion: "0.2.4"))
        // 超过 20 秒且累计播放 3 首后允许弹出
        XCTAssertTrue(manager.shouldPrompt(now: start.addingTimeInterval(30), currentVersion: "0.2.4"))

        // 本会话已弹过不再重复弹
        manager.markPromptRequested(now: start.addingTimeInterval(30), currentVersion: "0.2.4")
        XCTAssertFalse(manager.shouldPrompt(now: start.addingTimeInterval(100), currentVersion: "0.2.4"))

        // 新会话同版本不重复打扰
        let nextSession = AppReviewPromptManager(defaults: defaults, sessionStartDate: start.addingTimeInterval(3600))
        XCTAssertFalse(nextSession.shouldPrompt(now: start.addingTimeInterval(3700), currentVersion: "0.2.4"))

        // 新版本但在 60 天冷却期内不打扰
        XCTAssertFalse(nextSession.shouldPrompt(now: start.addingTimeInterval(30 * 86_400), currentVersion: "0.3.0"))

        // 超过 60 天且升级新版本后恢复资格
        let afterCooldown = start.addingTimeInterval(65 * 86_400)
        let matureSession = AppReviewPromptManager(defaults: defaults, sessionStartDate: afterCooldown)
        XCTAssertTrue(matureSession.shouldPrompt(now: afterCooldown.addingTimeInterval(25), currentVersion: "0.3.0"))
    }
}
