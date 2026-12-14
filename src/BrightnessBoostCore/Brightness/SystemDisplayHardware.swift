import CoreGraphics
import Foundation

/// The real built-in display: DisplayServices for the backlight, CoreBrightness
/// for reported values and True Tone / Night Shift, CoreGraphics for gamma.
public final class SystemDisplayHardware: DisplayHardware {
    private let coreBrightness = CoreBrightnessClient()
    private let gamma = GammaController()

    public init() {}

    /// The built-in panel, or nil with the lid closed / on a Mac without one.
    public static func builtInDisplay() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    private var display: CGDirectDisplayID? { Self.builtInDisplay() }

    public var canControlBrightness: Bool {
        guard let display else { return false }
        return DisplayServices.isAvailable && DisplayServices.brightness(display) != nil
    }

    public var canControlAutoBrightness: Bool {
        guard let display else { return false }
        return DisplayServices.canControlAutoBrightness && DisplayServices.autoBrightnessEnabled(display) != nil
    }

    public var isAsleep: Bool {
        guard let display else { return false }
        return CGDisplayIsAsleep(display) != 0
    }

    public func brightness() -> Double? { display.flatMap(DisplayServices.brightness) }

    public func setBrightness(_ value: Double) {
        guard let display else { return }
        DisplayServices.setBrightness(display, value)
    }

    public func linearBrightness() -> Double? { display.flatMap(DisplayServices.linearBrightness) }

    public func setLinearBrightness(_ value: Double) {
        guard let display else { return }
        DisplayServices.setLinearBrightness(display, value)
    }

    public func autoBrightness() -> Bool? { display.flatMap(DisplayServices.autoBrightnessEnabled) }

    public func setAutoBrightness(_ enabled: Bool) {
        guard let display else { return }
        DisplayServices.setAutoBrightnessEnabled(display, enabled)
    }

    public func trueTone() -> Bool? { coreBrightness.trueToneEnabled() }
    public func setTrueTone(_ enabled: Bool) { coreBrightness.setTrueToneEnabled(enabled) }
    public func nightShift() -> Bool? { coreBrightness.nightShiftEnabled() }
    public func setNightShift(_ enabled: Bool) { coreBrightness.setNightShiftEnabled(enabled) }

    public func status() -> DisplayStatus { coreBrightness.displayStatus() }

    @discardableResult
    public func applyToneCurve(_ curve: ToneCurve) -> Bool {
        guard let display else { return false }
        return gamma.apply(curve, to: display)
    }

    public func restoreGamma() { gamma.restore() }

    public func toneCurveIsApplied(_ curve: ToneCurve) -> Bool {
        guard let display else { return false }
        return gamma.isApplied(curve, to: display)
    }
}
