import Foundation
@testable import SoundBoostCore

/// A Mac with speakers and, optionally, AirPods. Volumes in 0…1, boost tracked by device.
final class SimulatedAudio: AudioSystem {
    let speakers = OutputDevice(id: 70, uid: "BuiltInSpeakerDevice", name: "MacBook Air Speakers", kind: .builtInSpeakers, sampleRate: 48_000)
    let airPods = OutputDevice(id: 84, uid: "AirPods-UID", name: "AirPods Pro", kind: .bluetooth, sampleRate: 48_000)
    var connected: [OutputDevice]
    var current: OutputDevice?
    var volumes: [String: Double] = [:]
    var accessAnswer = true
    var accessRequests = 0
    var boostRefused = false
    private(set) var boosted: OutputDevice?
    private(set) var gain: Double = 0
    private(set) var starts = 0

    init(volume: Double = 0.44) {
        connected = [speakers]
        current = speakers
        volumes[speakers.uid] = volume
        volumes[airPods.uid] = 0.36
    }

    func connectAirPods() { connected.append(airPods); current = airPods }
    func disconnectAirPods() {
        connected.removeAll { $0 == airPods }
        current = speakers
        if boosted == airPods { boosted = nil }
    }

    func defaultOutput() -> OutputDevice? { current }
    func device(withUID uid: String) -> OutputDevice? { connected.first { $0.uid == uid } }
    func volume(of device: OutputDevice) -> Double? { volumes[device.uid] }
    func volumeDecibels(of device: OutputDevice) -> Double? {
        volumes[device.uid].map { $0 <= 0 ? -63.5 : 20 * log10($0) }
    }
    func isMuted(_ device: OutputDevice) -> Bool { false }
    func setVolume(_ value: Double, on device: OutputDevice) -> Bool {
        guard connected.contains(device) else { return false }
        volumes[device.uid] = value
        return true
    }
    func requestCaptureAccess(_ done: @escaping (Bool) -> Void) {
        accessRequests += 1
        done(accessAnswer)
    }
    func startBoost(on device: OutputDevice, gainDB: Double) -> Bool {
        guard !boostRefused, connected.contains(device) else { return false }
        if boosted != device { starts += 1 }
        boosted = device
        gain = gainDB
        return true
    }
    func setBoostGain(_ gainDB: Double) { gain = gainDB }
    func stopBoost() { boosted = nil; gain = 0 }
    var boostedDevice: OutputDevice? { boosted }
    func takeMeters() -> LimiterMeters? { nil }
}

final class MemoryStore: RecoveryStoring {
    var saved: OriginalState?
    func load() -> OriginalState? { saved }
    func save(_ state: OriginalState) { saved = state }
    func clear() { saved = nil }
}
