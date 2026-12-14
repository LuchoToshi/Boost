import Foundation
import Testing
@testable import BrightnessBoostCore

@Suite("Tone curve")
struct ToneCurveTests {
    static let strengths: [Double] = [0.05, 0.2, 0.35, 0.6, 0.8, 1.0]

    @Test func zeroStrengthIsIdentity() {
        let curve = ToneCurve(strength: 0)
        #expect(curve.isIdentity)
        for x in stride(from: 0.0, through: 1.0, by: 0.01) {
            #expect(abs(curve.value(x) - x) < 1e-12)
        }
    }

    @Test(arguments: strengths)
    func blackAndWhiteStayPut(strength: Double) {
        let curve = ToneCurve(strength: strength)
        #expect(curve.value(0) == 0)
        #expect(abs(curve.value(1) - 1) < 1e-12)
    }

    @Test(arguments: strengths)
    func strictlyIncreasingSoNoToneIsLost(strength: Double) {
        let table = ToneCurve(strength: strength).table(count: 1024)
        for index in 1..<table.count {
            #expect(table[index] > table[index - 1], "flat or falling at \(index)")
        }
    }

    @Test(arguments: strengths)
    func neverDarkensAndNeverClipsWhite(strength: Double) {
        let curve = ToneCurve(strength: strength)
        for step in 1..<1000 {
            let x = Double(step) / 1000
            let y = curve.value(x)
            #expect(y >= x)
            #expect(y < 1, "clipped at \(x)")
        }
    }

    @Test func fullStrengthKeepsHalfTheHighlightContrast() {
        let curve = ToneCurve(strength: 1)
        let step = 1e-5
        let slopeAtWhite = (curve.value(1) - curve.value(1 - step)) / step
        let slopeAtBlack = curve.value(step) / step
        #expect(abs(slopeAtWhite - 0.5) < 0.01)
        #expect(abs(slopeAtBlack - 3.0) < 0.01)
    }

    @Test func strongerMeansBrighterMidtones() {
        let mid = ToneCurve.strengths(for: [0.2, 0.5, 1.0]).map { $0.value(0.5) }
        #expect(mid[0] < mid[1])
        #expect(mid[1] < mid[2])
    }

    @Test func midtoneEstimateIsOneForIdentityAndGrowsWithStrength() {
        #expect(ToneCurve(strength: 0).estimatedMidtoneLuminanceGain == 1)
        let half = ToneCurve(strength: 0.5).estimatedMidtoneLuminanceGain
        let full = ToneCurve(strength: 1).estimatedMidtoneLuminanceGain
        #expect(half > 1 && full > half)
        // 50% grey goes to about 68% at full strength: roughly double the luminance.
        #expect(abs(full - 1.96) < 0.05)
    }

    @Test func strengthIsClamped() {
        #expect(ToneCurve(strength: 7).strength == 1)
        #expect(ToneCurve(strength: -1).strength == 0)
    }

    @Test func composeWithIdentityBaselineEqualsTheCurve() {
        let baseline = (0..<1024).map { Float($0) / 1023 }
        let curve = ToneCurve(strength: 0.6)
        let composed = ToneCurve.compose(curve: curve, baseline: baseline, count: 1024)
        let direct = curve.table(count: 1024)
        for index in 0..<1024 {
            #expect(abs(Double(composed[index]) - direct[index]) < 1e-3)
        }
    }

    @Test func composeKeepsACalibratedBaseline() {
        // A profile that already bends the response: the result must still end
        // on the profile's own white and stay increasing.
        let baseline = (0..<256).map { Float(pow(Double($0) / 255, 1.1)) * 0.97 }
        let composed = ToneCurve.compose(curve: ToneCurve(strength: 1), baseline: baseline, count: 1024)
        #expect(composed.first == 0)
        #expect(abs(composed.last! - 0.97) < 1e-4)
        for index in 1..<composed.count {
            #expect(composed[index] >= composed[index - 1])
        }
    }
}

private extension ToneCurve {
    static func strengths(for values: [Double]) -> [ToneCurve] { values.map(ToneCurve.init(strength:)) }
}
