import AppKit
import BrightnessBoostCore
import os

/// Glue between the engine and the SwiftUI popover. Owns the one timer the app runs.
final class DisplayModel: ObservableObject {
    @Published private(set) var state: BoostEngine.State
    @Published private(set) var canControlBrightness: Bool
    @Published private(set) var edr: EDRInfo?

    let mac = HardwareInfo.current

    private let engine: BoostEngine
    private let hardware: DisplayHardware
    private var timer: Timer?
    private var timerInterval: TimeInterval?
    private var popoverIsOpen = false

    init(hardware: DisplayHardware = SystemDisplayHardware(), store: RecoveryStoring = RecoveryStore()) {
        self.hardware = hardware
        engine = BoostEngine(hardware: hardware, store: store)
        state = engine.state
        canControlBrightness = hardware.canControlBrightness
        edr = EDRInfo.current()
        engine.onChange = { [weak self] in self?.stateChanged($0) }
        thermalStateChanged()
        reschedule()
    }

    private func stateChanged(_ next: BoostEngine.State) {
        let old = state
        state = next
        // Only settings, not the once-a-second readings.
        if old.preset != next.preset || old.boost != next.boost || old.visibility != next.visibility
            || old.nativeWhite != next.nativeWhite || old.autoBrightness != next.autoBrightness
            || old.isModified != next.isModified || old.thermallyLimited != next.thermallyLimited {
            appLog.notice("""
                state: preset \(next.preset?.rawValue ?? "custom", privacy: .public) \
                slider \(next.brightness, format: .fixed(precision: 3)) boost \(next.boost, format: .fixed(precision: 3)) \
                visibility \(next.visibility, format: .fixed(precision: 2)) nativeWhite \(next.nativeWhite) \
                auto \(String(describing: next.autoBrightness), privacy: .public) modified \(next.isModified) \
                nits \(next.status.nits ?? -1, format: .fixed(precision: 0))
                """)
        }
    }

    // MARK: Controls

    func setBrightness(_ value: Double) { engine.setBrightness(value); reschedule() }
    func setBoost(_ value: Double) { engine.setBoost(value); reschedule() }
    func setVisibility(_ value: Double) { engine.setVisibility(value); reschedule() }
    func maximize() { engine.maximize(); reschedule() }
    func apply(_ preset: Preset) { engine.apply(preset); reschedule() }
    func reset() { engine.reset(); reschedule() }
    func dismissRecoveryNote() { engine.acknowledgeRecovery() }

    // MARK: System events

    func popoverDidOpen() {
        popoverIsOpen = true
        refresh()
        reschedule()
    }

    func popoverDidClose() {
        popoverIsOpen = false
        reschedule()
    }

    func displayWillSleep() {
        engine.displayWillSleep()
    }

    /// After wake or a display change.
    func reassert() {
        appLog.notice("reassert after wake or display change")
        engine.reassert()
        canControlBrightness = hardware.canControlBrightness
        edr = EDRInfo.current()
        reschedule()
    }

    func thermalStateChanged() {
        let thermal = ProcessInfo.processInfo.thermalState
        engine.setThermalPressure(serious: thermal == .serious || thermal == .critical)
        reschedule()
    }

    /// Restores the original display settings. Blocks for a moment.
    func shutdown() {
        appLog.notice("shutdown: restoring original settings")
        timer?.invalidate()
        timer = nil
        engine.shutdown()
    }

    // MARK: Timer

    private func refresh() {
        engine.refresh()
        canControlBrightness = hardware.canControlBrightness
        edr = EDRInfo.current()
    }

    /// One timer, as slow as the situation allows:
    ///  - 4 Hz while a backlight target is settling,
    ///  - 1 Hz while the popover is open (live values),
    ///  - every 5 s while the display is modified (brightness keys, gamma resets),
    ///  - none when nothing is modified and the popover is closed.
    private func reschedule() {
        let interval: TimeInterval?
        if engine.needsFastTicks {
            interval = 0.25
        } else if popoverIsOpen {
            interval = 1
        } else if state.isModified {
            interval = 5
        } else {
            interval = nil
        }
        guard interval != timerInterval else { return }
        timer?.invalidate()
        timer = nil
        timerInterval = interval
        guard let interval else { return }

        let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.engine.needsFastTicks {
                self.engine.tick()
                self.canControlBrightness = self.hardware.canControlBrightness
            } else {
                self.refresh()
            }
            self.reschedule()
        }
        next.tolerance = interval * 0.2
        // .common keeps it firing while a slider is being dragged.
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
}

/// What the public NSScreen API says about extended dynamic range on the built-in display.
struct EDRInfo: Equatable {
    /// Headroom in use right now, as a multiple of SDR white. 1 = none.
    var current: Double
    /// The most headroom this display can ever offer.
    var potential: Double

    var isAvailable: Bool { potential > 1.001 }

    static func current() -> EDRInfo? {
        guard let display = SystemDisplayHardware.builtInDisplay() else { return nil }
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[key] as? NSNumber)?.uint32Value == display
        }) else { return nil }
        return EDRInfo(
            current: Double(screen.maximumExtendedDynamicRangeColorComponentValue),
            potential: Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue))
    }
}
