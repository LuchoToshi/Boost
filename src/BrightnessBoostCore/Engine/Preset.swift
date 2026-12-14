import Foundation

public enum Preset: String, CaseIterable, Codable, Sendable, Identifiable {
    case normal, enhanced, outdoor, maximum

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .normal: return "Normal"
        case .enhanced: return "Enhanced"
        case .outdoor: return "Outdoor"
        case .maximum: return "Maximum"
        }
    }

    public var summary: String {
        switch self {
        case .normal: return "Your original macOS settings."
        case .enhanced: return "Subtle visibility gain. Backlight unchanged."
        case .outdoor: return "Full backlight plus a medium tone curve for bright surroundings."
        case .maximum: return "Full backlight, native white point and the strongest stable tone curve."
        }
    }

    /// What the preset sets. `normal` has no recipe: it restores the original state.
    var recipe: Recipe? {
        switch self {
        case .normal: return nil
        case .enhanced: return Recipe(fullBacklight: false, visibility: 0.35, nativeWhite: false)
        case .outdoor: return Recipe(fullBacklight: true, visibility: 0.6, nativeWhite: false)
        case .maximum: return Recipe(fullBacklight: true, visibility: 1.0, nativeWhite: true)
        }
    }

    struct Recipe: Equatable {
        /// Slider to 100% and all real backlight headroom.
        var fullBacklight: Bool
        /// Tone-curve strength, 0…1.
        var visibility: Double
        /// Pause True Tone and Night Shift so no colour channel is held back.
        var nativeWhite: Bool
    }
}
