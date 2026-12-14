import Foundation

/// What macOS reports about the built-in display right now.
///
/// Every value is *reported* by CoreBrightness / the display driver. Nothing in
/// here is measured with a light meter. A field is `nil` when macOS did not
/// report it, so the UI can say "not reported" instead of inventing a number.
public struct DisplayStatus: Equatable, Sendable {
    /// Backlight target in nits.
    public var nits: Double?
    /// The panel's calibrated maximum in nits (525 on the MacBook Air M5).
    public var panelMaxNits: Double?
    /// The cap macOS applies right now. Normally equal to the panel maximum.
    public var capNits: Double?

    /// macOS "Dynamic Slider": with auto-brightness on, the top of the brightness
    /// slider is scaled down in low ambient light and on battery.
    public var dynamicSliderEnabled: Bool?
    public var dynamicSliderScaler: Double?
    public var illuminanceLux: Double?
    public var onBattery: Bool?
    /// Low Power Mode's display part.
    public var ecoMode: Bool?

    public var edrHeadroom: Double?
    public var edrAvailableHeadroom: Double?
    public var edrMaxHeadroom: Double?
    /// The brightest EDR/HDR white macOS will drive, in nits.
    public var edrPeakNits: Double?

    public var trueToneActive: Bool?
    /// How much of each colour channel white gets, as (red, green, blue) in 0…1.
    /// True Tone and Night Shift hold channels back; (1, 1, 1) is the native white.
    public var whiteGains: [Double]?

    public init() {}

    /// A colour feature is holding back part of the light at white.
    public var whiteIsAttenuated: Bool {
        guard let gains = whiteGains, let lowest = gains.min() else { return false }
        return lowest < 0.98
    }

    /// The highest backlight any technique can reach now: the panel maximum,
    /// lowered by the system cap when macOS applies one (for example when hot).
    public var ceilingNits: Double? {
        switch (panelMaxNits, capNits) {
        case let (panel?, cap?): return min(panel, cap)
        case let (panel?, nil): return panel
        case let (nil, cap?): return cap
        default: return nil
        }
    }

    /// What the macOS brightness slider reaches at 100% right now.
    public var normalMaxNits: Double? {
        guard let ceiling = ceilingNits else { return nil }
        guard dynamicSliderEnabled == true, let scaler = dynamicSliderScaler else { return ceiling }
        return min(ceiling, (panelMaxNits ?? ceiling) * scaler)
    }

    /// Real extra backlight available above the macOS slider maximum, in nits.
    /// Below 1% of the panel maximum counts as none.
    public var boostHeadroomNits: Double {
        guard let ceiling = ceilingNits, let normal = normalMaxNits else { return 0 }
        let headroom = ceiling - normal
        return headroom >= ceiling * 0.01 ? headroom : 0
    }
}

extension DisplayStatus {
    /// Parses the `StatusInfo` dictionary of CoreBrightness' `BrightnessSystemClient`.
    /// Returns `nil` when the dictionary has no built-in display entry.
    public init?(statusInfo: [String: Any]) {
        guard let displays = statusInfo["CBDisplays"] as? [String: Any] else { return nil }
        let entries = displays.values.compactMap { $0 as? [String: Any] }
        let builtIn = entries.first { entry in
            let info = (entry["Display"] as? [String: Any])?["CBDisplayInfo"] as? [String: Any]
            return Self.bool(info?["builtIn"]) == true
        }
        guard let entry = builtIn ?? entries.first,
              let display = entry["Display"] as? [String: Any] else { return nil }

        self.init()
        let edr = display["EDRState"] as? [String: Any] ?? [:]
        let slider = display["DynamicSlider"] as? [String: Any] ?? [:]
        let capabilities = entry["BrightnessControlCapabilities"] as? [String: Any] ?? [:]
        let color = (entry["ColorModule"] as? [String: Any])?["ColorModule"] as? [String: Any] ?? [:]

        nits = Self.number(display["NitsPhysical"])
        panelMaxNits = Self.number(edr["PanelMax"]) ?? Self.number(capabilities["MaxNits"])
        capNits = Self.number(display["DisplayBrightnessCap"])
        dynamicSliderEnabled = Self.bool(slider["Enabled"])
        dynamicSliderScaler = Self.number(slider["Scaler"])
        illuminanceLux = Self.number(slider["Illuminance"])
        onBattery = Self.bool(slider["OnBattery"])
        ecoMode = Self.bool(display["EcoModeState"])
        edrHeadroom = Self.number(edr["Headroom"])
        edrAvailableHeadroom = Self.number(edr["AvailableHeadroom"])
        edrMaxHeadroom = Self.number(edr["MaxHeadroom"])
        edrPeakNits = Self.number(edr["HDRMax"])
        trueToneActive = Self.bool(color["ColorAdaptationActive"])

        // 3x3 matrix applied to panel RGB, row-major. A row sum is what white gets.
        let ramp = (color["ColorRamp"] as? [String: Any])?["ColorRampTarget"] as? [Any] ?? []
        let matrix = ramp.compactMap(Self.number)
        if matrix.count == 9 {
            whiteGains = stride(from: 0, to: 9, by: 3).map { row in
                min(max(matrix[row] + matrix[row + 1] + matrix[row + 2], 0), 1)
            }
        }
    }

    // CoreBrightness hands numbers back as NSNumber, sometimes as strings.
    static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    static func bool(_ value: Any?) -> Bool? {
        number(value).map { $0 != 0 }
    }
}
