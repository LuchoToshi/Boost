import os
import SwiftUI

/// `/usr/bin/log stream --predicate 'subsystem == "local.boost"'` shows what the app does.
let appLog = Logger(subsystem: "local.boost", category: "app")

// MARK: - Pieces

/// What a control changes. Shown next to every control title.
enum GainKind {
    case physical, software

    var label: String { self == .physical ? "PHYSICAL" : "SOFTWARE" }
    var color: Color { self == .physical ? .orange : .blue }
    var help: String {
        self == .physical
            ? "Changes the real backlight. More light leaves the screen."
            : "Changes how pixels are drawn. The backlight stays the same."
    }
}

/// Where a number comes from.
enum ValueSource: String {
    /// Read from macOS (CoreBrightness, the display driver, NSScreen).
    case reported
    /// Measured on this Mac during development. See docs/measurements.md.
    case measured
    /// Calculated from a model, not read from anything.
    case estimated

    var help: String {
        switch self {
        case .reported: return "Reported by macOS. Not checked with a light meter."
        case .measured: return "Measured on this Mac during development."
        case .estimated: return "Calculated, not measured."
        }
    }
}

struct ControlHeader: View {
    let title: String
    let kind: GainKind
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
            Text(kind.label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(kind.color)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(kind.color.opacity(0.15), in: Capsule())
                .help(kind.help)
            Spacer()
            Text(value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    let source: ValueSource?
    let detail: String?

    init(_ label: String, _ value: String, source: ValueSource? = nil, detail: String? = nil) {
        self.label = label
        self.value = value
        self.source = source
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(value)
                        .fixedSize(horizontal: false, vertical: true)
                    if let source {
                        Text(source.rawValue)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .overlay(Capsule().strokeBorder(.secondary.opacity(0.4)))
                            .fixedSize()
                            .help(source.help)
                    }
                }
                if let detail {
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
    }
}

/// Backlight as a share of the panel maximum, with a tick where the macOS
/// slider tops out. The stretch right of the tick is what boost unlocks.
struct BacklightGauge: View {
    let now: Double
    let sliderMax: Double?
    let panelMax: Double

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(LinearGradient(colors: [.yellow, .orange], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(width * fraction(now), 6))
                if let sliderMax, panelMax - sliderMax >= 1 {
                    Rectangle()
                        .fill(.primary.opacity(0.55))
                        .frame(width: 1.5, height: 10)
                        .offset(x: width * fraction(sliderMax) - 0.75)
                }
            }
            .frame(height: 10, alignment: .center)
        }
        .frame(height: 10)
        .animation(.easeOut(duration: 0.25), value: now)
    }

    private func fraction(_ nits: Double) -> Double {
        guard panelMax > 0 else { return 0 }
        return min(max(nits / panelMax, 0), 1)
    }
}

enum Format {
    static func whole(_ value: Double) -> String { String(Int(value.rounded())) }
    static func percent(_ value: Double) -> String { "\(whole(value * 100))%" }
    static func ratio(_ value: Double) -> String { String(format: "%.1f", value) }
    static func nits(_ value: Double?) -> String { value.map { "\(whole($0)) nits" } ?? "Not reported" }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
