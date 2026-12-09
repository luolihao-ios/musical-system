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

    func testStylePresetsHaveHighContrastCurvesAndDistinctAcousticProfiles() {
        XCTAssertGreaterThanOrEqual(EqualizerPreset.bassBoost.gains[0], 11.0)
        XCTAssertLessThanOrEqual(EqualizerPreset.vocal.gains[0], -10.0)
        XCTAssertGreaterThanOrEqual(EqualizerPreset.vocal.gains[5], 10.0)
        XCTAssertGreaterThan(EqualizerPreset.classical.styleEffect.reverbMix, 0.2)
        XCTAssertGreaterThan(EqualizerPreset.rock.styleEffect.stereoWidth, 1.3)
        XCTAssertLessThan(EqualizerPreset.vocal.styleEffect.stereoWidth, 0.9)

        // 验证各风格预设处理同一波形后产生明显可测的频响差异且不产生 NaN/溢出
        let source: [Float] = (0..<512).map { index in
            let t = Double(index)
            let low = sin(t * 0.04) * 0.5
            let mid = sin(t * 0.45) * 0.35
            return Float(low + mid)
        }
        var bass = source
        var vocal = source
        AudioEqualizerDSP.processBuffer(&bass, gains: EqualizerPreset.bassBoost.gains, sampleRate: 44_100, styleEffect: EqualizerPreset.bassBoost.styleEffect)
        AudioEqualizerDSP.processBuffer(&vocal, gains: EqualizerPreset.vocal.gains, sampleRate: 44_100, styleEffect: EqualizerPreset.vocal.styleEffect)
        XCTAssertTrue(bass.allSatisfy { $0.isFinite && abs($0) <= 1.0 })
        XCTAssertTrue(vocal.allSatisfy { $0.isFinite && abs($0) <= 1.0 })
        let meanDiff = zip(bass, vocal).map { abs($0 - $1) }.reduce(0, +) / Float(source.count)
        XCTAssertGreaterThan(meanDiff, 0.08)
    }
}
