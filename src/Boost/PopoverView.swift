import BrightnessBoostCore
import SoundBoostCore
import SwiftUI

/// The whole UI: one popover, two tabs, in the style of Control Center.
/// Each tab is a column of rounded tiles; detail panels start folded.
struct PopoverView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case display, sound
        var id: String { rawValue }
        var title: String { self == .display ? "Display" : "Sound" }
        var symbol: String { self == .display ? "sun.max.fill" : "speaker.wave.3.fill" }
    }

    @ObservedObject var display: DisplayModel
    @ObservedObject var sound: SoundModel
    @ObservedObject var login: LoginItem
    let quit: () -> Void
    @AppStorage("tab") private var tab: Tab = .display

    private var anythingModified: Bool { display.state.isModified || sound.state.isModified }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topBar
            tabs
            Group {
                switch tab {
                case .display: DisplayPane(model: display)
                case .sound: SoundPane(model: sound)
                }
            }
            .transition(.opacity)
            footer
        }
        .padding(14)
        .frame(width: 340)
        .animation(.easeOut(duration: 0.15), value: tab)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(LinearGradient(colors: [.orange, .pink, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text("Boost")
                .font(.headline)
            Spacer()
            Button("Reset All") {
                display.reset()
                sound.reset()
            }
            .controlSize(.small)
            .disabled(!anythingModified)
            .help("Put display and sound back the way they were")
        }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases) { item in
                Button { tab = item } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.symbol)
                            .foregroundStyle(tab == item ? (item == .display ? Color.orange : Color.blue) : .secondary)
                        Text(item.title)
                        if isActive(item) {
                            Circle().fill(item == .display ? Color.orange : Color.blue).frame(width: 6, height: 6)
                                .accessibilityLabel("active")
                        }
                    }
                    .font(.subheadline.weight(tab == item ? .semibold : .regular))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if tab == item {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.background)
                                .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func isActive(_ item: Tab) -> Bool {
        item == .display ? display.state.isModified : sound.state.isModified
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Launch at login", isOn: Binding(get: { login.enabled }, set: login.set))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                Spacer()
                Button("Quit", action: quit)
                    .controlSize(.small)
                    .keyboardShortcut("q")
                    .help("Restore everything and quit")
            }
            if let note = login.note { Note(note) }
        }
    }
}

/// A rounded, filled tile, like the modules in Control Center.
struct Tile<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.4), lineWidth: 0.5))
    }
}
