import Foundation
import Testing
@testable import SoundBoostCore

@Suite("Sound engine")
struct SoundEngineTests {
    final class Rig {
        let audio: SimulatedAudio
        let store = MemoryStore()
        let engine: SoundEngine
        init(volume: Double = 0.44, accessAnswer: Bool = true) {
            audio = SimulatedAudio(volume: volume)
            audio.accessAnswer = accessAnswer
            engine = SoundEngine(audio: audio, store: store)
        }
    }

    @Test func startsUntouched() {
        let rig = Rig()
        #expect(rig.engine.state.preset == .normal)
        #expect(!rig.engine.state.isModified)
        #expect(rig.audio.boostedDevice == nil)
        #expect(rig.store.saved == nil)
    }

    @Test func boostAsksForAccessOnceAndRuns() {
        let rig = Rig()
        rig.engine.setBoost(6)
        #expect(rig.audio.accessRequests == 1)
        #expect(rig.engine.state.access == .granted)
        #expect(rig.engine.state.boostActive)
        #expect(rig.audio.gain == 6)
        rig.engine.setBoost(9)
        #expect(rig.audio.accessRequests == 1)
        #expect(rig.audio.gain == 9)
        #expect(rig.audio.starts == 1, "a gain change must not rebuild the tap")
    }

    @Test func deniedAccessStartsNothing() {
        let rig = Rig(accessAnswer: false)
        rig.engine.setBoost(6)
        #expect(rig.engine.state.access == .denied)
        #expect(!rig.engine.state.boostActive)
        #expect(rig.audio.boostedDevice == nil)
    }

    @Test func boostZeroStopsTheTap() {
        let rig = Rig()
        rig.engine.setBoost(6)
        rig.engine.setBoost(0)
        #expect(rig.audio.boostedDevice == nil)
        #expect(!rig.engine.state.isModified)
        #expect(rig.store.saved == nil)
    }

    @Test func maximumSetsFullVolumeAndTwelveDecibels() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        #expect(rig.audio.volumes[rig.audio.speakers.uid] == 1)
        #expect(rig.audio.gain == 12)
        #expect(rig.engine.state.preset == .maximum)
        #expect(rig.store.saved?.volumes[rig.audio.speakers.uid] == 0.44)
    }

    @Test func louderLeavesTheVolumeAlone() {
        let rig = Rig()
        rig.engine.apply(.louder)
        #expect(rig.audio.volumes[rig.audio.speakers.uid] == 0.44)
        #expect(rig.audio.gain == 6)
    }

    @Test func resetRestoresVolumeAndStopsBoost() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        rig.engine.restoreOriginal()
        #expect(rig.audio.volumes[rig.audio.speakers.uid] == 0.44)
        #expect(rig.audio.boostedDevice == nil)
        #expect(rig.engine.state.preset == .normal)
        #expect(!rig.engine.state.isModified)
        #expect(rig.store.saved == nil)
    }

    @Test func crashRecoveryRestoresTheVolumeAtLaunch() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        // The process dies: the tap goes with it, the volume stays at 100%.
        rig.audio.stopBoost()
        let relaunched = SoundEngine(audio: rig.audio, store: rig.store)
        #expect(rig.audio.volumes[rig.audio.speakers.uid] == 0.44)
        #expect(relaunched.state.recoveredFromCrash)
        #expect(rig.store.saved == nil)
    }

    @Test func boostFollowsANewOutputDevice() {
        let rig = Rig()
        rig.engine.setBoost(6)
        rig.audio.connectAirPods()
        rig.engine.refresh()
        #expect(rig.audio.boostedDevice == rig.audio.airPods)
        #expect(rig.engine.state.boostActive)
        #expect(rig.engine.state.device?.kind == .bluetooth)
        rig.audio.disconnectAirPods()
        rig.engine.refresh()
        #expect(rig.audio.boostedDevice == rig.audio.speakers)
    }

    @Test func volumesOfEveryTouchedDeviceComeBack() {
        let rig = Rig()
        rig.engine.apply(.maximum)
        rig.audio.connectAirPods()
        rig.engine.refresh()
        rig.engine.apply(.maximum)
        #expect(rig.audio.volumes[rig.audio.airPods.uid] == 1)
        rig.engine.restoreOriginal()
        #expect(rig.audio.volumes[rig.audio.speakers.uid] == 0.44)
        #expect(rig.audio.volumes[rig.audio.airPods.uid] == 0.36)
    }

    @Test func movingTheVolumeBackByHandClearsTheModifiedState() {
        let rig = Rig()
        rig.engine.setVolume(0.8)
        #expect(rig.engine.state.isModified)
        rig.engine.setVolume(0.44)
        #expect(!rig.engine.state.isModified)
        #expect(rig.store.saved == nil)
    }

    @Test func aRefusedTapIsReportedNotHidden() {
        let rig = Rig()
        rig.audio.boostRefused = true
        rig.engine.setBoost(6)
        #expect(!rig.engine.state.boostActive)
        #expect(rig.engine.state.boostFailed)
    }

    @Test func rebuildAfterWakeStartsTheTapAgain() {
        let rig = Rig()
        rig.engine.setBoost(6)
        rig.engine.rebuildBoost()
        #expect(rig.audio.starts == 2)
        #expect(rig.engine.state.boostActive)
        #expect(rig.audio.gain == 6)
    }

    @Test func boostIsClampedToTheMaximum() {
        let rig = Rig()
        rig.engine.setBoost(40)
        #expect(rig.audio.gain == SoundEngine.maxBoostDB)
    }

    @Test func volumeHasRoomBelowFullVolume() {
        let rig = Rig()
        #expect(rig.engine.state.volumeHasRoom)
        rig.engine.setVolume(1)
        #expect(!rig.engine.state.volumeHasRoom)
    }
}
