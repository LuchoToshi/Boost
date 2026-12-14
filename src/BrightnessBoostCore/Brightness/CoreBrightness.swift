import Foundation

/// Bindings to the private CoreBrightness.framework.
///
/// Why private: it is the only source for the backlight in nits, the panel
/// maximum, the Dynamic Slider cap and the EDR state, and the only way to
/// pause True Tone and Night Shift. Classes and selectors are looked up at
/// runtime; if one is missing the matching feature reports "not available".
/// Verified on macOS 27.2 (docs/measurements.md).
public final class CoreBrightnessClient {
    private typealias BoolGetter = @convention(c) (AnyObject, Selector) -> Bool
    private typealias BoolSetter = @convention(c) (AnyObject, Selector, Bool) -> Bool

    private static let loaded: Bool = dlopen(
        "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil

    private let system: NSObject?
    private let trueToneClient: NSObject?
    private let blueLightClient: NSObject?

    private static let copyProperty = NSSelectorFromString("copyPropertyForKey:")
    private static let enabled = NSSelectorFromString("enabled")
    private static let setEnabled = NSSelectorFromString("setEnabled:")

    public init() {
        func make(_ className: String, requiring selector: Selector) -> NSObject? {
            guard Self.loaded, let type = NSClassFromString(className) as? NSObject.Type else { return nil }
            let object = type.init()
            return object.responds(to: selector) ? object : nil
        }
        system = make("BrightnessSystemClient", requiring: Self.copyProperty)
        trueToneClient = make("CBTrueToneClient", requiring: Self.setEnabled)
        blueLightClient = make("CBBlueLightClient", requiring: Self.setEnabled)
    }

    public var canReadStatus: Bool { system != nil }

    func property(_ key: String) -> Any? {
        // copyPropertyForKey: follows the copy rule and returns a +1 object.
        system?.perform(Self.copyProperty, with: key as NSString)?.takeRetainedValue()
    }

    /// Reported display state. Empty (all fields nil) when macOS reports nothing.
    public func displayStatus() -> DisplayStatus {
        guard let info = property("StatusInfo") as? [String: Any],
              let status = DisplayStatus(statusInfo: info) else { return DisplayStatus() }
        return status
    }

    // MARK: True Tone

    public func trueToneEnabled() -> Bool? {
        guard let client = trueToneClient, client.responds(to: Self.enabled) else { return nil }
        return unsafeBitCast(client.method(for: Self.enabled), to: BoolGetter.self)(client, Self.enabled)
    }

    @discardableResult
    public func setTrueToneEnabled(_ enabled: Bool) -> Bool {
        guard let client = trueToneClient else { return false }
        return unsafeBitCast(client.method(for: Self.setEnabled), to: BoolSetter.self)(client, Self.setEnabled, enabled)
    }

    // MARK: Night Shift

    /// Whether Night Shift is tinting the display right now.
    public func nightShiftEnabled() -> Bool? {
        guard let status = property("CBBlueReductionStatus") as? [String: Any] else { return nil }
        return DisplayStatus.bool(status["BlueReductionEnabled"])
    }

    @discardableResult
    public func setNightShiftEnabled(_ enabled: Bool) -> Bool {
        guard let client = blueLightClient else { return false }
        return unsafeBitCast(client.method(for: Self.setEnabled), to: BoolSetter.self)(client, Self.setEnabled, enabled)
    }
}
