import Foundation

@MainActor
protocol AudioEngine: AnyObject {
    var onEnded: (() async -> Void)? { get set }
    var onPositionChanged: ((TimeInterval) -> Void)? { get set }
    var onPlaybackFailed: ((String) async -> Void)? { get set }
    var onSystemPause: (() -> Void)? { get set }
    var duration: TimeInterval { get }
    var position: TimeInterval { get }
    var volume: Float { get set }
    var playbackRate: Float { get set }
    var isPlaying: Bool { get }

    func load(url: URL) async throws
    func preload(url: URL)
    func play()
    func pause()
    func seek(to position: TimeInterval)
    func unload()
    func applyEqualizer(_ settings: EqualizerSettings)
}

extension AudioEngine {
    var onPlaybackFailed: ((String) async -> Void)? {
        get { nil }
        set {}
    }
    var onSystemPause: (() -> Void)? {
        get { nil }
        set {}
    }
    var playbackRate: Float {
        get { 1.0 }
        set {}
    }
    func preload(url: URL) {}
    func applyEqualizer(_ settings: EqualizerSettings) {}
}
