import AppKit
import BrightnessBoostCore
import ServiceManagement
import SwiftUI

/// Command-line modes of the app binary, for testing on the real display.
/// None of them runs unless asked for; the menu bar app never calls them.
enum DisplayDiagnostics {
    static let bundleIdentifier = "local.boost"

    static let usage = """
        Brightness Boost

          (no arguments)        run the menu bar app
          --status              print what macOS reports about the display; changes nothing
          --selftest            drive the real display through every feature and restore it (about a minute)
          --hold <preset>       apply a preset and keep running; kill -9 it to test crash recovery
          --login-item-test     register, check and unregister the login item (run from the installed app)
          --version

        Presets: \(Preset.allCases.map(\.rawValue).joined(separator: ", "))
        """

    static func run(command: String, arguments: [String]) -> Int32 {
        switch command {
        case "--status":
            return status()
        case "--selftest":
            return guarded { selfTest() }
        case "--hold":
            guard let preset = arguments.first.flatMap(Preset.init(rawValue:)) else { return fail(usage) }
            return guarded { hold(preset) }
        case "--login-item-test":
            return loginItemTest()
        case "--version":
            print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build")
            return 0
        case "--help":
            print(usage)
            return 0
        default:
            return fail(usage)
        }
    }

    /// True when another copy of the app is running.
    static func otherInstanceIsRunning() -> Bool {
        let own = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .contains { $0.processIdentifier != own }
    }

    // MARK: - Guard

    /// The modes below change the display. They must not run next to the app,
    /// or on top of settings a crashed run has not restored yet.
    private static func guarded(_ body: () -> Int32) -> Int32 {
        if otherInstanceIsRunning() {
            return fail("Brightness Boost is running. Quit it first.")
        }
        if FileManager.default.fileExists(atPath: RecoveryStore.defaultURL.path) {
            return fail("A previous run left settings to restore. Launch the app once, then try again.")
        }
        return body()
    }

    private static func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        return 2
    }

    // MARK: - Status

    private static func status() -> Int32 {
        let mac = HardwareInfo.current
        let hardware = SystemDisplayHardware()
        let status = hardware.status()

        func show(_ label: String, _ value: Any?) {
            let text = value.map { "\($0)" } ?? "not reported"
            print(label.padding(toLength: 26, withPad: " ", startingAt: 0) + text)
        }

        show("Mac", "\(mac.productName) (\(mac.modelIdentifier)), \(mac.chip), macOS \(mac.osVersion)")
        show("Built-in display", SystemDisplayHardware.builtInDisplay())
        show("Can set brightness", hardware.canControlBrightness)
        show("Can set auto-brightness", hardware.canControlAutoBrightness)
        show("Slider", hardware.brightness())
        show("Backlight fraction", hardware.linearBrightness())
        show("Auto-brightness", hardware.autoBrightness())
        show("True Tone", hardware.trueTone())
        show("Night Shift", hardware.nightShift())
        show("Backlight nits", status.nits)
        show("Slider maximum nits", status.normalMaxNits)
        show("Panel maximum nits", status.panelMaxNits)
        show("System cap nits", status.capNits)
        show("Boost headroom nits", status.boostHeadroomNits)
        show("Dynamic slider", status.dynamicSliderEnabled.map { "\($0), scaler \(status.dynamicSliderScaler.map { "\($0)" } ?? "?")" })
        show("Ambient lux", status.illuminanceLux)
        show("On battery", status.onBattery)
        show("Low power display", status.ecoMode)
        show("White gains RGB", status.whiteGains)
        show("Gamma table at 50%", SystemDisplayHardware.builtInDisplay().flatMap { gammaSample($0, at: 0.5) })
        show("EDR peak nits", status.edrPeakNits)
        _ = NSApplication.shared
        show("EDR headroom", EDRInfo.current().map { "\($0.current) now, \($0.potential) potential" })
        show("Thermal state", ProcessInfo.processInfo.thermalState.rawValue)
        show("Recovery file", FileManager.default.fileExists(atPath: RecoveryStore.defaultURL.path) ? "present" : "none")
        show("App running", otherInstanceIsRunning())
        return 0
    }

    // MARK: - Self test

    private struct Report {
        var failures = 0

        mutating func check(_ name: String, _ passed: Bool, _ detail: String = "") {
            print("\(passed ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : "  [\(detail)]")")
            if !passed { failures += 1 }
        }

        func note(_ text: String) { print("      \(text)") }
    }

    /// Ticks the engine like the app does until the backlight has stopped moving.
    private static func settle(_ engine: BoostEngine, timeout: TimeInterval = 45) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            Thread.sleep(forTimeInterval: 0.25)
            engine.tick()
        } while engine.needsFastTicks && Date() < deadline

        // The driver fades to a new level; wait until the reported nits hold still.
        var last = engine.state.status.nits ?? 0
        var steady = 0
        while steady < 4 && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.25)
            engine.refresh()
            let nits = engine.state.status.nits ?? 0
            steady = abs(nits - last) < 0.5 ? steady + 1 : 0
            last = nits
        }
    }

    private static func gammaSample(_ display: CGDirectDisplayID, at fraction: Double) -> Float? {
        var red = [CGGammaValue](repeating: 0, count: 1024)
        var green = red, blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, 1024, &red, &green, &blue, &count) == .success,
              count >= 2 else { return nil }
        return red[Int(fraction * Double(count - 1))]
    }

    private static func selfTest() -> Int32 {
        var report = Report()
        let hardware = SystemDisplayHardware()
        guard let display = SystemDisplayHardware.builtInDisplay() else {
            return fail("No built-in display found.")
        }
        // A private recovery file, so a failing test cannot confuse the real app.
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("brightnessboost-selftest-\(ProcessInfo.processInfo.processIdentifier).json")
        let store = RecoveryStore(url: storeURL)
        let engine = BoostEngine(hardware: hardware, store: store)
        defer {
            engine.shutdown()
            store.clear()
        }

        let slider0 = hardware.brightness()
        let auto0 = hardware.autoBrightness()
        let trueTone0 = hardware.trueTone()
        let nightShift0 = hardware.nightShift()
        let nits0 = engine.state.status.nits
        let mid0 = gammaSample(display, at: 0.5)
        let white0 = gammaSample(display, at: 1)
        let black0 = gammaSample(display, at: 0)
        let fileExists = { FileManager.default.fileExists(atPath: storeURL.path) }

        print("Baseline: slider \(slider0 ?? -1), auto \(String(describing: auto0)), True Tone \(String(describing: trueTone0)), Night Shift \(String(describing: nightShift0)), \(nits0 ?? -1) nits")

        report.check("brightness control available", hardware.canControlBrightness)
        report.check("auto-brightness control available", hardware.canControlAutoBrightness)
        report.check("macOS reports nits and panel maximum",
                     engine.state.status.nits != nil && engine.state.status.panelMaxNits != nil)
        guard report.failures == 0, let slider0, let nits0, let mid0, let white0, let black0,
              let panelMax = engine.state.status.panelMaxNits else {
            print("Cannot continue without those.")
            return 1
        }
        let nitsTolerance = panelMax * 0.03

        // 1. Visibility Boost: software only.
        engine.setVisibility(0.6)
        settle(engine)
        let mid1 = gammaSample(display, at: 0.5) ?? 0
        report.check("tone curve is on the display", hardware.toneCurveIsApplied(ToneCurve(strength: 0.6)))
        report.check("tone curve lifts mid-grey", mid1 > mid0 + 0.05, "gamma table at 50%: \(mid0) to \(mid1)")
        report.check("white is not moved", abs((gammaSample(display, at: 1) ?? 0) - white0) < 0.002)
        report.check("black is not moved", abs((gammaSample(display, at: 0) ?? 1) - black0) < 0.002)
        report.check("tone curve adds no backlight", abs((engine.state.status.nits ?? 0) - nits0) <= nitsTolerance,
                     "\(nits0) to \(engine.state.status.nits ?? -1) nits")
        report.check("recovery file written while modified", fileExists())

        engine.reset()
        settle(engine)
        report.check("reset restores the gamma table", abs((gammaSample(display, at: 0.5) ?? 0) - mid0) < 0.002)
        report.check("recovery file removed after reset", !fileExists())

        // 2. Physical boost.
        let boostWasAvailable = engine.state.boostAvailable
        let base = engine.state.status.normalMaxNits ?? 0
        let ceiling = engine.state.status.ceilingNits ?? 0
        print("Slider maximum \(base) nits, ceiling \(ceiling) nits, boost available: \(boostWasAvailable)")

        engine.apply(.maximum)
        settle(engine)
        let maximumNits = engine.state.status.nits ?? 0
        if boostWasAvailable {
            report.check("Maximum reaches the ceiling", maximumNits >= ceiling - nitsTolerance,
                         "\(maximumNits) of \(ceiling) nits, was \(nits0)")
            report.check("Maximum is real extra light over the slider maximum", maximumNits > base + nitsTolerance,
                         "+\(maximumNits - base) nits")
            report.check("auto-brightness paused during boost", hardware.autoBrightness() == false)
            report.check("engine reports boost at 100%", engine.state.boost == 1)

            engine.setBoost(0.5)
            settle(engine)
            let half = engine.state.status.nits ?? 0
            let expected = base + 0.5 * (ceiling - base)
            report.check("boost slider at 50% lands halfway", abs(half - expected) <= nitsTolerance,
                         "\(half) nits, expected \(expected)")

            // Dragging boost to zero must not take the slider away: macOS needs
            // about five seconds to lower its cap, and reports a maximum that is
            // too high in the meantime.
            engine.setBoost(0)
            var offered = engine.state.boostAvailable
            var rangeHeld = true
            let rampEnd = Date().addingTimeInterval(8)
            while Date() < rampEnd {
                Thread.sleep(forTimeInterval: 0.25)
                engine.tick()
                offered = offered && engine.state.boostAvailable
                if engine.state.capRecovering, let range = engine.state.boostRange {
                    rangeHeld = rangeHeld && abs(range.base - base) <= nitsTolerance
                }
            }
            settle(engine)
            let zero = engine.state.status.nits ?? 0
            report.check("boost stays on offer while macOS lowers its cap", offered)
            report.check("boost range holds during that ramp", rangeHeld)
            report.check("boost at 0 is back at the slider maximum", abs(zero - base) <= nitsTolerance,
                         "\(zero) nits, slider maximum \(base)")
            report.check("auto-brightness back on at boost 0", hardware.autoBrightness() == auto0)

            engine.setBoost(1)
            settle(engine)
            let again = engine.state.status.nits ?? 0
            report.check("boost reaches the ceiling again after 0", again >= ceiling - nitsTolerance,
                         "\(again) of \(ceiling) nits")
        } else {
            report.note("No headroom right now (bright room, mains power or auto-brightness off): boost steps skipped.")
            report.check("Maximum puts the slider at 100%", abs((hardware.brightness() ?? 0) - 1) < 0.02)
            report.check("engine does not claim a boost it cannot give", engine.state.boost == 0)
        }
        report.check("Maximum installs the full tone curve", hardware.toneCurveIsApplied(ToneCurve(strength: 1)))
        if trueTone0 == true {
            report.check("True Tone paused by Maximum", hardware.trueTone() == false)
        }
        if nightShift0 == true {
            report.check("Night Shift paused by Maximum", hardware.nightShift() == false)
        }

        // 3. Leaving boost with the brightness slider.
        engine.setBrightness(0.5)
        settle(engine)
        report.check("brightness slider ends boost", engine.state.boost == 0)
        report.check("auto-brightness handed back", hardware.autoBrightness() == auto0)
        report.check("slider holds at 50%", abs((hardware.brightness() ?? 0) - 0.5) < 0.02,
                     "slider \(hardware.brightness() ?? -1)")

        // 4. Full restore from a preset.
        engine.apply(.outdoor)
        settle(engine)
        engine.reset()
        settle(engine)
        report.check("reset restores the slider", abs((hardware.brightness() ?? 0) - slider0) < 0.02,
                     "\(slider0) and now \(hardware.brightness() ?? -1)")
        report.check("reset restores auto-brightness", hardware.autoBrightness() == auto0)
        report.check("reset restores True Tone", hardware.trueTone() == trueTone0)
        report.check("reset restores Night Shift", hardware.nightShift() == nightShift0)
        report.check("reset restores the gamma table", abs((gammaSample(display, at: 0.5) ?? 0) - mid0) < 0.002)
        report.check("engine reports nothing modified", !engine.state.isModified && engine.state.preset == .normal)
        report.check("recovery file removed", !fileExists())
        report.note("Backlight now \(engine.state.status.nits ?? -1) nits, was \(nits0) at the start.")

        print(report.failures == 0 ? "\nAll checks passed." : "\n\(report.failures) check(s) failed.")
        return report.failures == 0 ? 0 : 1
    }

    // MARK: - Hold

    private static func hold(_ preset: Preset) -> Int32 {
        let engine = BoostEngine(hardware: SystemDisplayHardware(), store: RecoveryStore())
        engine.apply(preset)
        settle(engine)
        print("Holding \(preset.rawValue): \(engine.state.status.nits ?? -1) nits, boost \(engine.state.boost), visibility \(engine.state.visibility). pid \(ProcessInfo.processInfo.processIdentifier)")
        fflush(stdout)
        while true {
            Thread.sleep(forTimeInterval: 1)
            engine.tick()
        }
    }

    private static func loginItemTest() -> Int32 {
        let service = SMAppService.mainApp
        print("before: \(service.status.rawValue)")
        guard service.status != .enabled else {
            print("Already enabled by the user. Left alone.")
            return 0
        }
        do {
            try service.register()
            let registered = service.status
            print("after register: \(registered.rawValue)")
            try service.unregister()
            print("after unregister: \(service.status.rawValue)")
            return registered == .enabled ? 0 : 1
        } catch {
            print("failed: \(error)")
            try? service.unregister()
            return 1
        }
    }
}
