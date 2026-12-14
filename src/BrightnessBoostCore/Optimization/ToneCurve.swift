import Foundation

/// The Visibility Boost tone curve.
///
/// This is software only: it redistributes the light the panel already emits.
/// It lifts shadows and midtones so content stays readable under glare. It adds
/// no light, and white stays exactly where it was.
///
/// The curve maps an encoded pixel value x in 0…1 to an output in 0…1 and is
/// applied identically to red, green and blue through the display gamma table.
///
/// Two parts, composed:
///  1. Midtone lift / tone mapping: `x(1+k) / (1+kx)`. A rational curve that
///     pins 0 and 1, has slope `1+k` at black and `1/(1+k)` at white. It rolls
///     highlights off smoothly instead of clipping them.
///  2. Shadow enhancement: `y + a·y·(1−y)³`. A bump that peaks at 25% and is
///     zero at black and at white.
///
/// Guarantees (enforced by tests): black stays black, white stays white,
/// strictly increasing, never darker than the input, never above 1 below white.
/// At full strength the slope at white is 0.5 (highlights keep half their
/// contrast) and the slope at black is 3 (bounded, to limit banding).
///
/// Known cost: a per-channel curve lowers saturation a little in lifted tones.
/// A gamma table cannot avoid that; neutral greys stay neutral.
public struct ToneCurve: Equatable, Sendable {
    /// 0 = identity, 1 = the strongest curve the app considers stable.
    public let strength: Double

    public static let maxMidtoneGain = 1.0
    public static let maxShadowLift = 0.5

    public init(strength: Double) {
        self.strength = min(max(strength, 0), 1)
    }

    public var isIdentity: Bool { strength == 0 }

    var midtoneGain: Double { Self.maxMidtoneGain * strength }
    var shadowLift: Double { Self.maxShadowLift * strength }

    public func value(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        let k = midtoneGain
        let lifted = x * (1 + k) / (1 + k * x)
        let inverse = 1 - lifted
        let result = lifted + shadowLift * lifted * inverse * inverse * inverse
        return min(max(result, 0), 1)
    }

    /// Estimated luminance gain at mid-grey as a ratio (1 = unchanged). Assumes
    /// a display gamma of 2.2. An estimate for the UI, not a measurement.
    public var estimatedMidtoneLuminanceGain: Double {
        pow(value(0.5) / 0.5, 2.2)
    }

    /// `count` evenly spaced samples of the curve, ready for a gamma table.
    public func table(count: Int) -> [Double] {
        precondition(count >= 2, "A gamma table needs at least two entries")
        return (0..<count).map { value(Double($0) / Double(count - 1)) }
    }
}

extension ToneCurve {
    /// Runs `curve` first, then looks the result up in `baseline` (the table the
    /// display's colour profile installed). Keeps any calibration in the profile.
    public static func compose(curve: ToneCurve, baseline: [Float], count: Int) -> [Float] {
        precondition(baseline.count >= 2, "Baseline gamma table is empty")
        let last = Double(baseline.count - 1)
        return curve.table(count: count).map { y in
            let position = y * last
            let lower = Int(position.rounded(.down))
            let upper = min(lower + 1, baseline.count - 1)
            let fraction = Float(position - Double(lower))
            return baseline[lower] + (baseline[upper] - baseline[lower]) * fraction
        }
    }
}
