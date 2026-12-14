import Foundation

/// Everything the engine needs from the built-in display.
///
/// The engine only talks to this protocol, so its state machine (presets,
/// reset, crash recovery, wake handling) is tested against a simulated display
/// in `tests/`, and against the real one through the app's `--selftest`.
public protocol DisplayHardware: AnyObject {
    /// False when there is no built-in display or the brightness calls are missing.
    var canControlBrightness: Bool { get }
    var canControlAutoBrightness: Bool { get }
    /// The panel is switched off (display sleep). macOS moves the backlight on
    /// its own around sleep and wake.
    var isAsleep: Bool { get }

    /// macOS brightness slider, 0…1.
    func brightness() -> Double?
    func setBrightness(_ value: Double)

    /// Backlight as a fraction of the panel maximum.
    func linearBrightness() -> Double?
    func setLinearBrightness(_ value: Double)

    func autoBrightness() -> Bool?
    func setAutoBrightness(_ enabled: Bool)

    func trueTone() -> Bool?
    func setTrueTone(_ enabled: Bool)
    func nightShift() -> Bool?
    func setNightShift(_ enabled: Bool)

    /// Values reported by macOS. Fields are nil when not reported.
    func status() -> DisplayStatus

    /// Installs the tone curve in the display gamma table. Returns false on failure.
    @discardableResult func applyToneCurve(_ curve: ToneCurve) -> Bool
    /// Puts the gamma table back to what the colour profile defines.
    func restoreGamma()
    /// True when the gamma table on the display still holds `curve`.
    func toneCurveIsApplied(_ curve: ToneCurve) -> Bool
}
