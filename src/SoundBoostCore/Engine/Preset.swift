import Foundation

public enum Preset: String, CaseIterable, Codable, Sendable, Identifiable {
    case normal, louder, maximum

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .normal: return "Normal"
        case .louder: return "Louder"
        case .maximum: return "Maximum"
        }
    }

    public var summary: String {
        switch self {
        case .normal: return "Your original volume. Sound untouched."
        case .louder: return "+6 dB signal boost. Your volume stays where it is."
        case .maximum: return "Volume to 100% plus a +12 dB signal boost."
        }
    }

    /// Nil volume: leave the volume alone. `normal` has no recipe: it restores.
    var recipe: (volume: Double?, boostDB: Double)? {
        switch self {
        case .normal: return nil
        case .louder: return (nil, 6)
        case .maximum: return (1, 12)
        }
    }
}
