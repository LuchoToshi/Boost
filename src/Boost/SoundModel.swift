import AppKit
import os
import SoundBoostCore

/// Glue between the engine and the SwiftUI popover. Owns the one timer the app runs.
final class SoundModel: ObservableObject {
    @Published private(set) var state: SoundEngine.State
    /// Limiter reduction over the last few seconds, so a short peak stays visible.
    @Published private(set) var recentReduction: Double = 0

    private let engine: SoundEngine
    private let audio: SystemAudio
    private var timer: Timer?
    private var timerInterval: TimeInterval?
    private var popoverIsOpen = false
    private var reductionHistory: [Double] = []

    init(audio: SystemAudio = SystemAudio(), store: RecoveryStoring = RecoveryStore()) {
        self.audio = audio
        engine = SoundEngine(audio: audio, store: store)
        state = engine.state
        engine.onChange = { [weak self] in self?.stateChanged($0) }
        audio.observeChanges { [weak self] in
            self?.engine.refresh()
        }
        reschedule()
    }

    private func stateChanged(_ next: SoundEngine.State) {
        let old = state
        state = next
        if old.preset != next.preset || old.boostDB != next.boostDB || old.boostActive != next.boostActive
            || old.device?.uid != next.device?.uid || old.access != next.access || old.boostFailed != next.boostFailed {
            appLog.notice("""
                state: preset \(next.preset?.rawValue ?? "custom", privacy: .public) \
                boost \(next.boostDB, format: .fixed(precision: 1)) dB active \(next.boostActive) \
                failed \(next.boostFailed) access \(String(describing: next.access), privacy: .public) \
                device \(next.device?.name ?? "none", privacy: .public) \
                volume \(next.volume ?? -1, format: .fixed(precision: 3))
                """)
        }
        if let meters = next.meters, !meters.isSilent {
            reductionHistory.append(meters.gainReduction)
            if reductionHistory.count > 3 { reductionHistory.removeFirst() }
        } else if !next.boostActive {
            reductionHistory.removeAll()
        }
        recentReduction = reductionHistory.max() ?? 0
        reschedule()
    }

    // MARK: Controls

    func setVolume(_ value: Double) { engine.setVolume(value) }
    func setBoost(_ value: Double) { engine.setBoost(value) }
    func maximize() { engine.maximize() }
    func apply(_ preset: Preset) { engine.apply(preset) }
    func reset() { engine.restoreOriginal() }
    func dismissRecoveryNote() { engine.dismissRecoveryNote() }

    func openPrivacySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!
        NSWorkspace.shared.open(url)
    }

    // MARK: System events

    func popoverDidOpen() {
        popoverIsOpen = true
        engine.refresh()
        reschedule()
    }

    func popoverDidClose() {
        popoverIsOpen = false
        reschedule()
    }

    /// After wake the audio hardware restarts underneath the tap.
    func didWake() {
        appLog.notice("wake: rebuilding the boost")
        engine.rebuildBoost()
    }

    func shutdown() {
        appLog.notice("shutdown: stopping the boost, restoring volumes")
        timer?.invalidate()
        timer = nil
        engine.shutdown()
    }

    // MARK: Timer

    /// Device and volume changes arrive as Core Audio notifications, so the timer
    /// only drives the meters: 2 Hz while the popover is open, otherwise none.
    private func reschedule() {
        let interval: TimeInterval? = popoverIsOpen ? 0.5 : nil
        guard interval != timerInterval else { return }
        timer?.invalidate()
        timer = nil
        timerInterval = interval
        guard let interval else { return }
        let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.engine.refresh()
        }
        next.tolerance = interval * 0.2
        // .common keeps it firing while a slider is being dragged.
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }
}
