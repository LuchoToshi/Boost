import Foundation

/// Gain followed by a stereo-linked look-ahead peak limiter.
///
/// No sample leaves above `ceiling`. Below the ceiling the gain is exact, so
/// quiet audio gets louder by exactly the boost; only peaks that would cross
/// the ceiling are turned down, smoothly, 1.5 ms before they arrive.
/// Real-time safe: no allocation, no locks after `init`.
public final class Limiter {
    /// Target gain in dB. Written from the main thread; the audio thread ramps to it.
    public var gainDB: Double = 0 { didSet { targetGain = Float(pow(10, gainDB / 20)) } }
    /// -1 dBFS: headroom for the conversion and Apple's own speaker processing.
    public let ceiling: Float = 0.891
    public let lookahead: Int

    private var targetGain: Float = 1
    private var gain: Float = 1
    private let gainStep: Float
    private let delayL: UnsafeMutablePointer<Float>
    private let delayR: UnsafeMutablePointer<Float>
    private let required: UnsafeMutablePointer<Float>
    private var position = 0
    private var envelope: Float = 1
    private let attack: Float
    private let release: Float

    // Meters. The audio thread raises them, `takeMeters` reads and resets them.
    private var meterPeakIn: Float = 0
    private var meterPeakOut: Float = 0
    private var meterMinGain: Float = 1
    private var meterSumIn: Double = 0
    private var meterSumOut: Double = 0
    private var meterFrames = 0

    public init(sampleRate: Double) {
        let rate = sampleRate > 0 ? sampleRate : 48_000
        lookahead = max(16, Int(rate * 0.0015))
        delayL = .allocate(capacity: lookahead)
        delayL.initialize(repeating: 0, count: lookahead)
        delayR = .allocate(capacity: lookahead)
        delayR.initialize(repeating: 0, count: lookahead)
        required = .allocate(capacity: lookahead)
        required.initialize(repeating: 1, count: lookahead)
        attack = Float(1 - exp(-1.0 / (Double(lookahead) / 3)))
        release = Float(1 - exp(-1.0 / (rate * 0.12)))
        // About 20 ms to move a full step, so slider moves do not click.
        gainStep = Float(1 - exp(-1.0 / (rate * 0.02)))
    }

    deinit {
        delayL.deallocate()
        delayR.deallocate()
        required.deallocate()
    }

    /// Processes `count` frames in place. Pass the same pointer twice for mono.
    public func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) {
        let ceiling = self.ceiling
        for i in 0..<count {
            gain += (targetGain - gain) * gainStep
            let inL = left[i], inR = right[i]
            meterPeakIn = max(meterPeakIn, max(abs(inL), abs(inR)))
            meterSumIn += Double(inL * inL + inR * inR) * 0.5

            let boostedL = inL * gain, boostedR = inR * gain
            let peak = max(abs(boostedL), abs(boostedR))
            required[position] = peak > ceiling ? ceiling / peak : 1

            var need: Float = 1
            for k in 0..<lookahead where required[k] < need { need = required[k] }
            envelope += (need - envelope) * (need < envelope ? attack : release)

            var outL = delayL[position] * envelope
            var outR = delayR[position] * envelope
            delayL[position] = boostedL
            delayR[position] = boostedR
            position = position + 1 == lookahead ? 0 : position + 1

            // Safety net for anything the envelope did not catch in time.
            outL = min(max(outL, -ceiling), ceiling)
            outR = min(max(outR, -ceiling), ceiling)
            left[i] = outL
            right[i] = outR

            meterPeakOut = max(meterPeakOut, max(abs(outL), abs(outR)))
            meterSumOut += Double(outL * outL + outR * outR) * 0.5
            meterMinGain = min(meterMinGain, envelope)
        }
        meterFrames += count
    }

    /// Levels since the last call, in dBFS. Nil when no audio passed.
    public func takeMeters() -> LimiterMeters? {
        defer {
            meterPeakIn = 0; meterPeakOut = 0; meterMinGain = 1
            meterSumIn = 0; meterSumOut = 0; meterFrames = 0
        }
        guard meterFrames > 0 else { return nil }
        return LimiterMeters(
            peakIn: Self.decibels(Double(meterPeakIn)),
            peakOut: Self.decibels(Double(meterPeakOut)),
            rmsIn: Self.decibels((meterSumIn / Double(meterFrames)).squareRoot()),
            rmsOut: Self.decibels((meterSumOut / Double(meterFrames)).squareRoot()),
            gainReduction: max(0, -Self.decibels(Double(meterMinGain))),
            frames: meterFrames)
    }

    static func decibels(_ amplitude: Double) -> Double {
        amplitude > 1e-7 ? 20 * log10(amplitude) : -140
    }
}

public struct LimiterMeters: Equatable, Sendable {
    public var peakIn: Double
    public var peakOut: Double
    public var rmsIn: Double
    public var rmsOut: Double
    /// How far the limiter turned peaks down, in dB. 0 when it did nothing.
    public var gainReduction: Double
    public var frames: Int

    public init(peakIn: Double, peakOut: Double, rmsIn: Double, rmsOut: Double, gainReduction: Double, frames: Int) {
        self.peakIn = peakIn; self.peakOut = peakOut; self.rmsIn = rmsIn; self.rmsOut = rmsOut
        self.gainReduction = gainReduction; self.frames = frames
    }

    /// Audio below this counts as silence.
    public var isSilent: Bool { peakIn < -80 }
}
