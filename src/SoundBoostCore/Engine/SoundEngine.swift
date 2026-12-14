import Foundation

/// All behaviour of the app, independent of the UI. Main thread only.
///
/// Two separate gains, never mixed up:
/// - **Volume**: the macOS volume of the output device. The amplifier itself.
/// - **Boost**: a signal gain before the device, with a limiter that holds peaks
///   at -1 dBFS. Quiet and average audio gets louder; peaks cannot, because 100%
///   volume with a full-scale peak is already the most the hardware gives.
public final class SoundEngine {
    public enum Access: Equatable, Sendable { case unknown, asking, granted, denied }

    public struct State: Equatable, Sendable {
        public var preset: Preset? = .normal
        public var device: OutputDevice?
        public var volume: Double?
        public var volumeDB: Double?
        public var muted = false
        /// The boost the user asked for, in dB.
        public var boostDB: Double = 0
        /// The boost is actually running on `device`.
        public var boostActive = false
        public var access: Access = .unknown
        /// Core Audio refused to start the boost on this device.
        public var boostFailed = false
        public var isModified = false
        public var recoveredFromCrash = false
        public var meters: LimiterMeters?

        /// The boost adds nothing the volume slider could not give without limiting.
        public var volumeHasRoom: Bool { (volume ?? 1) < 0.995 }
    }

    public static let maxBoostDB: Double = 18

    public private(set) var state = State()
    public var onChange: ((State) -> Void)?

    private let audio: AudioSystem
    private let store: RecoveryStoring
    private var original: OriginalState?
    private var accessRequestPending = false

    public init(audio: AudioSystem, store: RecoveryStoring) {
        self.audio = audio
        self.store = store
        if let leftover = store.load() {
            for (uid, volume) in leftover.volumes {
                if let device = audio.device(withUID: uid) { audio.setVolume(volume, on: device) }
            }
            store.clear()
            state.recoveredFromCrash = true
        }
        refresh()
    }

    // MARK: Reading

    /// Re-reads device, volume and meters. Moves the boost when the output changed.
    public func refresh() {
        var next = state
        let device = audio.defaultOutput()
        let deviceChanged = device?.uid != state.device?.uid
        next.device = device
        next.volume = device.flatMap { audio.volume(of: $0) }
        next.volumeDB = device.flatMap { audio.volumeDecibels(of: $0) }
        next.muted = device.map { audio.isMuted($0) } ?? false
        if deviceChanged { next.boostFailed = false }
        if next.boostDB > 0, next.access == .granted, audio.boostedDevice?.uid != device?.uid {
            runBoost(&next)
        }
        next.boostActive = audio.boostedDevice != nil && audio.boostedDevice?.uid == device?.uid
        next.meters = next.boostActive ? audio.takeMeters() : nil
        commit(next)
    }

    // MARK: Controls

    public func setVolume(_ value: Double) {
        guard let device = state.device else { return }
        rememberOriginal(of: device)
        audio.setVolume(min(max(value, 0), 1), on: device)
        var next = state
        next.preset = nil
        next.volume = audio.volume(of: device)
        next.volumeDB = audio.volumeDecibels(of: device)
        commit(next)
    }

    public func setBoost(_ decibels: Double) {
        var next = state
        next.preset = nil
        applyBoost(min(max(decibels, 0), Self.maxBoostDB), to: &next)
        commit(next)
    }

    /// The Max button: volume to 100% and the strongest clean boost.
    public func maximize() { apply(.maximum) }

    public func apply(_ preset: Preset) {
        guard let recipe = preset.recipe else {
            restoreOriginal()
            return
        }
        var next = state
        if let volume = recipe.volume, let device = next.device {
            rememberOriginal(of: device)
            audio.setVolume(volume, on: device)
            next.volume = audio.volume(of: device)
            next.volumeDB = audio.volumeDecibels(of: device)
        }
        applyBoost(recipe.boostDB, to: &next)
        next.preset = preset
        commit(next)
    }

    /// Stops the boost and puts every volume this app touched back.
    public func restoreOriginal() {
        audio.stopBoost()
        for (uid, volume) in original?.volumes ?? [:] {
            if let device = audio.device(withUID: uid) { audio.setVolume(volume, on: device) }
        }
        original = nil
        store.clear()
        var next = state
        next.boostDB = 0
        next.boostActive = false
        next.boostFailed = false
        next.meters = nil
        next.preset = .normal
        if let device = next.device {
            next.volume = audio.volume(of: device)
            next.volumeDB = audio.volumeDecibels(of: device)
        }
        commit(next)
    }

    public func dismissRecoveryNote() {
        var next = state
        next.recoveredFromCrash = false
        commit(next)
    }

    // MARK: System events

    /// After sleep the audio hardware restarts; build the boost again from scratch.
    public func rebuildBoost() {
        guard state.boostDB > 0, state.access == .granted else {
            refresh()
            return
        }
        audio.stopBoost()
        var next = state
        runBoost(&next)
        commit(next)
        refresh()
    }

    public func shutdown() { restoreOriginal() }

    // MARK: Internals

    private func applyBoost(_ decibels: Double, to next: inout State) {
        next.boostDB = decibels
        guard decibels > 0 else {
            audio.stopBoost()
            next.boostActive = false
            next.meters = nil
            return
        }
        captureOriginalIfNeeded()
        switch next.access {
        case .granted:
            runBoost(&next)
        case .asking:
            break
        case .unknown, .denied:
            // Asked again after a "Don't Allow": macOS answers at once without a
            // prompt, and the popover points to System Settings.
            // The request goes out after this state is committed: the answer
            // may come back at once and must land on top of it.
            next.access = .asking
            accessRequestPending = true
        }
    }

    private func accessAnswered(_ granted: Bool) {
        var next = state
        next.access = granted ? .granted : .denied
        if granted, next.boostDB > 0 { runBoost(&next) }
        commit(next)
    }

    private func runBoost(_ next: inout State) {
        guard let device = next.device ?? audio.defaultOutput() else {
            audio.stopBoost()
            next.boostActive = false
            return
        }
        next.boostActive = audio.startBoost(on: device, gainDB: next.boostDB)
        next.boostFailed = !next.boostActive
    }

    private func captureOriginalIfNeeded() {
        if original == nil {
            original = OriginalState()
            store.save(original!)
        }
    }

    private func rememberOriginal(of device: OutputDevice) {
        captureOriginalIfNeeded()
        guard original?.volumes[device.uid] == nil, let volume = audio.volume(of: device) else { return }
        original?.volumes[device.uid] = volume
        store.save(original!)
    }

    private func commit(_ next: State) {
        var next = next
        let volumeChanged = original?.volumes.contains { uid, volume in
            guard let device = audio.device(withUID: uid), let now = audio.volume(of: device) else { return false }
            return abs(now - volume) > 0.005
        } ?? false
        next.isModified = next.boostDB > 0 || volumeChanged
        if !next.isModified, original != nil, next.access != .asking {
            // Back where we started by hand: nothing left to recover.
            original = nil
            store.clear()
            if next.preset == nil { next.preset = .normal }
        }
        if next != state {
            state = next
            onChange?(next)
        }
        if accessRequestPending {
            accessRequestPending = false
            audio.requestCaptureAccess { [weak self] granted in
                self?.accessAnswered(granted)
            }
        }
    }
}
