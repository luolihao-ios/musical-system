import AVFoundation
import Foundation
import MediaToolbox
import Observation

struct EqualizerStyleEffect: Equatable, Sendable {
    let stereoWidth: Double
    let reverbMix: Double
    let warmthDrive: Double

    static let neutral = EqualizerStyleEffect(stereoWidth: 1.0, reverbMix: 0.0, warmthDrive: 0.0)
}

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

    var styleDescription: String {
        switch self {
        case .flat: String(localized: "无染色原声直出")
        case .pop: String(localized: "弹性鼓点 · 明亮空气感")
        case .rock: String(localized: "炸裂 V 型冲击 · 宽声场电吉他")
        case .vocal: String(localized: "贴耳清唱 · 强突出人声削低频")
        case .bassBoost: String(localized: "震撼低音炮 · 超低频拉满")
        case .classical: String(localized: "音乐厅空间混响 · 通透弦乐")
        case .lateNight: String(localized: "暖听黑胶 · 柔化高音不刺耳")
        case .custom: String(localized: "自定义 10 段频响曲线")
        }
    }

    /// 10 bands: 32, 64, 125, 250, 500, 1k, 2k, 4k, 8k, 16k Hz
    /// 大动态对比曲线（±12 dB 满幅区间），让每个风格在手机外放与耳机下都一耳听出截然不同的质感。
    var gains: [Double] {
        switch self {
        case .flat:      [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .pop:       [-2.0, 4.5, 7.5, 4.0, -2.5, -1.5, 4.5, 7.5, 8.5, 6.5]
        case .rock:      [10.0, 8.5, 5.0, -4.5, -7.5, -3.5, 6.5, 10.0, 11.0, 9.0]
        case .vocal:     [-11.0, -9.5, -6.0, 2.0, 8.5, 11.5, 10.5, 6.5, -3.5, -7.5]
        case .bassBoost: [12.0, 12.0, 9.5, 4.0, -3.5, -4.5, -2.0, 2.0, 4.5, 3.5]
        case .classical: [6.0, 4.5, 1.5, -2.0, -3.5, -1.0, 4.0, 7.5, 9.5, 11.0]
        case .lateNight: [-7.0, -1.5, 4.5, 6.5, 5.0, 2.0, -3.0, -7.5, -10.0, -11.5]
        case .custom:    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        }
    }

    var styleEffect: EqualizerStyleEffect {
        switch self {
        case .flat, .custom:
            return .neutral
        case .pop:
            return EqualizerStyleEffect(stereoWidth: 1.28, reverbMix: 0.10, warmthDrive: 0.08)
        case .rock:
            return EqualizerStyleEffect(stereoWidth: 1.42, reverbMix: 0.14, warmthDrive: 0.28)
        case .vocal:
            return EqualizerStyleEffect(stereoWidth: 0.78, reverbMix: 0.05, warmthDrive: 0.0)
        case .bassBoost:
            return EqualizerStyleEffect(stereoWidth: 1.20, reverbMix: 0.08, warmthDrive: 0.20)
        case .classical:
            return EqualizerStyleEffect(stereoWidth: 1.55, reverbMix: 0.30, warmthDrive: 0.0)
        case .lateNight:
            return EqualizerStyleEffect(stereoWidth: 0.88, reverbMix: 0.16, warmthDrive: 0.12)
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
        guard isEnabled else { return false }
        let fx = preset.styleEffect
        let hasStyleFX = abs(fx.stereoWidth - 1.0) > 0.02 || fx.reverbMix > 0.01 || fx.warmthDrive > 0.01
        return hasStyleFX || gains.contains { abs($0) > 0.05 }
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
    private let key = "player.equalizer.settings.v2"

    private(set) var settings: EqualizerSettings {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(EqualizerSettings.self, from: data) {
            // 若用户选中了内置预设，自动同步最新强效预设曲线
            let effectiveGains = decoded.preset == .custom ? decoded.gains : decoded.preset.gains
            settings = EqualizerSettings(
                isEnabled: decoded.isEnabled,
                preset: decoded.preset,
                gains: effectiveGains,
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
        q: Double = 1.0,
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

    static func lowShelfCoefficients(
        frequency: Double,
        gainDB: Double,
        slope: Double = 0.85,
        sampleRate: Double
    ) -> BiquadCoefficients {
        guard sampleRate > 0, frequency > 0, frequency < sampleRate * 0.49, abs(gainDB) > 0.05 else {
            return BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
        }
        let a = pow(10.0, gainDB / 40.0)
        let omega = 2.0 * Double.pi * frequency / sampleRate
        let sinW = sin(omega)
        let cosW = cos(omega)
        let alpha = sinW / 2.0 * sqrt(max(0.01, (a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0))
        let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

        let b0 = a * ((a + 1.0) - (a - 1.0) * cosW + twoSqrtAAlpha)
        let b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW)
        let b2 = a * ((a + 1.0) - (a - 1.0) * cosW - twoSqrtAAlpha)
        let a0 = (a + 1.0) + (a - 1.0) * cosW + twoSqrtAAlpha
        let a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW)
        let a2 = (a + 1.0) + (a - 1.0) * cosW - twoSqrtAAlpha

        return BiquadCoefficients(
            b0: b0 / a0,
            b1: b1 / a0,
            b2: b2 / a0,
            a1: a1 / a0,
            a2: a2 / a0
        )
    }

    static func highShelfCoefficients(
        frequency: Double,
        gainDB: Double,
        slope: Double = 0.85,
        sampleRate: Double
    ) -> BiquadCoefficients {
        guard sampleRate > 0, frequency > 0, frequency < sampleRate * 0.49, abs(gainDB) > 0.05 else {
            return BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
        }
        let a = pow(10.0, gainDB / 40.0)
        let omega = 2.0 * Double.pi * frequency / sampleRate
        let sinW = sin(omega)
        let cosW = cos(omega)
        let alpha = sinW / 2.0 * sqrt(max(0.01, (a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0))
        let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

        let b0 = a * ((a + 1.0) + (a - 1.0) * cosW + twoSqrtAAlpha)
        let b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cosW)
        let b2 = a * ((a + 1.0) + (a - 1.0) * cosW - twoSqrtAAlpha)
        let a0 = (a + 1.0) - (a - 1.0) * cosW + twoSqrtAAlpha
        let a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cosW)
        let a2 = (a + 1.0) - (a - 1.0) * cosW - twoSqrtAAlpha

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
        let lastIndex = EqualizerSettings.frequencies.count - 1
        return EqualizerSettings.frequencies.enumerated().map { index, frequency in
            let gain = normalized[index]
            if index == 0 {
                return lowShelfCoefficients(frequency: 55, gainDB: gain, sampleRate: sampleRate)
            } else if index == lastIndex {
                return highShelfCoefficients(frequency: 11_000, gainDB: gain, sampleRate: sampleRate)
            } else {
                return peakingCoefficients(frequency: frequency, gainDB: gain, q: 1.0, sampleRate: sampleRate)
            }
        }
    }

    static func autoPreampLinear(gains: [Double]) -> Double {
        let peakPositive = gains.max() ?? 0
        guard peakPositive > 3.0 else { return 1.0 }
        let attenDB = (peakPositive - 3.0) * 0.42
        return pow(10.0, -attenDB / 20.0)
    }

    static func softLimit(_ sample: Double, warmthDrive: Double = 0) -> Double {
        let drive = 1.0 + max(0, warmthDrive) * 1.4
        let driven = sample * drive
        if abs(driven) <= 0.72 && warmthDrive < 0.01 {
            return driven
        }
        let limited = tanh(driven)
        return min(max(limited, -1.0), 1.0)
    }

    static func processSample(
        _ input: Double,
        coefficients: [BiquadCoefficients],
        states: inout [BiquadState],
        preamp: Double = 1.0,
        warmthDrive: Double = 0.0
    ) -> Double {
        var sample = input * preamp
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
        return softLimit(sample, warmthDrive: warmthDrive)
    }

    static func processBuffer(
        _ buffer: inout [Float],
        gains: [Double],
        sampleRate: Double,
        styleEffect: EqualizerStyleEffect = .neutral
    ) {
        let coeffs = makeBandCoefficients(gains: gains, sampleRate: sampleRate)
        let preamp = autoPreampLinear(gains: gains)
        var states = Array(repeating: BiquadState(), count: coeffs.count)
        for index in buffer.indices {
            let filtered = processSample(
                Double(buffer[index]),
                coefficients: coeffs,
                states: &states,
                preamp: preamp,
                warmthDrive: styleEffect.warmthDrive
            )
            buffer[index] = Float(filtered)
        }
    }
}

/// 轻量级双通道音乐厅梳状混响（零实时分配，供古典/摇滚/深夜空间音效使用）。
private struct StereoHallReverb {
    private var bufL1: [Double]
    private var bufL2: [Double]
    private var bufR1: [Double]
    private var bufR2: [Double]
    private var idxL1 = 0
    private var idxL2 = 0
    private var idxR1 = 0
    private var idxR2 = 0
    private var dampL = 0.0
    private var dampR = 0.0

    init(sampleRate: Double = 44_100) {
        let sr = max(8_000, min(sampleRate, 192_000))
        bufL1 = Array(repeating: 0, count: max(64, Int(sr * 0.031)))
        bufL2 = Array(repeating: 0, count: max(64, Int(sr * 0.047)))
        bufR1 = Array(repeating: 0, count: max(64, Int(sr * 0.035)))
        bufR2 = Array(repeating: 0, count: max(64, Int(sr * 0.053)))
    }

    mutating func processStereo(left: Double, right: Double, mix: Double) -> (Double, Double) {
        guard mix > 0.005 else { return (left, right) }
        let feedback = 0.48
        let yL1 = bufL1[idxL1]
        let yL2 = bufL2[idxL2]
        let yR1 = bufR1[idxR1]
        let yR2 = bufR2[idxR2]

        // 轻量交叉阻尼反射，制造自然宽阔音乐厅尾音
        dampL = 0.65 * ((yL1 + yL2) * 0.5) + 0.35 * dampL
        dampR = 0.65 * ((yR1 + yR2) * 0.5) + 0.35 * dampR

        bufL1[idxL1] = left + dampR * feedback
        bufL2[idxL2] = left * 0.7 + dampL * (feedback * 0.85)
        bufR1[idxR1] = right + dampL * feedback
        bufR2[idxR2] = right * 0.7 + dampR * (feedback * 0.85)

        idxL1 = (idxL1 + 1) % bufL1.count
        idxL2 = (idxL2 + 1) % bufL2.count
        idxR1 = (idxR1 + 1) % bufR1.count
        idxR2 = (idxR2 + 1) % bufR2.count

        let dry = 1.0 - mix * 0.35
        return (
            left * dry + dampL * mix,
            right * dry + dampR * mix
        )
    }
}

/// 持有正在播放中的实时音频 Tap 上下文，支持零延迟原地更新预设与频段参数。
final class EqualizerTapController: @unchecked Sendable {
    private struct State {
        var settings: EqualizerSettings
        var sampleRate: Double = 44_100
        var isSupportedFloat32: Bool = true
        var coefficients: [AudioEqualizerDSP.BiquadCoefficients] = []
        var preamp: Double = 1.0
        var styleEffect: EqualizerStyleEffect = .neutral
        var channelStates: [[AudioEqualizerDSP.BiquadState]] = []
        var reverb = StereoHallReverb(sampleRate: 44_100)
    }

    private let lock = NSLock()
    private var state: State

    init(settings: EqualizerSettings) {
        let coeffs = AudioEqualizerDSP.makeBandCoefficients(gains: settings.gains, sampleRate: 44_100)
        self.state = State(
            settings: settings,
            coefficients: coeffs,
            preamp: AudioEqualizerDSP.autoPreampLinear(gains: settings.gains),
            styleEffect: settings.preset.styleEffect,
            channelStates: []
        )
    }

    func update(settings: EqualizerSettings) {
        lock.lock()
        defer { lock.unlock() }
        state.settings = settings
        state.coefficients = AudioEqualizerDSP.makeBandCoefficients(
            gains: settings.gains,
            sampleRate: state.sampleRate
        )
        state.preamp = AudioEqualizerDSP.autoPreampLinear(gains: settings.gains)
        state.styleEffect = settings.preset.styleEffect
    }

    func configureFormat(sampleRate: Double, channels: Int, isSupportedFloat32: Bool) {
        lock.lock()
        defer { lock.unlock() }
        state.sampleRate = max(sampleRate, 8_000)
        state.isSupportedFloat32 = isSupportedFloat32
        state.coefficients = AudioEqualizerDSP.makeBandCoefficients(
            gains: state.settings.gains,
            sampleRate: state.sampleRate
        )
        state.preamp = AudioEqualizerDSP.autoPreampLinear(gains: state.settings.gains)
        state.styleEffect = state.settings.preset.styleEffect
        let bandCount = EqualizerSettings.frequencies.count
        state.channelStates = Array(
            repeating: Array(repeating: AudioEqualizerDSP.BiquadState(), count: bandCount),
            count: max(2, channels)
        )
        state.reverb = StereoHallReverb(sampleRate: state.sampleRate)
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard state.settings.hasActiveEQ, state.isSupportedFloat32 else { return }

        let coeffs = state.coefficients
        let preamp = state.preamp
        let fx = state.styleEffect
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)

        // 1. 逐声道 10 段均衡器 + 自动防削波驱动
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
                        states: &state.channelStates[bufferIndex],
                        preamp: preamp,
                        warmthDrive: fx.warmthDrive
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
                            states: &state.channelStates[ch],
                            preamp: preamp,
                            warmthDrive: fx.warmthDrive
                        )
                        floatPointer[sampleIndex] = Float(y)
                    }
                }
            }
        }

        // 2. 立体声声场扩展（Mid/Side）+ 音乐厅空间混响（支持 AVPlayer 常见的非交错双声道）
        let needsStereoFX = abs(fx.stereoWidth - 1.0) > 0.02 || fx.reverbMix > 0.005
        guard needsStereoFX else { return }

        if buffers.count >= 2,
           buffers[0].mNumberChannels == 1,
           buffers[1].mNumberChannels == 1,
           let leftData = buffers[0].mData,
           let rightData = buffers[1].mData {
            let leftPtr = leftData.assumingMemoryBound(to: Float.self)
            let rightPtr = rightData.assumingMemoryBound(to: Float.self)
            let count = min(
                frameCount,
                Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size,
                Int(buffers[1].mDataByteSize) / MemoryLayout<Float>.size
            )
            for i in 0..<count {
                var l = Double(leftPtr[i])
                var r = Double(rightPtr[i])
                if abs(fx.stereoWidth - 1.0) > 0.02 {
                    let mid = (l + r) * 0.5
                    let side = (l - r) * 0.5 * fx.stereoWidth
                    l = mid + side
                    r = mid - side
                }
                if fx.reverbMix > 0.005 {
                    (l, r) = state.reverb.processStereo(left: l, right: r, mix: fx.reverbMix)
                }
                leftPtr[i] = Float(AudioEqualizerDSP.softLimit(l))
                rightPtr[i] = Float(AudioEqualizerDSP.softLimit(r))
            }
        } else if buffers.count == 1,
                  buffers[0].mNumberChannels == 2,
                  let data = buffers[0].mData {
            let ptr = data.assumingMemoryBound(to: Float.self)
            let safeFrames = min(frameCount, Int(buffers[0].mDataByteSize) / (MemoryLayout<Float>.size * 2))
            for i in 0..<safeFrames {
                var l = Double(ptr[i * 2])
                var r = Double(ptr[i * 2 + 1])
                if abs(fx.stereoWidth - 1.0) > 0.02 {
                    let mid = (l + r) * 0.5
                    let side = (l - r) * 0.5 * fx.stereoWidth
                    l = mid + side
                    r = mid - side
                }
                if fx.reverbMix > 0.005 {
                    (l, r) = state.reverb.processStereo(left: l, right: r, mix: fx.reverbMix)
                }
                ptr[i * 2] = Float(AudioEqualizerDSP.softLimit(l))
                ptr[i * 2 + 1] = Float(AudioEqualizerDSP.softLimit(r))
            }
        }
    }
}

enum EqualizerAudioTap {
    @MainActor
    static func makeAudioMix(
        for asset: AVAsset,
        settings: EqualizerSettings
    ) async -> (mix: AVAudioMix, controller: EqualizerTapController)? {
        guard let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
              let firstTrack = audioTracks.first else {
            return nil
        }

        let controller = EqualizerTapController(settings: settings)
        let retained = Unmanaged.passRetained(controller)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: retained.toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<EqualizerTapController>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<EqualizerTapController>.fromOpaque(storage).takeUnretainedValue()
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
                let ctx = Unmanaged<EqualizerTapController>.fromOpaque(storage).takeUnretainedValue()
                ctx.process(bufferList: bufferListInOut, frameCount: Int(numberFramesOut.pointee))
            }
        )

        var tapOut: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tapOut
        )
        guard status == noErr, let tap = tapOut else {
            retained.release()
            return nil
        }

        let inputParams = AVMutableAudioMixInputParameters(track: firstTrack)
        inputParams.audioTapProcessor = tap
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [inputParams]
        return (audioMix, controller)
    }
}
