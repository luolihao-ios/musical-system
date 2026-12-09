import AVFoundation
import Foundation

@MainActor
final class AVPlayerEngine: AudioEngine {
    var onEnded: (() async -> Void)?
    var onPositionChanged: ((TimeInterval) -> Void)?
    var onPlaybackFailed: ((String) async -> Void)?
    var onSystemPause: (() -> Void)?

    private let player = AVPlayer()
    private var periodicObserver: Any?
    private var completionObserver: NSObjectProtocol?
    private var stallObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var preloadedURL: URL?
    private var preloadedAsset: AVURLAsset?
    private var preloadedAt: Date?
    private var currentURL: URL?
    private var wantsPlaying = false
    private var wasPlayingBeforeInterruption = false
    private var lastValidPosition: TimeInterval = 0
    private var recoveryAttempts = 0
    private var loadGeneration = UUID()
    private var stallRecoveryTask: Task<Void, Never>?
    private var equalizerSettings: EqualizerSettings = EqualizerSettings()
    private weak var activeTapItem: AVPlayerItem?
    private var activeTapController: EqualizerTapController?

    init() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        player.automaticallyWaitsToMinimizeStalling = true

        periodicObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                guard let self else { return }
                let safe = seconds.isFinite ? max(seconds, 0) : 0
                if safe > 0 {
                    self.lastValidPosition = safe
                }
                self.onPositionChanged?(safe)
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let userInfo = notification.userInfo
            let typeRaw = userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleAudioInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw)
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleRouteChange(reasonRaw: reasonRaw)
            }
        }
    }

    isolated deinit {
        stallRecoveryTask?.cancel()
        if let periodicObserver {
            player.removeTimeObserver(periodicObserver)
        }
        removeItemObservers()
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
    }

    var duration: TimeInterval {
        let seconds = player.currentItem?.duration.seconds ?? 0
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    var position: TimeInterval {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    var volume: Float {
        get { player.volume }
        set { player.volume = min(max(newValue, 0), 1) }
    }

    var playbackRate: Float {
        get { EqualizerSettings.clampedRate(player.defaultRate) }
        set {
            let clamped = EqualizerSettings.clampedRate(newValue)
            player.defaultRate = clamped
            if wantsPlaying {
                player.rate = clamped
            }
        }
    }

    var isPlaying: Bool {
        player.timeControlStatus == .playing
    }

    func preload(url: URL) {
        guard !url.isFileURL, preloadedURL != url else { return }
        let asset = makeURLAsset(for: url)
        preloadedURL = url
        preloadedAsset = asset
        preloadedAt = Date()
        Task(priority: .utility) {
            _ = try? await asset.load(.isPlayable)
        }
    }

    func load(url: URL) async throws {
        guard !url.isFileURL || FileManager.default.fileExists(atPath: url.path) else {
            PlaybackDiagnostics.log("AVPlayer 找不到音频资源：\(url.path)")
            throw PlaybackError.invalidSource
        }
        PlaybackDiagnostics.log("AVPlayer 准备加载：\(url.path)")
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        removeItemObservers()

        currentURL = url
        wantsPlaying = false
        lastValidPosition = 0
        recoveryAttempts = 0
        let generation = UUID()
        loadGeneration = generation

        let item = makePlayerItem(for: url, allowPreload: true)
        player.replaceCurrentItem(with: item)
        attachItemObservers(to: item, generation: generation)

        do {
            let playable = try await item.asset.load(.isPlayable)
            guard playable else { throw PlaybackError.invalidSource }
        } catch {
            PlaybackDiagnostics.log(
                "AVPlayer 资源不可播放：\(url.path)，错误=\(error.localizedDescription)"
            )
            // 旧网络请求失败不能卸载用户刚切换到的新资源。
            if player.currentItem === item { player.replaceCurrentItem(with: nil) }
            throw error
        }

        guard loadGeneration == generation, player.currentItem === item else { return }
        await applyAudioMixIfNeeded(to: item, generation: generation)
        PlaybackDiagnostics.log("AVPlayer 资源可播放：\(url.path)")
    }

    func play() {
        try? AVAudioSession.sharedInstance().setActive(true)
        wantsPlaying = true
        let targetRate = EqualizerSettings.clampedRate(equalizerSettings.playbackRate)
        player.defaultRate = targetRate
        player.play()
        if targetRate != 1.0 {
            player.rate = targetRate
        }
    }

    func pause() {
        wantsPlaying = false
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        player.pause()
    }

    func seek(to position: TimeInterval) {
        let clamped = max(position, 0)
        lastValidPosition = clamped
        player.seek(
            to: CMTime(
                seconds: clamped,
                preferredTimescale: 600
            ),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    func unload() {
        wantsPlaying = false
        stallRecoveryTask?.cancel()
        stallRecoveryTask = nil
        player.pause()
        currentURL = nil
        preloadedURL = nil
        preloadedAsset = nil
        preloadedAt = nil
        removeItemObservers()
        activeTapItem = nil
        activeTapController = nil
        player.replaceCurrentItem(with: nil)
    }

    func applyEqualizer(_ settings: EqualizerSettings) {
        equalizerSettings = settings
        let targetRate = EqualizerSettings.clampedRate(settings.playbackRate)
        player.defaultRate = targetRate
        if wantsPlaying && isPlaying {
            player.rate = targetRate
        }
        guard let item = player.currentItem else { return }
        // 若当前曲目已挂接 Tap，原地零延迟刷新参数，切音效立刻生效
        if activeTapItem === item, let controller = activeTapController {
            controller.update(settings: settings)
            return
        }
        guard settings.hasActiveEQ else {
            item.audioMix = nil
            return
        }
        let generation = loadGeneration
        Task { [weak self] in
            await self?.applyAudioMixIfNeeded(to: item, generation: generation)
        }
    }

    private func makePlayerItem(for url: URL, allowPreload: Bool) -> AVPlayerItem {
        let item: AVPlayerItem
        if url.isFileURL {
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            item = AVPlayerItem(asset: asset)
        } else if allowPreload,
                  preloadedURL == url,
                  let cachedAsset = preloadedAsset,
                  let preloadedAt,
                  Date().timeIntervalSince(preloadedAt) <= 90 {
            item = AVPlayerItem(asset: cachedAsset)
            preloadedURL = nil
            preloadedAsset = nil
            self.preloadedAt = nil
        } else {
            if preloadedURL == url {
                preloadedURL = nil
                preloadedAsset = nil
                self.preloadedAt = nil
            }
            item = AVPlayerItem(asset: makeURLAsset(for: url))
        }
        if !url.isFileURL {
            item.preferredForwardBufferDuration = 30
        }
        item.audioTimePitchAlgorithm = .spectral
        return item
    }

    private func makeURLAsset(for url: URL) -> AVURLAsset {
        if let headers = StreamAuthRegistry.shared.headers(for: url), !headers.isEmpty {
            return AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }
        return AVURLAsset(url: url)
    }

    private func attachItemObservers(to item: AVPlayerItem, generation: UUID) {
        completionObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.loadGeneration == generation, self.player.currentItem === item else { return }
                self.stallRecoveryTask?.cancel()
                self.stallRecoveryTask = nil
                await self.onEnded?()
            }
        }

        stallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handlePlaybackStall(for: item, generation: generation)
            }
        }

        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let reason = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                ?? "Playback failed"
            Task { @MainActor [weak self] in
                self?.handlePlaybackError(reason, for: item, generation: generation)
            }
        }
    }

    private func removeItemObservers() {
        for observer in [completionObserver, stallObserver, failedObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
        completionObserver = nil
        stallObserver = nil
        failedObserver = nil
    }

    private func applyAudioMixIfNeeded(to item: AVPlayerItem, generation: UUID) async {
        if activeTapItem === item, let controller = activeTapController {
            controller.update(settings: equalizerSettings)
            return
        }
        // Pro 用户播放时预先挂接实时均衡器通道，后续切换风格预设零延迟即时听感变化
        guard equalizerSettings.hasActiveEQ || ProEntitlementStore.cachedIsPro else {
            if loadGeneration == generation, player.currentItem === item {
                item.audioMix = nil
            }
            return
        }
        guard let built = await EqualizerAudioTap.makeAudioMix(for: item.asset, settings: equalizerSettings) else { return }
        guard loadGeneration == generation, player.currentItem === item else { return }
        activeTapItem = item
        activeTapController = built.controller
        built.controller.update(settings: equalizerSettings)
        item.audioMix = built.mix
    }

    private func handlePlaybackStall(for item: AVPlayerItem, generation: UUID) {
        guard loadGeneration == generation, player.currentItem === item else { return }
        PlaybackDiagnostics.log("AVPlayer 缓冲卡顿：pos=\(lastValidPosition)")
        stallRecoveryTask?.cancel()
        let stalledPosition = position
        stallRecoveryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self,
                  self.loadGeneration == generation,
                  self.player.currentItem === item,
                  self.wantsPlaying else { return }
            if self.player.timeControlStatus != .playing {
                try? AVAudioSession.sharedInstance().setActive(true)
                self.player.play()
            }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled,
                  self.loadGeneration == generation,
                  self.player.currentItem === item,
                  self.wantsPlaying else { return }
            let progressed = abs(self.position - stalledPosition) > 0.5
            if !progressed && self.player.timeControlStatus != .playing {
                await self.attemptStreamRecovery(reason: "Stream stalled")
            }
        }
    }

    private func handlePlaybackError(_ reason: String, for item: AVPlayerItem, generation: UUID) {
        guard loadGeneration == generation, player.currentItem === item else { return }
        PlaybackDiagnostics.log("AVPlayer 播放中断错误：\(reason)")
        Task { [weak self] in
            await self?.attemptStreamRecovery(reason: reason)
        }
    }

    private func attemptStreamRecovery(reason: String) async {
        guard wantsPlaying, let url = currentURL, !url.isFileURL else {
            if wantsPlaying {
                wantsPlaying = false
                await onPlaybackFailed?(reason)
            }
            return
        }
        guard recoveryAttempts < 2 else {
            PlaybackDiagnostics.log("AVPlayer 重试次数耗尽：\(reason)")
            wantsPlaying = false
            await onPlaybackFailed?(reason)
            return
        }

        recoveryAttempts += 1
        let resumeAt = max(0, lastValidPosition - 0.5)
        let generation = UUID()
        loadGeneration = generation
        PlaybackDiagnostics.log("AVPlayer 断流重连第 \(recoveryAttempts) 次，断点=\(resumeAt)")

        removeItemObservers()
        let recoveredItem = makePlayerItem(for: url, allowPreload: false)
        player.replaceCurrentItem(with: recoveredItem)
        attachItemObservers(to: recoveredItem, generation: generation)

        do {
            let playable = try await recoveredItem.asset.load(.isPlayable)
            guard playable else { throw PlaybackError.invalidSource }
            guard loadGeneration == generation, player.currentItem === recoveredItem else { return }
            await applyAudioMixIfNeeded(to: recoveredItem, generation: generation)
            if resumeAt > 0.5 {
                _ = await player.seek(
                    to: CMTime(seconds: resumeAt, preferredTimescale: 600),
                    toleranceBefore: .zero,
                    toleranceAfter: .zero
                )
            }
            guard loadGeneration == generation, player.currentItem === recoveredItem, wantsPlaying else { return }
            play()
        } catch {
            PlaybackDiagnostics.log("AVPlayer 重连失败：\(error.localizedDescription)")
            if loadGeneration == generation {
                wantsPlaying = false
                await onPlaybackFailed?(error.localizedDescription)
            }
        }
    }

    private func handleAudioInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            wasPlayingBeforeInterruption = wantsPlaying
            if wantsPlaying {
                wantsPlaying = false
                stallRecoveryTask?.cancel()
                stallRecoveryTask = nil
                onSystemPause?()
            }
        case .ended:
            let options = optionsRaw.map { AVAudioSession.InterruptionOptions(rawValue: $0) } ?? []
            if options.contains(.shouldResume) && wasPlayingBeforeInterruption {
                wasPlayingBeforeInterruption = false
                play()
            } else {
                wasPlayingBeforeInterruption = false
            }
        @unknown default:
            break
        }
    }

    private func handleRouteChange(reasonRaw: UInt?) {
        guard let reasonRaw,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
              reason == .oldDeviceUnavailable else {
            return
        }
        pause()
        onSystemPause?()
    }
}
