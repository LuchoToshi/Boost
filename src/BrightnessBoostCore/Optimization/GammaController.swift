import CoreGraphics
import Foundation

/// Installs a `ToneCurve` in a display's gamma table using public CoreGraphics API.
///
/// Measured on macOS 27.2: the window server puts the table back by itself when
/// the process that set it exits, including after SIGKILL. A crash therefore
/// cannot leave the tone curve stuck on the display.
public final class GammaController {
    private var baseline: (red: [Float], green: [Float], blue: [Float])?
    private var baselineDisplay: CGDirectDisplayID?

    public init() {}

    private func tableSize(_ display: CGDirectDisplayID) -> Int {
        // 1024 on the built-in panel. Cap it so a huge capacity cannot cost time.
        min(max(Int(CGDisplayGammaTableCapacity(display)), 256), 1024)
    }

    private func readTable(_ display: CGDirectDisplayID) -> (red: [Float], green: [Float], blue: [Float])? {
        let size = tableSize(display)
        var red = [CGGammaValue](repeating: 0, count: size)
        var green = red, blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, UInt32(size), &red, &green, &blue, &count) == .success,
              count >= 2 else { return nil }
        let n = Int(count)
        return (Array(red.prefix(n)), Array(green.prefix(n)), Array(blue.prefix(n)))
    }

    private func composed(_ curve: ToneCurve, _ display: CGDirectDisplayID)
        -> (red: [Float], green: [Float], blue: [Float])? {
        guard let baseline else { return nil }
        let size = tableSize(display)
        return (ToneCurve.compose(curve: curve, baseline: baseline.red, count: size),
                ToneCurve.compose(curve: curve, baseline: baseline.green, count: size),
                ToneCurve.compose(curve: curve, baseline: baseline.blue, count: size))
    }

    @discardableResult
    public func apply(_ curve: ToneCurve, to display: CGDirectDisplayID) -> Bool {
        if baseline == nil || baselineDisplay != display {
            // First use: the table still holds what the colour profile installed.
            guard let table = readTable(display) else { return false }
            baseline = table
            baselineDisplay = display
        }
        guard let table = composed(curve, display) else { return false }
        return CGSetDisplayTransferByTable(display, UInt32(table.red.count), table.red, table.green, table.blue) == .success
    }

    public func restore() {
        guard baseline != nil else { return }
        CGDisplayRestoreColorSyncSettings()
        baseline = nil
        baselineDisplay = nil
    }

    /// Reads the table back from the display and compares it with what `curve` should give.
    public func isApplied(_ curve: ToneCurve, to display: CGDirectDisplayID) -> Bool {
        guard baselineDisplay == display,
              let expected = composed(curve, display),
              let actual = readTable(display), actual.red.count >= 2 else { return false }
        // The readback can have a different length than what was written.
        for fraction in [0.1, 0.25, 0.5, 0.75, 0.9] {
            let want = expected.red[Int(fraction * Double(expected.red.count - 1))]
            let have = actual.red[Int(fraction * Double(actual.red.count - 1))]
            if abs(want - have) > 0.01 { return false }
        }
        return true
    }
}
