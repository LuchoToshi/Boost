import Foundation
import Testing
@testable import SoundBoostCore

@Suite("Limiter")
struct LimiterTests {
    /// Runs a stereo signal through a limiter in blocks, like the audio thread does.
    func run(_ limiter: Limiter, _ signal: [Float], block: Int = 512) -> [Float] {
        var left = signal, right = signal
        var start = 0
        while start < signal.count {
            let n = min(block, signal.count - start)
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    limiter.process(left: l.baseAddress! + start, right: r.baseAddress! + start, count: n)
                }
            }
            start += n
        }
        return left
    }

    func sine(_ frequency: Double, amplitude: Float, seconds: Double = 1) -> [Float] {
        (0..<Int(48_000 * seconds)).map { amplitude * Float(sin(2 * .pi * frequency * Double($0) / 48_000)) }
    }

    func rms(_ x: ArraySlice<Float>) -> Double {
        (x.reduce(0.0) { $0 + Double($1 * $1) } / Double(x.count)).squareRoot()
    }

    @Test func zeroBoostIsTransparentApartFromTheDelay() {
        let limiter = Limiter(sampleRate: 48_000)
        let input = sine(1000, amplitude: 0.5)
        let output = run(limiter, input)
        let delay = limiter.lookahead
        for i in delay..<input.count { #expect(abs(output[i] - input[i - delay]) < 1e-6) }
    }

    @Test func gainBelowTheCeilingIsExact() {
        let limiter = Limiter(sampleRate: 48_000)
        limiter.gainDB = 12
        let input = sine(1000, amplitude: 0.1)   // -20 dBFS peak, +12 dB lands at -8 dBFS
        let output = run(limiter, input)
        let ratio = rms(output[24_000...]) / rms(input[24_000...])
        #expect(abs(20 * log10(ratio) - 12) < 0.05)
    }

    @Test func noSampleEverPassesTheCeiling() {
        let limiter = Limiter(sampleRate: 48_000)
        limiter.gainDB = 18
        // Full-scale noise with sudden bursts: the worst case for a look-ahead limiter.
        var generator = SystemRandomNumberGenerator()
        let input: [Float] = (0..<96_000).map { i in
            let burst: Float = (i / 4_800) % 2 == 0 ? 1 : 0.05
            return burst * Float.random(in: -1...1, using: &generator)
        }
        let output = run(limiter, input, block: 471)
        #expect(output.allSatisfy { abs($0) <= limiter.ceiling + 1e-6 })
        #expect(output.allSatisfy { $0.isFinite })
    }

    @Test func loudPassagesAreTurnedDownNotClipped() {
        let limiter = Limiter(sampleRate: 48_000)
        limiter.gainDB = 12
        let input = sine(200, amplitude: 0.5)
        let output = run(limiter, input)
        let tail = Array(output[24_000...])
        let peak = tail.map(abs).max() ?? 0
        #expect(abs(peak - limiter.ceiling) < 0.01)
        // A clipped sine has a flat top; a limited one keeps its shape: rms ≈ peak / √2.
        #expect(abs(rms(tail[...]) - Double(peak) / 2.0.squareRoot()) < 0.01)
    }

    @Test func gainChangesRampInsteadOfJumping() {
        let limiter = Limiter(sampleRate: 48_000)
        let input = [Float](repeating: 0.05, count: 9_600)
        _ = run(limiter, Array(input[..<4_800]))
        limiter.gainDB = 12
        let output = run(limiter, Array(input[4_800...]))
        let steps = zip(output.dropFirst(), output).map { abs($0 - $1) }
        #expect((steps.max() ?? 1) < 0.002)
    }

    @Test func metersReportWhatPassed() {
        let limiter = Limiter(sampleRate: 48_000)
        limiter.gainDB = 6
        _ = run(limiter, sine(1000, amplitude: 0.1, seconds: 0.5))
        let meters = limiter.takeMeters()
        #expect(meters != nil)
        #expect(abs((meters?.peakIn ?? 0) - -20) < 0.1)
        #expect(abs((meters?.rmsOut ?? 0) - (meters?.rmsIn ?? 0) - 6) < 0.3)
        #expect(meters?.gainReduction == 0)
        #expect(limiter.takeMeters() == nil, "meters reset after reading")
    }
}
