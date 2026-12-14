import CoreGraphics
import Foundation

/// Bindings to the private DisplayServices.framework.
///
/// Why private: macOS has no public API to read or set the built-in display's
/// backlight, or to toggle "Automatically adjust brightness". This is the same
/// framework System Settings and the brightness keys use.
///
/// Every symbol is resolved with `dlsym` at first use. If Apple removes or
/// renames one, the call returns `nil`/`false` and the app degrades instead of
/// crashing. Signatures were verified on macOS 27.2 (see docs/measurements.md).
public enum DisplayServices {
    private typealias GetFloat = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFloat = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias GetBool = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32
    private typealias SetBool = @convention(c) (CGDirectDisplayID, Bool) -> Int32

    private static let handle = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    private static let getBrightness = symbol("DisplayServicesGetBrightness", as: GetFloat.self)
    private static let setBrightnessFn = symbol("DisplayServicesSetBrightness", as: SetFloat.self)
    private static let getLinear = symbol("DisplayServicesGetLinearBrightness", as: GetFloat.self)
    private static let setLinearFn = symbol("DisplayServicesSetLinearBrightness", as: SetFloat.self)
    private static let getAuto = symbol("DisplayServicesAmbientLightCompensationEnabled", as: GetBool.self)
    private static let setAutoFn = symbol("DisplayServicesEnableAmbientLightCompensation", as: SetBool.self)

    /// True when the calls needed for brightness control exist on this macOS.
    public static var isAvailable: Bool {
        getBrightness != nil && setBrightnessFn != nil && getLinear != nil && setLinearFn != nil
    }

    /// True when auto-brightness can be read and switched.
    public static var canControlAutoBrightness: Bool { getAuto != nil && setAutoFn != nil }

    /// The macOS brightness slider, 0…1. Same value Control Center shows.
    public static func brightness(_ display: CGDirectDisplayID) -> Double? {
        guard let getBrightness else { return nil }
        var value: Float = 0
        return getBrightness(display, &value) == 0 ? Double(value) : nil
    }

    @discardableResult
    public static func setBrightness(_ display: CGDirectDisplayID, _ value: Double) -> Bool {
        guard let setBrightnessFn else { return false }
        return setBrightnessFn(display, Float(min(max(value, 0), 1))) == 0
    }

    /// Backlight as a fraction of the panel maximum (measured: nits / 525 on this panel).
    public static func linearBrightness(_ display: CGDirectDisplayID) -> Double? {
        guard let getLinear else { return nil }
        var value: Float = 0
        return getLinear(display, &value) == 0 ? Double(value) : nil
    }

    /// macOS clamps this to what the brightness slider can reach right now, so it
    /// cannot exceed the Dynamic Slider cap while auto-brightness is on.
    @discardableResult
    public static func setLinearBrightness(_ display: CGDirectDisplayID, _ value: Double) -> Bool {
        guard let setLinearFn else { return false }
        return setLinearFn(display, Float(min(max(value, 0), 1))) == 0
    }

    public static func autoBrightnessEnabled(_ display: CGDirectDisplayID) -> Bool? {
        guard let getAuto else { return nil }
        var value = false
        return getAuto(display, &value) == 0 ? value : nil
    }

    @discardableResult
    public static func setAutoBrightnessEnabled(_ display: CGDirectDisplayID, _ enabled: Bool) -> Bool {
        guard let setAutoFn else { return false }
        return setAutoFn(display, enabled) == 0
    }
}
