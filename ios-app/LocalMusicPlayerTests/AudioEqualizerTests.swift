import XCTest
@testable import LocalMusicPlayer

@MainActor
final class AudioEqualizerTests: XCTestCase {
    func testEqualizerSettingsClampingAndPresets() {
        let settings = EqualizerSettings(
            isEnabled: true,
            preset: .custom,
            gains: [-25, 0, 18],
            playbackRate: 5.0
        )
        XCTAssertEqual(settings.gains.count, 10)
        XCTAssertEqual(settings.gains[0], -12)
        XCTAssertEqual(settings.gains[2], 12)
        XCTAssertEqual(settings.gains[9], 0)
        XCTAssertEqual(settings.playbackRate, 2.0)

        let lowRate = EqualizerSettings(playbackRate: 0.1)
        XCTAssertEqual(lowRate.playbackRate, 0.5)
        XCTAssertFalse(EqualizerPreset.flat.gains.contains { $0 != 0 })
        XCTAssertTrue(EqualizerPreset.bassBoost.gains.first! > 0)
    }

    func testBiquadDSPProcessesAudioSafelyWithinUnitRange() {
        var buffer = (0..<256).map { index in
            Float(sin(Double(index) * 0.15) * 0.8)
        }
        AudioEqualizerDSP.processBuffer(
            &buffer,
            gains: EqualizerPreset.rock.gains,
            sampleRate: 44_100
        )
        XCTAssertTrue(buffer.allSatisfy { $0.isFinite && $0 >= -1.0 && $0 <= 1.0 })
    }

    func testEqualizerStorePersistsAndResets() {
        let suite = "EqualizerStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = EqualizerStore(defaults: defaults)
        store.selectPreset(.vocal)
        store.setPlaybackRate(1.25)

        let reloaded = EqualizerStore(defaults: defaults)
        XCTAssertEqual(reloaded.settings.preset, .vocal)
        XCTAssertTrue(reloaded.settings.isEnabled)
        XCTAssertEqual(reloaded.settings.playbackRate, 1.25)

        reloaded.reset()
        XCTAssertFalse(reloaded.settings.isEnabled)
        XCTAssertEqual(reloaded.settings.playbackRate, 1.0)
    }
}
