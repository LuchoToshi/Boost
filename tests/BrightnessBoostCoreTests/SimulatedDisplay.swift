import Foundation
@testable import BrightnessBoostCore

/// A stand-in for the built-in display that behaves like the measured MacBook
/// Air M5: a 525-nit panel whose slider maximum is scaled to 0.6 while
/// auto-brightness is on, with the cap ramping at 0.08 per second when
/// auto-brightness is toggled.
final class SimulatedDisplay: DisplayHardware {
    let panelMax = 525.0
    var canControlBrightness = true
    var canControlAutoBrightness = true
    private(set) var isAsleep = false

    var slider = 1.0
    var auto = true
    var trueToneOn: Bool? = true
    var nightShiftOn: Bool? = false
    /// The Dynamic Slider cap macOS wants while auto-brightness is on.
    var dimLightScaler = 0.6
    private(set) var scaler = 0.6
    var capNits = 525.0
    var appliedCurve: ToneCurve?
    /// Where macOS' own auto-brightness curve puts the slider when it is switched on.
    var autoCurveSlider = 0.37
    private var autoJumpPending = false

    // The measured slider curve: log2(nits) is linear in the slider, in two segments.
    private func fullRangeNits(_ slider: Double) -> Double {
        if slider <= 0.0625 { return 2 }
        return slider <= 0.5 ? pow(2, 14.014 * slider + 0.1222418) : pow(2, 3.813879 * slider + 5.222301)
    }

    func nits(atSlider slider: Double) -> Double {
        let full = fullRangeNits(slider)
        guard slider > 0.5 else { return full }
        let share = (slider - 0.5) / 0.5
        return min(capNits, full * (1 + (scaler - 1) * share))
    }

    var nits: Double { nits(atSlider: slider) }

    /// Lets simulated time pass: the cap ramps, and macOS applies its pending slider move.
    func advance(_ seconds: Double) {
        let goal = auto ? dimLightScaler : 1.0
        let step = 0.08 * seconds
        scaler = scaler < goal ? min(goal, scaler + step) : max(goal, scaler - step)
        if autoJumpPending {
            slider = autoCurveSlider
            autoJumpPending = false
        }
    }

    func brightness() -> Double? { canControlBrightness ? slider : nil }
    func setBrightness(_ value: Double) { slider = min(max(value, 0), 1) }

    func linearBrightness() -> Double? { canControlBrightness ? nits / panelMax : nil }

    func setLinearBrightness(_ value: Double) {
        let target = value * panelMax
        if target >= nits(atSlider: 1) {
            slider = 1  // clamped to what the slider can reach right now
            return
        }
        var low = 0.0, high = 1.0
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if nits(atSlider: mid) < target { low = mid } else { high = mid }
        }
        slider = high
    }

    func autoBrightness() -> Bool? { canControlAutoBrightness ? auto : nil }

    func setAutoBrightness(_ enabled: Bool) {
        if enabled, !auto { autoJumpPending = true }
        auto = enabled
    }

    func trueTone() -> Bool? { trueToneOn }
    func setTrueTone(_ enabled: Bool) { if trueToneOn != nil { trueToneOn = enabled } }
    func nightShift() -> Bool? { nightShiftOn }
    func setNightShift(_ enabled: Bool) { if nightShiftOn != nil { nightShiftOn = enabled } }

    func status() -> DisplayStatus {
        var status = DisplayStatus()
        status.nits = nits
        status.panelMaxNits = panelMax
        status.capNits = capNits
        status.dynamicSliderEnabled = true
        status.dynamicSliderScaler = scaler
        status.illuminanceLux = 8.5
        status.onBattery = true
        status.edrMaxHeadroom = 2
        status.edrPeakNits = panelMax
        status.trueToneActive = trueToneOn
        return status
    }

    @discardableResult
    func applyToneCurve(_ curve: ToneCurve) -> Bool {
        appliedCurve = curve
        return true
    }

    func restoreGamma() { appliedCurve = nil }
    func toneCurveIsApplied(_ curve: ToneCurve) -> Bool { appliedCurve == curve }

    /// What macOS does on a display change.
    func systemResetsGamma() { appliedCurve = nil }

    func sleep() { isAsleep = true }

    /// Measured on the MacBook Air M5: after display sleep, with auto-brightness
    /// off, macOS puts the slider at 50% whatever it was before.
    func wake() {
        isAsleep = false
        if !auto { slider = 0.5 }
    }
}

final class MemoryStore: RecoveryStoring {
    var saved: OriginalState?
    func load() -> OriginalState? { saved }
    func save(_ state: OriginalState) { saved = state }
    func clear() { saved = nil }
}

/// An engine wired to a simulated display and a clock the test controls.
final class Rig {
    let display = SimulatedDisplay()
    let store = MemoryStore()
    private(set) var clock = Date(timeIntervalSince1970: 1_000_000)
    private(set) var engine: BoostEngine!

    init(configure: (SimulatedDisplay) -> Void = { _ in }) {
        configure(display)
        engine = makeEngine()
    }

    func makeEngine() -> BoostEngine {
        BoostEngine(hardware: display, store: store, now: { [unowned self] in self.clock })
    }

    /// Replaces the engine without a shutdown, as after a crash.
    func crashAndRelaunch() {
        engine = makeEngine()
    }

    /// Runs the app's timer loop for `seconds` of simulated time.
    func run(_ seconds: Double) {
        var elapsed = 0.0
        while elapsed < seconds {
            display.advance(0.25)
            clock += 0.25
            engine.tick()
            elapsed += 0.25
        }
    }
}
