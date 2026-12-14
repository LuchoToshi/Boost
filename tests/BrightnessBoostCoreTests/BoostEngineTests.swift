import Foundation
import Testing
@testable import BrightnessBoostCore

@Suite("Boost engine")
struct BoostEngineTests {
    // MARK: Starting state

    @Test func startsUntouched() {
        let rig = Rig()
        #expect(rig.engine.state.preset == .normal)
        #expect(!rig.engine.state.isModified)
        #expect(rig.store.saved == nil)
        #expect(rig.display.auto)
        #expect(abs(rig.display.nits - 315) < 1)
    }

    @Test func boostIsOfferedOnlyWhenMacOSHoldsLightBack() {
        let dim = Rig()
        #expect(dim.engine.state.boostAvailable)
        let range = dim.engine.state.boostRange
        #expect(abs(range!.base - 315) < 1)
        #expect(range!.ceiling == 525)

        // Auto-brightness already off: the slider reaches the full panel.
        let manual = Rig { $0.auto = false; $0.advance(10) }
        #expect(!manual.engine.state.boostAvailable)

        // Bright surroundings: macOS has lifted the cap itself.
        let sunny = Rig { $0.dimLightScaler = 1; $0.advance(10) }
        #expect(!sunny.engine.state.boostAvailable)
    }

    // MARK: Physical boost

    @Test func maximizeReachesThePanelMaximum() {
        let rig = Rig()
        rig.engine.maximize()
        #expect(!rig.display.auto)
        #expect(rig.engine.needsFastTicks)
        rig.run(9)
        #expect(abs(rig.display.nits - 525) < 1)
        #expect(rig.engine.state.boost == 1)
        #expect(rig.engine.state.brightness == 1)
        #expect(abs(rig.engine.state.boostBaseNits! - 315) < 1)
        #expect(!rig.engine.needsFastTicks)
        #expect(rig.engine.state.isModified)
    }

    @Test func halfBoostLandsHalfwayBetweenCapAndPanel() {
        let rig = Rig()
        rig.engine.setBoost(0.5)
        rig.run(9)
        #expect(abs(rig.display.nits - 420) < 4)
        #expect(abs(rig.engine.state.boost - 0.5) < 0.02)
    }

    @Test func boostNeverAsksForMoreThanTheSystemCap() {
        let rig = Rig { $0.capNits = 450 }
        rig.engine.maximize()
        rig.run(9)
        #expect(rig.display.nits <= 450.5)
    }

    @Test func boostToZeroHandsBacklightBackToMacOS() {
        let rig = Rig()
        rig.engine.setBoost(1)
        rig.run(9)
        rig.engine.setBoost(0)
        rig.run(9)
        #expect(rig.display.auto)
        #expect(rig.engine.state.boost == 0)
        #expect(abs(rig.display.slider - 1) < 0.01)
        #expect(abs(rig.display.nits - 315) < 1)
    }

    // Found on the real display: at boost 0 the slider vanished under the cursor,
    // because macOS still reported the lifted cap for a moment.
    @Test func boostStaysOnOfferWhileTheCapComesBackDown() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.engine.setBoost(0)
        #expect(rig.engine.state.boostAvailable)
        for _ in 0..<32 {
            rig.run(0.25)
            #expect(rig.engine.state.boostAvailable)
            #expect(abs((rig.engine.state.boostRange?.base ?? 0) - 315) < 1, "the range must not shrink with the ramp")
        }
        #expect(!rig.engine.state.capRecovering)
        #expect(rig.engine.state.boostBaseNits == nil)
    }

    @Test func boostAgainRightAfterEndingItUsesTheRealBase() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.engine.setBoost(0)
        rig.run(1)  // cap is on its way down: macOS reports about 480 nits as the maximum
        rig.engine.setBoost(0.5)
        rig.run(9)
        #expect(abs(rig.display.nits - 420) < 4)
    }

    @Test func noOfferIsLeftBehindWhenTheRoomGotBright() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.display.dimLightScaler = 1.0  // macOS no longer holds anything back
        rig.engine.setBoost(0)
        rig.run(12)
        #expect(!rig.engine.state.boostAvailable)
        #expect(rig.engine.state.boostRange?.base == 525)
    }

    @Test func loweringBrightnessEndsTheBoost() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.engine.setBrightness(0.5)
        rig.run(9)
        #expect(rig.display.auto)
        #expect(rig.engine.state.boost == 0)
        #expect(abs(rig.display.slider - 0.5) < 0.01, "macOS moved the slider and the engine did not put it back")
        #expect(rig.engine.state.preset == nil)
    }

    @Test func brightnessAtTheTopKeepsTheBoost() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.engine.setBrightness(1)
        #expect(rig.engine.state.boost == 1)
        #expect(!rig.display.auto)
    }

    @Test func plainBrightnessDoesNotTouchAutoBrightness() {
        let rig = Rig()
        rig.engine.setBrightness(0.7)
        #expect(rig.display.auto)
        #expect(abs(rig.display.slider - 0.7) < 1e-9)
        #expect(rig.engine.state.boost == 0)
    }

    // MARK: Visibility

    @Test func visibilityInstallsAndRemovesTheCurve() {
        let rig = Rig()
        rig.engine.setVisibility(0.4)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 0.4))
        #expect(rig.display.auto, "visibility is software only")
        #expect(abs(rig.display.nits - 315) < 1)
        rig.engine.setVisibility(0)
        #expect(rig.display.appliedCurve == nil)
    }

    // MARK: Presets

    @Test func enhancedIsSoftwareOnly() {
        let rig = Rig()
        rig.display.slider = 0.8
        rig.engine.refresh()
        rig.engine.apply(.enhanced)
        #expect(rig.engine.state.preset == .enhanced)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 0.35))
        #expect(rig.display.auto)
        #expect(abs(rig.display.slider - 0.8) < 1e-9)
        #expect(rig.display.trueToneOn == true)
    }

    @Test func outdoorIsFullBacklightAndMediumCurve() {
        let rig = Rig()
        rig.engine.apply(.outdoor)
        rig.run(9)
        #expect(rig.engine.state.preset == .outdoor)
        #expect(abs(rig.display.nits - 525) < 1)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 0.6))
        #expect(rig.display.trueToneOn == true)
    }

    @Test func maximumAlsoPausesTrueTone() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        rig.run(9)
        #expect(rig.engine.state.preset == .maximum)
        #expect(abs(rig.display.nits - 525) < 1)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 1))
        #expect(rig.display.trueToneOn == false)
        #expect(rig.display.nightShiftOn == false, "Night Shift was off and must stay off")
        #expect(rig.engine.state.nativeWhite)
    }

    @Test func maximumThenOutdoorResumesTrueTone() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        rig.run(9)
        rig.engine.apply(.outdoor)
        rig.run(2)
        #expect(rig.display.trueToneOn == true)
        #expect(abs(rig.display.nits - 525) < 1)
    }

    @Test func outdoorThenEnhancedGivesTheBacklightBack() {
        let rig = Rig()
        rig.display.slider = 0.75
        rig.engine.refresh()
        rig.engine.apply(.outdoor)
        rig.run(9)
        rig.engine.apply(.enhanced)
        rig.run(9)
        #expect(rig.display.auto)
        #expect(abs(rig.display.slider - 0.75) < 0.01)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 0.35))
    }

    @Test func maximumWithoutHeadroomStillUsesWhatExists() {
        let rig = Rig { $0.auto = false; $0.slider = 0.6; $0.advance(10) }
        rig.engine.apply(.maximum)
        rig.run(3)
        #expect(!rig.display.auto, "auto-brightness was off and stays off")
        #expect(abs(rig.display.nits - 525) < 1)
        #expect(rig.engine.state.boost == 0)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 1))
    }

    // MARK: Reset

    @Test func normalRestoresEverything() {
        let rig = Rig()
        rig.display.slider = 0.8
        rig.display.nightShiftOn = true
        rig.engine.refresh()
        rig.engine.apply(.maximum)
        rig.run(9)
        #expect(rig.display.nightShiftOn == false)

        rig.engine.apply(.normal)
        rig.run(9)
        #expect(rig.display.auto)
        #expect(abs(rig.display.slider - 0.8) < 0.01, "macOS moved the slider after auto-brightness came back")
        #expect(rig.display.appliedCurve == nil)
        #expect(rig.display.trueToneOn == true)
        #expect(rig.display.nightShiftOn == true)
        #expect(rig.store.saved == nil)
        #expect(!rig.engine.state.isModified)
        #expect(rig.engine.state.preset == .normal)
        #expect(rig.engine.state.visibility == 0)
    }

    @Test func resetWhenNothingChangedIsHarmless() {
        let rig = Rig()
        rig.display.slider = 0.42
        rig.engine.reset()
        #expect(abs(rig.display.slider - 0.42) < 1e-9)
        #expect(rig.display.auto)
    }

    @Test func shutdownRestoresBeforeTheAppExits() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        rig.run(9)
        rig.engine.shutdown()
        #expect(rig.display.auto)
        #expect(abs(rig.display.slider - 1) < 0.01)
        #expect(rig.display.appliedCurve == nil)
        #expect(rig.display.trueToneOn == true)
        #expect(rig.store.saved == nil)
    }

    // MARK: Crash recovery

    @Test func originalSettingsAreOnDiskWhileModified() {
        let rig = Rig()
        rig.display.slider = 0.9
        rig.engine.refresh()
        rig.engine.maximize()
        let saved = rig.store.saved
        #expect(saved?.brightness == 0.9)
        #expect(saved?.autoBrightness == true)
        #expect(saved?.trueTone == true)
        #expect(saved?.nightShift == false)
    }

    @Test func relaunchAfterACrashRestoresFirst() {
        let rig = Rig()
        rig.display.slider = 0.9
        rig.engine.refresh()
        rig.engine.apply(.maximum)
        rig.run(9)
        #expect(!rig.display.auto)

        rig.display.systemResetsGamma()  // macOS does this when the process dies
        rig.crashAndRelaunch()
        #expect(rig.engine.state.recoveredFromCrash)
        rig.run(9)
        #expect(rig.display.auto)
        #expect(abs(rig.display.slider - 0.9) < 0.01)
        #expect(rig.display.trueToneOn == true)
        #expect(rig.store.saved == nil)
        #expect(!rig.engine.state.isModified)

        rig.engine.acknowledgeRecovery()
        #expect(!rig.engine.state.recoveredFromCrash)
    }

    @Test func cleanRelaunchReportsNoRecovery() {
        let rig = Rig()
        rig.engine.apply(.outdoor)
        rig.run(9)
        rig.engine.shutdown()
        rig.crashAndRelaunch()
        #expect(!rig.engine.state.recoveredFromCrash)
    }

    @Test func recoveryFileSurvivesARoundTripOnDisk() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bb-test-\(UUID().uuidString)/original-state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = RecoveryStore(url: url)
        #expect(store.load() == nil)
        let state = OriginalState(brightness: 0.63, autoBrightness: true, trueTone: nil, nightShift: false,
                                  savedAt: Date(timeIntervalSince1970: 1_796_750_000))
        store.save(state)
        #expect(store.load() == state)
        store.clear()
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aCorruptRecoveryFileIsIgnored() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bb-test-\(UUID().uuidString)/original-state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(RecoveryStore(url: url).load() == nil)
    }

    // MARK: Sleep, wake and outside changes

    @Test func gammaResetByMacOSIsNoticedOnRefresh() {
        let rig = Rig()
        rig.engine.setVisibility(0.6)
        rig.display.systemResetsGamma()
        rig.engine.refresh()
        #expect(rig.display.appliedCurve == ToneCurve(strength: 0.6))
    }

    @Test func wakeReassertsCurveAndBoost() {
        let rig = Rig()
        rig.engine.apply(.outdoor)
        rig.run(9)
        // Wake: gamma gone, macOS switched auto-brightness back on and dimmed.
        rig.display.systemResetsGamma()
        rig.display.setAutoBrightness(true)
        rig.display.advance(10)
        #expect(rig.display.nits < 330)

        rig.engine.reassert()
        rig.run(9)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 0.6))
        #expect(!rig.display.auto)
        #expect(abs(rig.display.nits - 525) < 1)
        #expect(rig.engine.state.boost == 1)
    }

    // The bug found on the real display: macOS drops the backlight to 140 nits
    // on wake, and the engine read that as the user pressing the brightness keys.
    @Test func displaySleepAndWakeKeepTheBoostWithoutAnyNotification() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        rig.run(9)
        rig.display.sleep()
        rig.run(6)
        rig.display.wake()
        #expect(abs(rig.display.nits - 140) < 2, "the simulated wake must reproduce what macOS does")

        rig.run(12)
        #expect(rig.engine.state.boost == 1)
        #expect(rig.engine.state.preset == .maximum)
        #expect(!rig.display.auto)
        #expect(abs(rig.display.nits - 525) < 1)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 1))
    }

    @Test func wakeNotificationBringsAPartialBoostBack() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.engine.setBoost(0.5)
        rig.run(4)
        rig.engine.displayWillSleep()
        rig.display.sleep()
        rig.display.wake()
        rig.engine.reassert()
        rig.run(6)
        #expect(abs(rig.engine.state.boost - 0.5) < 0.001)
        #expect(abs(rig.display.nits - 420) < 4)
        #expect(!rig.display.auto)
    }

    @Test func nothingIsSentToASleepingDisplay() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.display.sleep()
        rig.display.slider = 0.2  // whatever macOS does while the panel is off
        rig.run(5)
        #expect(rig.display.slider == 0.2, "the engine must not write to a sleeping display")
        #expect(rig.engine.state.boost == 1, "and must not read it as a choice by the user")
    }

    @Test func aLateResetByMacOSAfterWakeIsPutBack() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.display.sleep()
        rig.display.wake()
        rig.engine.reassert()
        rig.run(4)
        #expect(abs(rig.display.nits - 525) < 1)
        rig.display.slider = 0.5  // macOS resets once more, a few seconds in
        rig.run(4)
        #expect(rig.engine.state.boost == 1)
        #expect(abs(rig.display.nits - 525) < 1)
    }

    @Test func aBacklightFadeIsNotMistakenForTheBrightnessKeys() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(20)
        rig.display.setLinearBrightness(300.0 / 525.0)
        rig.engine.refresh()  // one reading of a moving level
        rig.display.setLinearBrightness(1)
        rig.engine.refresh()
        rig.engine.refresh()
        #expect(rig.engine.state.boost == 1)
        #expect(!rig.display.auto)
    }

    @Test func autoBrightnessSwitchedOnElsewhereEndsTheBoostQuietly() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.display.setAutoBrightness(true)  // System Settings
        rig.display.advance(1)
        rig.engine.refresh()
        #expect(rig.engine.state.boost == 0)
        #expect(rig.display.auto, "the engine must not fight the user's choice")
        #expect(rig.engine.state.isModified, "Reset still has the original brightness to restore")
    }

    @Test func brightnessKeysInsideTheBoostRangeMoveTheBoostSlider() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.run(12)  // well past any wake
        rig.display.setLinearBrightness(420.0 / 525.0)  // key presses
        rig.engine.refresh()
        #expect(rig.engine.state.boost == 1, "one reading is not enough")
        rig.engine.refresh()
        #expect(abs(rig.engine.state.boost - 0.5) < 0.03)
        #expect(!rig.display.auto)
    }

    @Test func brightnessKeysBelowTheNormalMaximumEndTheBoost() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.display.setLinearBrightness(200.0 / 525.0)
        rig.engine.refresh()
        rig.engine.refresh()
        rig.run(9)
        #expect(rig.engine.state.boost == 0)
        #expect(rig.display.auto)
        // The slider position is kept. Above 50% the returning auto-brightness
        // cap takes a little off the nits at that position.
        #expect(rig.display.nits > 170 && rig.display.nits <= 201, "the level the user chose is kept")
    }

    @Test func afterTheKeysEndABoostAutoBrightnessIsLeftAlone() {
        let rig = Rig()
        rig.engine.maximize()
        rig.run(9)
        rig.display.setLinearBrightness(200.0 / 525.0)
        rig.engine.refresh()
        rig.engine.refresh()
        rig.run(4)
        #expect(!rig.engine.needsFastTicks, "the hold on the chosen level is short")
        rig.display.slider = 0.3  // auto-brightness reacting to the room
        rig.run(4)
        #expect(rig.display.slider == 0.3, "the engine must not fight auto-brightness")
        #expect(abs(rig.engine.state.brightness - 0.3) < 1e-9)
    }

    @Test func keyboardBrightnessIsMirroredWhenIdle() {
        let rig = Rig()
        rig.display.slider = 0.33
        rig.engine.refresh()
        #expect(abs(rig.engine.state.brightness - 0.33) < 1e-9)
        #expect(!rig.engine.state.isModified, "following the keys is not a change by the app")
    }

    // MARK: Thermal

    @Test func seriousThermalPressureDropsAndBlocksTheBoost() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        rig.run(9)
        rig.engine.setThermalPressure(serious: true)
        rig.run(9)
        #expect(rig.display.auto)
        #expect(rig.engine.state.boost == 0)
        #expect(rig.engine.state.thermallyLimited)
        #expect(!rig.engine.state.boostAvailable)
        #expect(abs(rig.display.nits - 315) < 1)

        rig.engine.setBoost(1)
        #expect(rig.engine.state.boost == 0, "boost is refused while hot")

        rig.engine.setThermalPressure(serious: false)
        #expect(rig.engine.state.boostAvailable)
    }

    // MARK: Degraded hardware access

    @Test func withoutBrightnessControlOnlyTheCurveWorks() {
        let rig = Rig { $0.canControlBrightness = false; $0.canControlAutoBrightness = false }
        rig.engine.maximize()
        rig.engine.setBrightness(0.2)
        rig.engine.setBoost(1)
        #expect(rig.display.slider == 1)
        #expect(rig.display.auto)
        #expect(!rig.engine.state.boostAvailable)
        rig.engine.setVisibility(0.5)
        #expect(rig.display.appliedCurve == ToneCurve(strength: 0.5))
    }

    // MARK: Change notifications

    @Test func observersHearAboutChangesOnce() {
        let rig = Rig()
        var calls = 0
        rig.engine.onChange = { _ in calls += 1 }
        rig.engine.setVisibility(0.3)
        #expect(calls == 1)
        rig.engine.refresh()
        #expect(calls == 1, "nothing changed, nothing announced")
    }
}
