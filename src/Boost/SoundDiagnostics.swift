import AppKit
import AVFoundation
import SoundBoostCore
import SwiftUI

/// Command-line modes of the app binary, for testing on the real Mac:
///
///     "Sound Boost.app/Contents/MacOS/SoundBoost" --status
///     "Sound Boost.app/Contents/MacOS/SoundBoost" --selftest
enum SoundDiagnostics {
    static let bundleIdentifier = "local.boost"

    static let usage = """
        --status     Print the output device, volume and boost support. Changes nothing.
        --selftest   Play a quiet test tone through the real boost and check the levels.
                     Sets the volume to 15% for 15 seconds and restores it after.
        """

    static func run(command: String, arguments: [String]) -> Int32 {
        switch command {
        case "--status": return status()
        case "--selftest": return guarded(selfTest)
        default:
            print(usage)
            return command == "--help" ? 0 : 2
        }
    }

    static func otherInstanceIsRunning() -> Bool {
        let own = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .contains { $0.processIdentifier != own }
    }

    /// The self-test changes the volume and runs a tap. Not next to the app,
    /// and not on top of a volume a crashed run has not restored yet.
    private static func guarded(_ body: () -> Int32) -> Int32 {
        if otherInstanceIsRunning() {
            return fail("Sound Boost is running. Quit it first.")
        }
        if FileManager.default.fileExists(atPath: RecoveryStore.defaultURL.path) {
            return fail("A previous run left a volume to restore. Launch the app once, then try again.")
        }
        return body()
    }

    // MARK: Status

    private static func status() -> Int32 {
        let audio = SystemAudio()
        guard let device = audio.defaultOutput() else { return fail("No default output device.") }
        print("output      \(device.name) (\(device.kindDescription), uid \(device.uid))")
        print("sample rate \(device.sampleRate.map { String(format: "%.0f Hz", $0) } ?? "unknown")")
        print("volume      \(audio.volume(of: device).map { String(format: "%.3f", $0) } ?? "no control")"
              + "  \(audio.volumeDecibels(of: device).map { String(format: "%.1f dB", $0) } ?? "")")
        print("muted       \(audio.isMuted(device))")
        if #available(macOS 14.2, *) { print("process tap available (macOS 14.2+)") }
        return 0
    }

    // MARK: Self-test

    private static var failures = 0

    private static func check(_ ok: Bool, _ message: String) {
        print("\(ok ? "PASS" : "FAIL")  \(message)")
        if !ok { failures += 1 }
    }

    private static func selfTest() -> Int32 {
        let audio = SystemAudio()
        let store = RecoveryStore(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("soundboost-selftest-\(getpid()).json"))
        let engine = SoundEngine(audio: audio, store: store)
        guard let device = engine.state.device else { return fail("No output device.") }
        let originalVolume = audio.volume(of: device)
        let before = audio.ownAudioObjects()
        print("output: \(device.name), volume \(originalVolume.map { String(format: "%.3f", $0) } ?? "none")")

        let tone = FileManager.default.temporaryDirectory.appendingPathComponent("soundboost-selftest.wav")
        guard writeTone(tone, peak: 0.0316 /* -30 dBFS */, seconds: 14) else { return fail("Could not write the test tone.") }
        defer { try? FileManager.default.removeItem(at: tone) }

        engine.setVolume(0.15)
        engine.setBoost(6)
        wait(until: { engine.state.access != .asking }, timeout: 120)
        check(engine.state.access == .granted, "System Audio Recording access granted")
        guard engine.state.access == .granted else {
            engine.restoreOriginal()
            return fail("Allow Sound Boost in System Settings, Privacy & Security, Screen & System Audio Recording.")
        }
        check(engine.state.boostActive, "boost started on \(device.name)")
        check(audio.ownAudioObjects().taps == before.taps + 1, "one tap exists while boosting")

        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [tone.path]
        try? player.run()

        func measure(_ label: String) -> LimiterMeters? {
            spin(0.4)
            _ = audio.takeMeters()
            spin(1.5)
            let meters = audio.takeMeters()
            if let m = meters {
                print(String(format: "      %@: in %.1f dB rms, out %.1f dB rms, peak out %.1f dBFS, limiter -%.1f dB",
                             label, m.rmsIn, m.rmsOut, m.peakOut, m.gainReduction))
            }
            return meters
        }

        spin(0.5)
        if let m = measure("+6 dB") {
            check(!m.isSilent, "the tap receives the test tone")
            check(abs(m.rmsOut - m.rmsIn - 6) < 0.5, "+6 dB boost adds 6 dB (got \(String(format: "%.2f", m.rmsOut - m.rmsIn)))")
            check(m.gainReduction < 0.1, "limiter idle on a quiet signal")
        } else {
            check(false, "the tap receives audio")
        }

        engine.setBoost(18)
        if let m = measure("+18 dB") {
            check(abs(m.rmsOut - m.rmsIn - 18) < 0.5, "+18 dB boost adds 18 dB below the ceiling")
            check(m.peakOut <= -0.95, "peaks stay at or under -1 dBFS (got \(String(format: "%.2f", m.peakOut)))")
        }

        // Loud content: the same tone pushed past the ceiling by the boost.
        engine.setBoost(18)
        player.terminate()
        let loud = FileManager.default.temporaryDirectory.appendingPathComponent("soundboost-selftest-loud.wav")
        defer { try? FileManager.default.removeItem(at: loud) }
        if writeTone(loud, peak: 0.25 /* -12 dBFS */, seconds: 4) {
            let loudPlayer = Process()
            loudPlayer.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            loudPlayer.arguments = [loud.path]
            try? loudPlayer.run()
            if let m = measure("loud +18 dB") {
                check(m.peakOut <= -0.95, "limiter holds a -12 dBFS tone +18 dB at -1 dBFS (peak \(String(format: "%.2f", m.peakOut)))")
                check(m.gainReduction > 4, "limiter turns it down (by \(String(format: "%.1f", m.gainReduction)) dB)")
            }
            loudPlayer.terminate()
        }

        engine.restoreOriginal()
        spin(0.3)
        let after = audio.ownAudioObjects()
        check(after.taps == before.taps, "tap removed after reset")
        check(after.devices == before.devices, "aggregate device removed after reset")
        if let originalVolume, let now = audio.volume(of: device) {
            check(abs(now - originalVolume) < 0.005, "volume restored to \(String(format: "%.3f", originalVolume))")
        }
        check(!FileManager.default.fileExists(atPath: store.url.path), "recovery file cleared")

        print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
        return failures == 0 ? 0 : 1
    }

    private static func writeTone(_ url: URL, peak: Float, seconds: Double) -> Bool {
        let rate = 48_000.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * seconds)),
              let file = try? AVAudioFile(forWriting: url, settings: format.settings) else { return false }
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<2 {
            let data = buffer.floatChannelData![channel]
            for i in 0..<Int(buffer.frameLength) {
                data[i] = peak * Float(sin(2 * Double.pi * 1000 * Double(i) / rate))
            }
        }
        return (try? file.write(from: buffer)) != nil
    }

    /// Runs the main run loop, so Core Audio and TCC callbacks get through.
    private static func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func wait(until done: () -> Bool, timeout: TimeInterval) {
        let end = Date().addingTimeInterval(timeout)
        while !done(), Date() < end { spin(0.1) }
    }

    private static func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        return 1
    }
}
