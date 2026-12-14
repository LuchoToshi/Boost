import Foundation

/// The app's state machine. Owns every change made to the display and knows
/// how to undo all of it.
///
/// Two independent kinds of gain, never mixed up in the UI:
///  - Physical: real backlight. The brightness slider, plus "boost", which
///    unlocks the part of the panel range macOS holds back (see below).
///  - Software: the Visibility tone curve. No extra light.
///
/// How boost works on this hardware (measured, docs/measurements.md): with
/// auto-brightness on, macOS scales the top of the brightness slider down in
/// dim light and on battery ("Dynamic Slider", e.g. 0.6 × 525 = 315 nits).
/// With auto-brightness off the cap ramps to 1.0 over about five seconds and
/// the slider reaches the full 525 nits. Boost suspends auto-brightness and
/// drives the backlight to a point between the capped and the full maximum.
/// The panel maximum itself is never exceeded.
public final class BoostEngine {
    public struct State: Equatable, Sendable {
        /// The preset in effect, or nil after a manual slider change.
        public var preset: Preset? = .normal
        /// macOS brightness slider, 0…1. Reads 1 while boost is active.
        public var brightness: Double = 1
        /// Share of the real backlight headroom in use, 0…1.
        public var boost: Double = 0
        /// Tone-curve strength, 0…1.
        public var visibility: Double = 0
        /// True Tone and Night Shift are paused by the app.
        public var nativeWhite = false
        /// The slider maximum in nits at the moment boost was engaged.
        public var boostBaseNits: Double?
        /// Boost just ended and macOS is still lowering its cap back (about five
        /// seconds). Until that is done the reported slider maximum is too high,
        /// so `boostBaseNits` stays in use.
        public var capRecovering = false
        /// Something differs from the original settings.
        public var isModified = false
        /// The last run ended without restoring; settings were restored at launch.
        public var recoveredFromCrash = false
        /// Boost was dropped because macOS reported serious thermal pressure.
        public var thermallyLimited = false
        public var autoBrightness: Bool?
        public var status = DisplayStatus()

        /// Boost can add real light right now, or is already doing so.
        public var boostAvailable: Bool {
            guard !thermallyLimited else { return false }
            return boost > 0 || (autoBrightness == true && (capRecovering || status.boostHeadroomNits > 0))
        }

        /// The backlight range boost spans, in nits: slider maximum → ceiling.
        public var boostRange: (base: Double, ceiling: Double)? {
            guard let ceiling = status.ceilingNits else { return nil }
            guard let base = boost > 0 || capRecovering ? boostBaseNits : status.normalMaxNits else { return nil }
            return (base, ceiling)
        }
    }

    public private(set) var state = State()
    public var onChange: ((State) -> Void)?

    /// True while a pending backlight target needs `tick()` a few times a second.
    public var needsFastTicks: Bool { settle != nil }

    private let hardware: DisplayHardware
    private let store: RecoveryStoring
    private let now: () -> Date
    private var original: OriginalState?
    private var settle: Settle?
    private var lastScaler: Double?
    private var scalerChangedAt = Date.distantPast
    /// The display is off, or was and has not been put right yet.
    private var awaitingWake = false
    private var wakeGraceUntil = Date.distantPast
    /// A backlight level the app did not set, seen once. Acted on when the
    /// next reading confirms it, so a fade is not mistaken for the brightness keys.
    private var unexplainedLinear: Double?
    private var capRecoveringSince = Date.distantPast

    private enum Target: Equatable {
        /// The macOS slider position. Held for a fixed window: after
        /// auto-brightness comes back on, macOS may move the slider once.
        case slider(Double)
        /// A backlight level as a fraction of the panel maximum. Held until it
        /// is reached and the Dynamic Slider cap has stopped ramping.
        case linear(Double)
    }

    private struct Settle {
        var target: Target
        var startedAt: Date
    }

    static let sliderSettleSeconds: TimeInterval = 2.5
    /// The cap ramps at about 0.08 per second (0.6 → 1.0 in 5 s, measured).
    /// A linear target is held at least this long, and until the cap is steady.
    static let linearSettleMinimum: TimeInterval = 1.5
    static let capSteadySeconds: TimeInterval = 1.0
    /// Give up enforcing after this long; `refresh` then reports what the display does.
    static let settleTimeout: TimeInterval = 30
    /// After wake macOS resets the backlight on its own (measured: to 50% of
    /// the slider when auto-brightness is off). For this long a moved backlight
    /// is put back instead of being read as a choice by the user.
    static let wakeGraceSeconds: TimeInterval = 10
    /// Longest the cap is given to come back down after boost ends.
    static let capRecoveryTimeout: TimeInterval = 10
    static let tolerance = 0.006

    public init(hardware: DisplayHardware, store: RecoveryStoring, now: @escaping () -> Date = Date.init) {
        self.hardware = hardware
        self.store = store
        self.now = now

        if let saved = store.load() {
            // The previous run died while the display was modified.
            original = saved
            restoreOriginal()
            state.recoveredFromCrash = true
        }
        refresh()
    }

    // MARK: - Reading

    /// Re-reads the display and folds in changes made outside the app
    /// (brightness keys, System Settings, a gamma reset by macOS).
    public func refresh() {
        if hardware.isAsleep {
            awaitingWake = true
            return
        }
        if awaitingWake {
            reassert()
            return
        }
        var next = state
        next.status = hardware.status()
        next.autoBrightness = hardware.autoBrightness()
        trackCap(next.status.dynamicSliderScaler)
        finishCapRecovery(&next)

        if next.boost > 0 {
            reconcileBoost(&next)
        } else if settle == nil, let slider = hardware.brightness() {
            next.brightness = slider
        }
        commit(next)

        if state.visibility > 0 {
            let curve = ToneCurve(strength: state.visibility)
            if !hardware.toneCurveIsApplied(curve) { hardware.applyToneCurve(curve) }
        }
    }

    /// Call about four times a second while `needsFastTicks` is true.
    public func tick() {
        // Cap movement is tracked by `refresh`; one tick of lag does not matter here.
        if !awaitingWake, !hardware.isAsleep, let pending = settle {
            let reached = enforce(pending.target)
            let elapsed = now().timeIntervalSince(pending.startedAt)
            switch pending.target {
            case .slider:
                if elapsed >= Self.sliderSettleSeconds { settle = nil }
            case .linear:
                let capSteady = now().timeIntervalSince(scalerChangedAt) >= Self.capSteadySeconds
                if (reached && capSteady && elapsed >= Self.linearSettleMinimum) || elapsed >= Self.settleTimeout {
                    settle = nil
                }
            }
        }
        refresh()
    }

    // MARK: - Controls

    public func setBrightness(_ value: Double) {
        let value = clamp(value)
        guard hardware.canControlBrightness else { return }
        captureOriginalIfNeeded()

        var next = state
        var toggledAuto = false
        if next.boost > 0 {
            // Boost sits on top of 100%. Staying at the top keeps it.
            if value >= 0.999 { return }
            endBoost(&next)
            toggledAuto = true
        }
        hardware.setBrightness(value)
        next.brightness = value
        next.preset = nil
        settle = toggledAuto ? Settle(target: .slider(value), startedAt: now()) : nil
        commit(next)
    }

    public func setBoost(_ value: Double) {
        let value = clamp(value)
        var next = state
        applyBoost(value, to: &next)
        next.preset = nil
        commit(next)
    }

    public func setVisibility(_ value: Double) {
        let value = clamp(value)
        var next = state
        applyVisibility(value, to: &next)
        next.preset = nil
        commit(next)
    }

    /// The Max button: slider to 100% and every nit of real headroom.
    public func maximize() {
        var next = state
        applyFullBacklight(&next)
        next.preset = nil
        commit(next)
    }

    public func apply(_ preset: Preset) {
        guard let recipe = preset.recipe else {
            reset()
            return
        }
        var next = state
        applyNativeWhite(recipe.nativeWhite, to: &next)
        if recipe.fullBacklight {
            applyFullBacklight(&next)
        } else if next.boost > 0 {
            // Give the backlight back to macOS at the brightness it had.
            endBoost(&next)
            let slider = original?.brightness ?? 1
            hardware.setBrightness(slider)
            next.brightness = slider
            settle = Settle(target: .slider(slider), startedAt: now())
        }
        applyVisibility(recipe.visibility, to: &next)
        next.preset = preset
        commit(next)
    }

    /// Restores the original settings. Safe to call when nothing is modified.
    public func reset() {
        restoreOriginal()
        refresh()
    }

    // MARK: - System events

    /// The display is about to turn off. Until `reassert` runs, nothing macOS
    /// does to the backlight counts as a choice by the user.
    public func displayWillSleep() {
        awaitingWake = true
    }

    /// After wake or a display change macOS may reset the gamma table and it
    /// resets the backlight. Put the chosen state back.
    public func reassert() {
        guard !hardware.isAsleep else {
            awaitingWake = true
            return
        }
        awaitingWake = false
        unexplainedLinear = nil
        wakeGraceUntil = now().addingTimeInterval(Self.wakeGraceSeconds)

        if state.visibility > 0 {
            let curve = ToneCurve(strength: state.visibility)
            if !hardware.toneCurveIsApplied(curve) {
                // macOS put the profile's table back. Read it afresh: the profile may have changed.
                hardware.restoreGamma()
                hardware.applyToneCurve(curve)
            }
        }
        if state.boost > 0, let target = boostLinearTarget(state) {
            driveBacklight(to: target)
        }
        refresh()
    }

    /// Thermal protection: under serious pressure the app stops asking for
    /// extra backlight and hands control back to macOS.
    public func setThermalPressure(serious: Bool) {
        var next = state
        if serious, next.boost > 0 {
            endBoost(&next)
            hardware.setBrightness(1)
            next.brightness = 1
            next.preset = nil
            settle = Settle(target: .slider(1), startedAt: now())
        }
        next.thermallyLimited = serious
        commit(next)
    }

    /// Restores everything and blocks briefly so the last brightness write lands.
    /// For quit, logout and termination signals.
    public func shutdown() {
        restoreOriginal()
        if let pending = settle {
            // Auto-brightness was just switched back on; macOS may move the slider once.
            Thread.sleep(forTimeInterval: 0.35)
            enforce(pending.target)
        }
        settle = nil
    }

    public func acknowledgeRecovery() {
        var next = state
        next.recoveredFromCrash = false
        commit(next)
    }

    // MARK: - Internals

    private func applyFullBacklight(_ next: inout State) {
        guard hardware.canControlBrightness else { return }
        if next.boostAvailable, hardware.canControlAutoBrightness {
            applyBoost(1, to: &next)
        } else {
            captureOriginalIfNeeded()
            hardware.setBrightness(1)
            next.brightness = 1
        }
    }

    private func applyBoost(_ value: Double, to next: inout State) {
        guard hardware.canControlBrightness, hardware.canControlAutoBrightness else { return }

        if value <= 0.001 {
            guard next.boost > 0 else { return }
            endBoost(&next)
            hardware.setBrightness(1)
            next.brightness = 1
            settle = Settle(target: .slider(1), startedAt: now())
            return
        }

        guard next.boostAvailable else { return }
        captureOriginalIfNeeded()
        if next.boost == 0 {
            // Mid-recovery the reported maximum is still on its way down; the
            // base from the boost that just ended is the right one.
            guard let base = next.capRecovering ? next.boostBaseNits : next.status.normalMaxNits else { return }
            next.boostBaseNits = base
            next.capRecovering = false
            hardware.setAutoBrightness(false)
        }
        next.boost = value
        next.brightness = 1
        guard let target = boostLinearTarget(next) else { return }
        hardware.setLinearBrightness(target)
        settle = Settle(target: .linear(target), startedAt: now())
    }

    /// Takes the backlight back from macOS and drives it to `target`.
    private func driveBacklight(to target: Double) {
        if hardware.autoBrightness() != false { hardware.setAutoBrightness(false) }
        hardware.setLinearBrightness(target)
        settle = Settle(target: .linear(target), startedAt: now())
    }

    /// Hands auto-brightness back. The caller sets the slider afterwards.
    private func endBoost(_ next: inout State) {
        let auto = original?.autoBrightness ?? true
        hardware.setAutoBrightness(auto)
        // The cached value is from before the switch; without this the boost
        // slider would read "not available" until the next refresh.
        next.autoBrightness = auto
        markBoostEnded(&next)
    }

    private func markBoostEnded(_ next: inout State) {
        guard next.boost > 0 else { return }
        next.boost = 0
        next.capRecovering = next.boostBaseNits != nil
        capRecoveringSince = now()
    }

    private func finishCapRecovery(_ next: inout State) {
        guard next.capRecovering else {
            if next.boost == 0 { next.boostBaseNits = nil }
            return
        }
        let elapsed = now().timeIntervalSince(capRecoveringSince)
        let capSteady = now().timeIntervalSince(scalerChangedAt) >= Self.capSteadySeconds
        let autoIsOn = next.autoBrightness == true
        if !autoIsOn || elapsed >= Self.capRecoveryTimeout || (capSteady && elapsed >= Self.linearSettleMinimum) {
            next.capRecovering = false
            next.boostBaseNits = nil
        }
    }

    private func applyVisibility(_ value: Double, to next: inout State) {
        if value <= 0.001 {
            if next.visibility > 0 { hardware.restoreGamma() }
            next.visibility = 0
            return
        }
        captureOriginalIfNeeded()
        if hardware.applyToneCurve(ToneCurve(strength: value)) {
            next.visibility = value
        }
    }

    private func applyNativeWhite(_ enabled: Bool, to next: inout State) {
        guard enabled != next.nativeWhite else { return }
        captureOriginalIfNeeded()
        // Only what was on gets paused, and only that gets switched back.
        if original?.trueTone == true { hardware.setTrueTone(!enabled) }
        if original?.nightShift == true { hardware.setNightShift(!enabled) }
        next.nativeWhite = enabled
    }

    private func boostLinearTarget(_ state: State) -> Double? {
        guard let range = state.boostRange, let panelMax = state.status.panelMaxNits, panelMax > 0 else { return nil }
        let nits = range.base + state.boost * (range.ceiling - range.base)
        return min(max(nits / panelMax, 0), 1)
    }

    /// Someone else may have changed things while boost was on.
    private func reconcileBoost(_ next: inout State) {
        // While a target is settling the app itself just toggled auto-brightness.
        guard settle == nil else { return }
        if next.autoBrightness == true {
            // Auto-brightness was switched back on outside the app: macOS owns
            // the backlight again.
            markBoostEnded(&next)
            next.preset = nil
            if let slider = hardware.brightness() { next.brightness = slider }
            return
        }
        guard let range = next.boostRange, range.ceiling > range.base,
              let panelMax = next.status.panelMaxNits, panelMax > 0,
              let linear = hardware.linearBrightness(),
              let target = boostLinearTarget(next) else { return }
        guard abs(linear - target) > Self.tolerance * 2 else {
            unexplainedLinear = nil
            return
        }
        if now() < wakeGraceUntil {
            // macOS moved it while waking the display. Put it back.
            driveBacklight(to: target)
            return
        }
        // Wait for a second reading at the same level before believing it.
        guard let seen = unexplainedLinear, abs(seen - linear) <= Self.tolerance else {
            unexplainedLinear = linear
            return
        }
        unexplainedLinear = nil

        // The brightness keys moved the backlight.
        let nits = linear * panelMax
        if nits > range.base {
            next.boost = min(1, (nits - range.base) / (range.ceiling - range.base))
            next.preset = nil
        } else {
            // Below the normal maximum: boost is over. Keep the level they chose
            // through the moment auto-brightness comes back, then let macOS be.
            endBoost(&next)
            hardware.setLinearBrightness(linear)
            let slider = hardware.brightness() ?? next.brightness
            next.brightness = slider
            next.preset = nil
            settle = Settle(target: .slider(slider), startedAt: now())
        }
    }

    /// Re-sends the target when the display is off it. Returns true when it is on target.
    @discardableResult
    private func enforce(_ target: Target) -> Bool {
        switch target {
        case let .slider(value):
            guard let current = hardware.brightness() else { return false }
            if abs(current - value) <= Self.tolerance { return true }
            hardware.setBrightness(value)
        case let .linear(value):
            guard let current = hardware.linearBrightness() else { return false }
            if abs(current - value) <= Self.tolerance { return true }
            hardware.setLinearBrightness(value)
        }
        return false
    }

    private func trackCap(_ scaler: Double?) {
        guard let scaler else { return }
        if let last = lastScaler, abs(last - scaler) < 0.002 { return }
        lastScaler = scaler
        scalerChangedAt = now()
    }

    private func captureOriginalIfNeeded() {
        guard original == nil else { return }
        let snapshot = OriginalState(
            brightness: hardware.brightness() ?? state.brightness,
            autoBrightness: hardware.autoBrightness(),
            trueTone: hardware.trueTone(),
            nightShift: hardware.nightShift(),
            savedAt: now())
        original = snapshot
        store.save(snapshot)
    }

    private func restoreOriginal() {
        hardware.restoreGamma()
        var next = state
        next.visibility = 0
        markBoostEnded(&next)
        next.nativeWhite = false
        next.preset = .normal
        next.isModified = false

        if let original {
            if original.trueTone == true, hardware.trueTone() == false { hardware.setTrueTone(true) }
            if original.nightShift == true, hardware.nightShift() == false { hardware.setNightShift(true) }

            var toggledAuto = false
            if let auto = original.autoBrightness, hardware.autoBrightness() != auto {
                hardware.setAutoBrightness(auto)
                toggledAuto = true
            }
            hardware.setBrightness(original.brightness)
            next.brightness = original.brightness
            settle = toggledAuto ? Settle(target: .slider(original.brightness), startedAt: now()) : nil
        } else {
            settle = nil
        }
        original = nil
        store.clear()
        guard next != state else { return }
        state = next
        onChange?(next)
    }

    private func commit(_ next: State) {
        var next = next
        next.isModified = original != nil
        guard next != state else { return }
        state = next
        onChange?(next)
    }

    private func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}
