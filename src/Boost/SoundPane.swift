import SoundBoostCore
import SwiftUI

/// The whole UI: one popover under the menu bar icon.
///
/// Same two rules as Brightness Boost:
///  - The physical gain (macOS volume, the amplifier) and the software gain
///    (signal boost with limiter) never share a control.
///  - Every number says where it comes from: reported by macOS, measured on
///    this Mac during development, or estimated.
struct SoundPane: View {
    @ObservedObject var model: SoundModel
    @AppStorage("showsSystemInfo") private var showsSystemInfo = false

    private var state: SoundEngine.State { model.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.recoveredFromCrash { recoveryNote }
            Tile { header }
            presets
            Tile { volume }
            Tile { boost }
            Tile { systemInfo }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(state.volume.map { Format.percent($0) } ?? "–")
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                Text("volume")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if state.boostActive {
                    Text("+\(Format.whole(state.boostDB)) dB")
                        .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.blue)
                }
                Spacer()
                if state.muted { Text("Muted").font(.caption).foregroundStyle(.orange) }
            }
            LevelGauge(volume: state.volume ?? 0, boostDB: state.boostActive ? state.boostDB : 0)
            if let device = state.device {
                HStack(spacing: 4) {
                    Image(systemName: icon(for: device.kind))
                    Text(device.name).lineLimit(1)
                    Spacer()
                    Text(state.volumeDB.map { String(format: "%.1f dB", $0) } ?? "")
                        .monospacedDigit()
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            } else {
                Note("No sound output found.")
            }
        }
    }

    private var recoveryNote: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(.orange)
            Text("The app did not quit cleanly last time. Your original volume was restored.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("OK", action: model.dismissRecoveryNote)
                .controlSize(.small)
        }
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: Presets

    private var presets: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Preset", selection: Binding(
                get: { state.preset },
                set: { if let preset = $0 { model.apply(preset) } }
            )) {
                ForEach(Preset.allCases) { preset in
                    Text(preset.title).tag(Optional(preset))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(state.preset?.summary ?? "Custom settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(state.device == nil)
    }

    // MARK: Volume (physical)

    private var volume: some View {
        VStack(alignment: .leading, spacing: 4) {
            ControlHeader(title: "Volume", kind: .physical, value: volumeText)
            HStack(spacing: 8) {
                Slider(value: Binding(get: { state.volume ?? 0 }, set: model.setVolume), in: 0...1) {
                    Text("Volume")
                } minimumValueLabel: {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
                .labelsHidden()
                Button("Max", action: model.maximize)
                    .help("Volume to 100% plus a +12 dB signal boost")
            }
            .disabled(state.volume == nil)
            if state.device != nil, state.volume == nil {
                Note("This output has no volume control. Use the device's own buttons.")
            }
        }
    }

    private var volumeText: String {
        guard let volume = state.volume else { return "None" }
        return Format.percent(volume)
    }

    // MARK: Boost (software)

    private var boost: some View {
        VStack(alignment: .leading, spacing: 4) {
            ControlHeader(title: "Boost", kind: .software, value: state.boostDB > 0 ? "+\(Format.whole(state.boostDB)) dB" : "Off")
            Slider(value: Binding(get: { state.boostDB }, set: { model.setBoost($0.rounded()) }),
                   in: 0...SoundEngine.maxBoostDB, step: 1) {
                Text("Boost")
            } minimumValueLabel: {
                Text("0").font(.caption2).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text("+\(Format.whole(SoundEngine.maxBoostDB))").font(.caption2).foregroundStyle(.secondary)
            }
            .labelsHidden()
            .disabled(state.device == nil)
            boostStatus
        }
    }

    @ViewBuilder
    private var boostStatus: some View {
        if state.boostDB > 0 {
            switch state.access {
            case .asking, .unknown:
                Note("Waiting for permission. macOS asks once whether Sound Boost may read the sound your Mac plays.")
            case .denied:
                VStack(alignment: .leading, spacing: 4) {
                    Note("No permission to read system sound, so the boost is off. Your sound plays as normal.")
                    Button("Open Privacy Settings", action: model.openPrivacySettings)
                        .controlSize(.small)
                }
            case .granted:
                if state.boostFailed {
                    Note("macOS would not route this output through the boost. Your sound plays as normal.")
                } else if state.boostActive {
                    LimiterMeter(reduction: model.recentReduction, silent: state.meters?.isSilent ?? true)
                    if state.volumeHasRoom {
                        Note("Raise the volume first. The amplifier gives clean gain; the boost squeezes loud parts.")
                    }
                    if state.device?.isWornOnHead == true {
                        Note("Headphones: peaks stay at what 100% gives, but the average gets louder. Mind your ears.")
                    }
                }
            }
        } else {
            Note("Makes quiet and average sound louder. Peaks are held at -1\u{00A0}dB, so nothing clips.")
        }
    }

    // MARK: System info

    private var systemInfo: some View {
        DisclosureGroup(isExpanded: $showsSystemInfo) {
            VStack(alignment: .leading, spacing: 6) {
                InfoRow("Output", state.device.map { "\($0.name), \($0.kindDescription.lowercased())" } ?? "None",
                        source: .reported)
                InfoRow("Volume", volumeDecibels, source: .reported,
                        detail: "100% is 0 dB, the amplifier's own maximum. macOS has no hidden cap here.")
                InfoRow("Boost", boostSummary, source: state.boostActive ? .reported : nil)
                InfoRow("Measured", measuredGain, source: measuredHere ? .measured : nil,
                        detail: measuredHere ? "Microphone, 25% volume, built-in speakers. Bass gains least." : nil)
                InfoRow("Delay", "About 2 ms extra", source: .estimated,
                        detail: "1.5 ms limiter look-ahead plus one audio buffer.")
                InfoRow("Battery", "Small: one audio thread, only while boosting", source: .estimated)
            }
            .padding(.top, 6)
        } label: {
            Text("What is happening")
                .font(.subheadline.weight(.medium))
        }
    }

    private var volumeDecibels: String {
        guard let decibels = state.volumeDB else { return "Not reported" }
        return String(format: "%.1f dB", decibels)
    }

    private var boostSummary: String {
        guard state.boostActive, let meters = state.meters, !meters.isSilent else {
            return state.boostActive ? "Running, no sound playing" : "Off"
        }
        return String(format: "In %.0f dB, out %.0f dB (average)", meters.rmsIn, meters.rmsOut)
    }

    // Measured once on the Mac this app was built for. See docs/measurements.md.
    private var measuredHere: Bool { HardwareModel.current == "Mac17,3" }

    private var measuredGain: String {
        measuredHere ? "+6/+12/+18 dB gave +6/+9/+12 dB at 1 kHz" : "Not measured on this Mac"
    }

    private func icon(for kind: OutputDevice.Kind) -> String {
        switch kind {
        case .builtInSpeakers: return "laptopcomputer"
        case .headphones: return "headphones"
        case .bluetooth: return "airpodspro"
        case .airPlay: return "airplayaudio"
        case .other: return "hifispeaker"
        }
    }
}

// MARK: - Pieces

/// How hard the limiter works right now. Green: untouched. Orange: peaks turned down.
struct LimiterMeter: View {
    let reduction: Double
    let silent: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text("Limiter")
                .foregroundStyle(.secondary)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(reduction > 6 ? Color.red : Color.orange)
                        .frame(width: proxy.size.width * min(reduction / 12, 1))
                }
            }
            .frame(height: 6)
            Text(label)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .trailing)
        }
        .font(.caption)
        .animation(.easeOut(duration: 0.2), value: reduction)
        .help("How far loud peaks are turned down. Above 6 dB the sound gets flat and squashed.")
    }

    private var label: String {
        if silent { return "no sound" }
        if reduction < 0.1 { return "idle, clean" }
        return String(format: "-%.1f dB peaks", reduction)
    }
}

enum HardwareModel {
    static let current: String = {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }()
}

/// Volume as a share of the amplifier's range, with the boost drawn on top in
/// blue. The boost part is scaled to 18 dB, not to loudness: it shows that it
/// is there, not how much louder it sounds.
struct LevelGauge: View {
    let volume: Double
    let boostDB: Double

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let volumeWidth = width * 0.8 * min(max(volume, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(LinearGradient(colors: [.orange.opacity(0.8), .orange], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(volumeWidth, 6))
                if boostDB > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                        .frame(width: width * 0.2 * min(boostDB / 18, 1) + 6)
                        .offset(x: volumeWidth - 3)
                }
            }
        }
        .frame(height: 10)
        .animation(.easeOut(duration: 0.25), value: volume)
        .animation(.easeOut(duration: 0.25), value: boostDB)
        .accessibilityLabel("Volume \(Int((volume * 100).rounded())) percent, boost \(Int(boostDB)) dB")
    }
}
