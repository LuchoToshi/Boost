import BrightnessBoostCore
import SwiftUI

/// The whole UI: one popover under the menu bar icon.
///
/// Two rules the layout follows:
///  - Physical gain (real backlight) and software gain (tone curve) never share
///    a control, and each control says which one it is.
///  - Every number says where it comes from: reported by macOS, measured during
///    development, or estimated. No nits figure is invented.
struct DisplayPane: View {
    @ObservedObject var model: DisplayModel
    @AppStorage("showsSystemInfo") private var showsSystemInfo = false

    private var state: BoostEngine.State { model.state }
    private var status: DisplayStatus { model.state.status }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.recoveredFromCrash { recoveryNote }
            Tile { header }
            presets
            Tile {
                VStack(alignment: .leading, spacing: 14) {
                    brightness
                    boost
                }
            }
            Tile { visibility }
            Tile { systemInfo }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let now = status.nits, let panelMax = status.panelMaxNits {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Format.whole(now))")
                            .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                        Text("nits")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("backlight, reported by macOS")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    BacklightGauge(now: now, sliderMax: sliderMaximum, panelMax: panelMax)
                    HStack {
                        if let sliderMax = sliderMaximum, panelMax - sliderMax >= 1 {
                            Text("macOS slider stops at \(Format.whole(sliderMax))")
                        }
                        Spacer()
                        Text("panel maximum \(Format.whole(panelMax))")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var recoveryNote: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(.orange)
            Text("The app did not quit cleanly last time. Your original display settings were restored.")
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
    }

    // MARK: Brightness (physical)

    private var brightness: some View {
        VStack(alignment: .leading, spacing: 4) {
            ControlHeader(title: "Brightness", kind: .physical, value: Format.percent(state.brightness))
            HStack(spacing: 8) {
                Slider(value: Binding(get: { state.brightness }, set: model.setBrightness), in: 0...1) {
                    Text("Brightness")
                } minimumValueLabel: {
                    Image(systemName: "sun.min").foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Image(systemName: "sun.max").foregroundStyle(.secondary)
                }
                .labelsHidden()
                Button("Max", action: model.maximize)
                    .help("Slider to 100% plus all real backlight headroom")
            }
            .disabled(!model.canControlBrightness)
            if !model.canControlBrightness {
                Note("No built-in display to control right now.")
            }
        }
    }

    // MARK: Boost (physical)

    @ViewBuilder
    private var boost: some View {
        if state.boostAvailable, let range = state.boostRange {
            VStack(alignment: .leading, spacing: 4) {
                ControlHeader(title: "Boost", kind: .physical, value: boostValue(range))
                Slider(value: Binding(get: { state.boost }, set: model.setBoost), in: 0...1) {
                    Text("Boost")
                }
                .labelsHidden()
                Note(state.boost > 0
                    ? "Real backlight above the macOS slider. Auto-brightness is paused while boost is on."
                    : "Real backlight. Unlocks the \(Format.whole(range.ceiling - range.base)) nits macOS holds back right now.")
            }
        } else if model.canControlBrightness {
            VStack(alignment: .leading, spacing: 4) {
                ControlHeader(title: "Boost", kind: .physical, value: "Not available")
                Note(boostUnavailableReason)
            }
        }
    }

    private func boostValue(_ range: (base: Double, ceiling: Double)) -> String {
        guard state.boost > 0 else { return "Off" }
        return "+\(Format.whole(state.boost * (range.ceiling - range.base))) nits"
    }

    private var boostUnavailableReason: String {
        if state.thermallyLimited {
            return "macOS reports thermal pressure. Boost is paused so the Mac can cool down."
        }
        if let ceiling = status.ceilingNits, let panelMax = status.panelMaxNits, ceiling < panelMax - 1 {
            return "macOS caps the backlight at \(Format.whole(ceiling)) nits right now. The slider already reaches that."
        }
        if let ceiling = status.ceilingNits {
            return "The slider already reaches the panel maximum of \(Format.whole(ceiling)) nits here. There is no brighter setting."
        }
        return "macOS does not report the backlight range, so there is nothing to unlock safely."
    }

    // MARK: Visibility (software)

    private var visibility: some View {
        VStack(alignment: .leading, spacing: 4) {
            ControlHeader(
                title: "Visibility Boost", kind: .software,
                value: state.visibility > 0 ? Format.percent(state.visibility) : "Off")
            Slider(value: Binding(get: { state.visibility }, set: model.setVisibility), in: 0...1) {
                Text("Visibility Boost")
            }
            .labelsHidden()
            .disabled(!model.canControlBrightness)
            Note("Not extra light. Lifts shadows and midtones so the screen reads better in glare. White stays white.")
        }
    }

    // MARK: System info

    private var systemInfo: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { showsSystemInfo.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(showsSystemInfo ? 90 : 0))
                    Text("System info")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(gainSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsSystemInfo {
                VStack(alignment: .leading, spacing: 6) {
                    InfoRow("Mac", "\(model.mac.productName)", detail: "\(model.mac.modelIdentifier), \(model.mac.chip), macOS \(model.mac.osVersion)")
                    InfoRow("Backlight now", Format.nits(status.nits), source: status.nits == nil ? nil : .reported)
                    InfoRow("Slider maximum", Format.nits(sliderMaximum),
                            source: sliderMaximum == nil ? nil : .reported, detail: sliderLimitReason)
                    InfoRow("Panel maximum", Format.nits(status.panelMaxNits), source: status.panelMaxNits == nil ? nil : .reported)
                    InfoRow("HDR / EDR", edrValue, source: model.edr == nil ? nil : .reported, detail: edrDetail)
                    InfoRow("White point", whitePointValue, source: status.whiteGains == nil ? nil : .reported, detail: whitePointDetail)
                    InfoRow("Technique", techniques.first ?? "None. macOS settings untouched.",
                            detail: techniques.dropFirst().joined(separator: "\n").nilIfEmpty)
                    InfoRow("Physical gain", physicalGain, source: state.boost > 0 ? .reported : nil)
                    InfoRow("Software gain", softwareGain, source: state.visibility > 0 ? .estimated : nil)
                    InfoRow("Battery", batteryValue, source: batterySource, detail: batteryDetail)
                }
                .transition(.opacity)
            }
        }
    }

    /// One line that always says what kind of gain is active.
    private var gainSummary: String {
        switch (state.boost > 0, state.visibility > 0) {
        case (true, true): return "Physical + software"
        case (true, false): return "Physical gain"
        case (false, true): return "Software gain only"
        case (false, false): return "No gain active"
        }
    }

    /// What the macOS slider reaches without this app. While boost is on, and
    /// for a few seconds after, that is the value from just before boost:
    /// boost lifts the cap itself.
    private var sliderMaximum: Double? {
        state.boostRange?.base ?? status.normalMaxNits
    }

    private var sliderLimitReason: String? {
        if state.boost > 0 { return "Before boost. The cap is lifted now." }
        guard state.boostAvailable, status.dynamicSliderEnabled == true else { return nil }
        var parts = ["Auto-brightness cap"]
        if let lux = status.illuminanceLux { parts.append("\(Format.whole(lux)) lux") }
        if status.onBattery == true { parts.append("on battery") }
        return parts.joined(separator: ", ")
    }

    private var edrValue: String {
        guard let edr = model.edr else { return "Not reported" }
        guard edr.isAvailable else { return "Not available" }
        return "Available, up to \(Format.ratio(edr.potential))×"
    }

    private var edrDetail: String? {
        guard model.edr?.isAvailable == true,
              let peak = status.edrPeakNits, let panelMax = status.panelMaxNits else { return nil }
        if peak <= panelMax + 1 {
            return "Peaks at \(Format.whole(peak)) nits, the panel maximum. HDR adds no brightness here."
        }
        return "HDR white peaks at \(Format.whole(peak)) nits."
    }

    private var whitePointValue: String {
        guard let gains = status.whiteGains, gains.count == 3 else { return "Not reported" }
        guard status.whiteIsAttenuated else { return "Native, all channels 100%" }
        return "Green \(Format.percent(gains[1])), blue \(Format.percent(gains[2]))"
    }

    private var whitePointDetail: String? {
        guard status.whiteIsAttenuated else { return nil }
        return state.nativeWhite
            ? "Still fading back to native."
            : "Held back by True Tone or Night Shift."
    }

    private var techniques: [String] {
        var list: [String] = []
        if state.boost > 0 { list.append("Auto-brightness cap lifted, backlight set directly") }
        if state.nativeWhite { list.append("Native white point, colour tints paused") }
        if state.visibility > 0 { list.append("Tone curve in the display gamma table") }
        if list.isEmpty, state.isModified { list.append("macOS brightness slider") }
        return list
    }

    private var physicalGain: String {
        guard state.boost > 0, let base = state.boostBaseNits, let now = status.nits else { return "None" }
        return "+\(Format.whole(max(now - base, 0))) nits over the slider"
    }

    private var softwareGain: String {
        guard state.visibility > 0 else { return "None" }
        let gain = ToneCurve(strength: state.visibility).estimatedMidtoneLuminanceGain
        return "Mid-grey about +\(Format.whole((gain - 1) * 100))%, white +0%"
    }

    // Measured once on the Mac this app was built for. See docs/measurements.md.
    private var batteryIsMeasuredHere: Bool { model.mac.modelIdentifier == "Mac17,3" }

    private var batteryValue: String {
        batteryIsMeasuredHere ? "Full boost +0.5 to +1.4 W" : "Not measured on this Mac"
    }

    private var batterySource: ValueSource? { batteryIsMeasuredHere ? .measured : nil }

    private var batteryDetail: String? {
        batteryIsMeasuredHere
            ? "System power on this Mac. Tone curve: no cost."
            : "More backlight uses more power. The tone curve costs none."
    }

}

