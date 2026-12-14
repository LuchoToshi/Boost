import Foundation

/// Everything the engine needs from the machine. `SystemAudio` is the real Mac;
/// the tests use a simulated one.
public protocol AudioSystem: AnyObject {
    func defaultOutput() -> OutputDevice?
    /// 0…1, the same value as the macOS volume slider. Nil when the device has no volume control.
    func volume(of device: OutputDevice) -> Double?
    func volumeDecibels(of device: OutputDevice) -> Double?
    func isMuted(_ device: OutputDevice) -> Bool
    @discardableResult func setVolume(_ value: Double, on device: OutputDevice) -> Bool
    /// The device the uid named, if it is still connected.
    func device(withUID uid: String) -> OutputDevice?

    /// Asks macOS for "System Audio Recording" access. The first call shows a prompt;
    /// later calls answer at once. `done` runs on the main queue (synchronously in tests).
    func requestCaptureAccess(_ done: @escaping (Bool) -> Void)
    /// Starts or moves the boost to `device`. False when Core Audio refused.
    func startBoost(on device: OutputDevice, gainDB: Double) -> Bool
    func setBoostGain(_ gainDB: Double)
    func stopBoost()
    var boostedDevice: OutputDevice? { get }
    func takeMeters() -> LimiterMeters?
}
