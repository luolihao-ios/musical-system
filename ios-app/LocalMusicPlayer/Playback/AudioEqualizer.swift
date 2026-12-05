import AVFoundation
import Foundation
import MediaToolbox
import Observation
import os

enum EqualizerPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case flat
    case pop
    case rock
    case vocal
    case bassBoost
    case classical
    case lateNight
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flat: String(localized: "原声")
        case .pop: String(localized: "流行")
        case .rock: String(localized: "摇滚")
        case .vocal: String(localized: "人声")
        case .bassBoost: String(localized: "重低音")
        case .classical: String(localized: "古典")
        case .lateNight: String(localized: "深夜")
        case .custom: String(localized: "自定义")
        }
    }

    /// 10 bands: 32, 64, 125, 250, 500, 1k, 2k, 4k, 8k, 16k Hz
    var gains: [Double] {
        switch self {
        case .flat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .pop: [-1.5, 1.0, 3.0, 3.5, 1.5, -1.0, -1.5, 1.0, 2.5, 3.0]
        case .rock: [4.0, 3.0, 1.5, -1.0, -2.0, 0.5, 2.5, 4.0, 4.5, 4.0]
        case .vocal: [-2.0, -1.5, 0.0, 2.0, 4.0, 4.5, 3.5, 2.0, 0.5, -1.0]
        case .bassBoost: [6.0, 5.5, 4.0, 2.0, 0.0, -0.5, 0.0, 0.5, 1.0, 1.0]
        case .classical: [3.5, 2.5, 1.0, 0.0, -0.5, 0.0, 1.5, 3.0, 3.5, 4.0]
        case .lateNight: [-3.0, -2.0, 0.0, 1.5, 2.5, 2.0, 1.0, -0.5, -2.0, -3.0]
        case .custom: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        }
    }
}

struct EqualizerSettings: Equatable, Codable, Sendable {
    static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandLabels: [String] = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    var isEnabled: Bool
    var preset: EqualizerPreset
    var gains: [Double]
    var playbackRate: Float

    init(
        isEnabled: Bool = false,
        preset: EqualizerPreset = .flat,
        gains: [Double] = EqualizerPreset.flat.gains,
        playbackRate: Float = 1.0
    ) {
        self.isEnabled = isEnabled
        self.preset = preset
        self.gains = Self.normalizedGains(gains)
        self.playbackRate = Self.clampedRate(playbackRate)
    }

    var hasActiveEQ: Bool {
        isEnabled && gains.contains { abs($0) > 0.05 }
    }

    static func normalizedGains(_ values: [Double]) -> [Double] {
        var result = Array(repeating: 0.0, count: frequencies.count)
        for index in 0..<min(values.count, frequencies.count) {
            result[index] = min(max(values[index], -12), 12)
        }
        return result
    }

    static func clampedRate(_ rate: Float) -> Float {
        guard rate.isFinite else { return 1.0 }
        return min(max(rate, 0.5), 2.0)
    }
}

@MainActor
@Observable
final class EqualizerStore {
    static let shared = EqualizerStore()
    static let supportedRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    private let defaults: UserDefaults
    private let key = "player.equalizer.settings.v1"

    private(set) var settings: EqualizerSettings {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(EqualizerSettings.self, from: data) {
            settings = EqualizerSettings(
                isEnabled: decoded.isEnabled,
                preset: decoded.preset,
                gains: decoded.gains,
                playbackRate: decoded.playbackRate
            )
        } else {
            settings = EqualizerSettings()
        }
    }

    func setEnabled(_ enabled: Bool) {
        var next = settings
        next.isEnabled = enabled
        settings = next
    }

    func selectPreset(_ preset: EqualizerPreset) {
        var next = settings
        next.preset = preset
        if preset != .custom {
            next.gains = preset.gains
            next.isEnabled = preset != .flat
        }
        settings = next
    }

    func setBandGain(at index: Int, value: Double) {
        guard EqualizerSettings.frequencies.indices.contains(index) else { return }
        var next = settings
        var updatedGains = next.gains
        updatedGains[index] = min(max(value, -12), 12)
        next.gains = updatedGains
        next.preset = .custom
        next.isEnabled = true
        settings = next
    }

    func setPlaybackRate(_ rate: Float) {
        var next = settings
        next.playbackRate = EqualizerSettings.clampedRate(rate)
        settings = next
    }

    func reset() {
        settings = EqualizerSettings()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}

struct AudioEqualizerDSP: Sendable {
    struct BiquadCoefficients: Sendable, Equatable {
        let b0: Double
        let b1: Double
        let b2: Double
        let a1: Double
        let a2: Double
    }

    struct BiquadState: Sendable {
        var x1: Double = 0
        var x2: Double = 0
        var y1: Double = 0
        var y2: Double = 0
    }

    static func peakingCoefficients(
        frequency: Double,
        gainDB: Double,
        q: Double = 1.4,
        sampleRate: Double
    ) -> BiquadCoefficients {
        guard sampleRate > 0, frequency > 0, frequency < sampleRate * 0.49, abs(gainDB) > 0.05 else {
            return BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
        }
        let a = pow(10.0, gainDB / 40.0)
        let omega = 2.0 * Double.pi * frequency / sampleRate
        let sinW = sin(omega)
        let cosW = cos(omega)
        let alpha = sinW / (2.0 * max(q, 0.25))

        let b0 = 1.0 + alpha * a
        let b1 = -2.0 * cosW
        let b2 = 1.0 - alpha * a
        let a0 = 1.0 + alpha / a
        let a1 = -2.0 * cosW
        let a2 = 1.0 - alpha / a

        return BiquadCoefficients(
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0
        )
    }

    static func makeBandCoefficients(gains: [Double], sampleRate: Double) -> [BiquadCoefficients] {
        let normalized = EqualizerSettings.normalizedGains(gains)
        return zip(EqualizerSettings.frequencies, normalized).map { frequency, gain in
            peakingCoefficients(frequency: frequency, gainDB: gain, sampleRate: sampleRate)
        }
    }

    static func processSample(
        _ input: Double,
        coefficients: [BiquadCoefficients],
        states: inout [BiquadState]
    ) -> Double {
        var sample = input
        for index in coefficients.indices {
            let c = coefficients[index]
            if c.b0 == 1 && c.b1 == 0 && c.b2 == 0 && c.a1 == 0 && c.a2 == 0 {
                continue
            }
            var s = states[index]
            let output = c.b0 * sample + c.b1 * s.x1 + c.b2 * s.x2 - c.a1 * s.y1 - c.a2 * s.y2
            s.x2 = s.x1
            s.x1 = sample
            s.y2 = s.y1
            s.y1 = output.isFinite ? output : 0
            states[index] = s
            sample = s.y1
        }
        return min(max(sample, -1.0), 1.0)
    }

    static func processBuffer(
        _ buffer: inout [Float],
        gains: [Double],
        sampleRate: Double
    ) {
        let coeffs = makeBandCoefficients(gains: gains, sampleRate: sampleRate)
        var states = Array(repeating: BiquadState(), count: coeffs.count)
        for index in buffer.indices {
            let filtered = processSample(Double(buffer[index]), coefficients: coeffs, states: &states)
            buffer[index] = Float(filtered)
        }
    }
}

enum EqualizerAudioTap {
    private final class TapContext: @unchecked Sendable {
        struct State {
            var settings: EqualizerSettings
            var sampleRate: Double = 44_100
            var isSupportedFloat32: Bool = true
            var coefficients: [AudioEqualizerDSP.BiquadCoefficients] = []
            var channelStates: [[AudioEqualizerDSP.BiquadState]] = []
        }

        let lock: OSAllocatedUnfairLock<State>

        init(settings: EqualizerSettings) {
            let coeffs = AudioEqualizerDSP.makeBandCoefficients(gains: settings.gains, sampleRate: 44_100)
            self.lock = OSAllocatedUnfairLock(initialState: State(
                settings: settings,
                coefficients: coeffs,
                channelStates: []
            ))
        }

        func configureFormat(sampleRate: Double, channels: Int, isSupportedFloat32: Bool) {
            lock.withLock { state in
                state.sampleRate = max(sampleRate, 8_000)
                state.isSupportedFloat32 = isSupportedFloat32
                state.coefficients = AudioEqualizerDSP.makeBandCoefficients(
                    gains: state.settings.gains,
                    sampleRate: state.sampleRate
                )
                let bandCount = EqualizerSettings.frequencies.count
                state.channelStates = Array(
                    repeating: Array(repeating: AudioEqualizerDSP.BiquadState(), count: bandCount),
                    count: max(1, channels)
                )
            }
        }

        func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
            lock.withLock { state in
                guard state.settings.hasActiveEQ, state.isSupportedFloat32 else { return }
                let coeffs = state.coefficients
                let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
                for (bufferIndex, audioBuffer) in buffers.enumerated() {
                    guard let mData = audioBuffer.mData else { continue }
                    let channelsInBuffer = max(1, Int(audioBuffer.mNumberChannels))
                    let floatPointer = mData.assumingMemoryBound(to: Float.self)
                    let totalSamples = min(
                        frameCount * channelsInBuffer,
                        Int(audioBuffer.mDataByteSize) / MemoryLayout<Float>.size
                    )
                    let safeFrames = channelsInBuffer > 0 ? totalSamples / channelsInBuffer : 0
                    while state.channelStates.count <= bufferIndex + channelsInBuffer {
                        state.channelStates.append(
                            Array(repeating: AudioEqualizerDSP.BiquadState(), count: EqualizerSettings.frequencies.count)
                        )
                    }
                    if channelsInBuffer == 1 {
                        for frame in 0..<safeFrames {
                            let y = AudioEqualizerDSP.processSample(
                                Double(floatPointer[frame]),
                                coefficients: coeffs,
                                states: &state.channelStates[bufferIndex]
                            )
                            floatPointer[frame] = Float(y)
                        }
                    } else {
                        for frame in 0..<safeFrames {
                            for ch in 0..<channelsInBuffer {
                                let sampleIndex = frame * channelsInBuffer + ch
                                guard sampleIndex < totalSamples else { break }
                                let y = AudioEqualizerDSP.processSample(
                                    Double(floatPointer[sampleIndex]),
                                    coefficients: coeffs,
                                    states: &state.channelStates[ch]
                                )
                                floatPointer[sampleIndex] = Float(y)
                            }
                        }
                    }
                }
            }
        }
    }

    @MainActor
    static func makeAudioMix(for asset: AVAsset, settings: EqualizerSettings) async -> AVAudioMix? {
        guard settings.hasActiveEQ else { return nil }
        guard let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
              let firstTrack = audioTracks.first else {
            return nil
        }

        let context = TapContext(settings: settings)
        let retained = Unmanaged.passRetained(context)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: retained.toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapContext>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                let format = processingFormat.pointee
                let isFloat32 = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && format.mBitsPerChannel == 32
                ctx.configureFormat(
                    sampleRate: format.mSampleRate,
                    channels: Int(format.mChannelsPerFrame),
                    isSupportedFloat32: isFloat32
                )
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    numberFramesOut
                )
                guard status == noErr else { return }
                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                ctx.process(bufferList: bufferListInOut, frameCount: Int(numberFramesOut.pointee))
            }
        )

        var tapUnmanaged: Unmanaged<MTAudioProcessingTap>?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tapUnmanaged
        )
        guard status == noErr, let tap = tapUnmanaged?.takeRetainedValue() else {
            retained.release()
            return nil
        }

        let inputParams = AVMutableAudioMixInputParameters(track: firstTrack)
        inputParams.audioTapProcessor = tap
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [inputParams]
        return audioMix
    }
}
