// SPDX-License-Identifier: GPL-3.0-or-later
import KymataCore
import SwiftUI

// Colours live in the asset catalogue with light, dark and increased contrast variants:
// abyss #062335, deepAegean #0A4F70, midAegean #1278A8, foam #59C7EB, and the adaptive canvas, surface, ink, inkSoft, accent.

extension View {
    /// Reading matter sits on solid, high contrast surfaces. Glass is kept for controls that float.
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: .rect(cornerRadius: 22, style: .continuous))
    }
    func screen() -> some View {
        background { LinearGradient(colors: [.canvasTop, .canvas], startPoint: .top, endPoint: .center).ignoresSafeArea() }
    }
}

struct SectionTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        Text(text).font(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A capsule control on glass, tinted when it is the current choice.
struct GlassChip<Label: View>: View {
    var isOn = false
    let action: () -> Void
    @ViewBuilder let label: Label
    var body: some View {
        Button(action: action) {
            label.font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(isOn ? Color.white : Color.ink)
                .padding(.horizontal, 16).frame(minHeight: 44).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(.deepAegean).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A row of glass chips that scrolls sideways when it does not fit.
struct ChipRow<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) { HStack(spacing: 8) { content } }.padding(.horizontal, 20).padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .padding(.horizontal, -20)
    }
}

struct Notice: View {
    let text: LocalizedStringResource
    var symbol = "info.circle.fill"
    var body: some View {
        Label { Text(text).font(.subheadline).foregroundStyle(Color.ink) } icon: { Image(systemName: symbol).foregroundStyle(Color.accent) }
            .card(padding: 14)
    }
}

// MARK: Messages

extension LinkError {
    var message: LocalizedStringResource {
        switch self {
        case .badAddress: "That address is not usable. Check the host name and port in Settings."
        case .timedOut: "No answer. Check the address and your internet connection."
        case .refused: "The other end refused the connection. Your callsign or module may not be accepted there."
        case .wrongPassword: "The password was not accepted."
        case .closed: "The other end closed the connection."
        case .unreachable: "The network is unreachable."
        case .vocoder: "Your AMBE hardware did not answer. Check that AMBEserver is running on it and that this device is on the same network."
        }
    }
}
extension BMError {
    var message: LocalizedStringResource {
        switch self {
        case .missingToken: "Add your BrandMeister API key in Settings to change talkgroups."
        case .unauthorized: "BrandMeister did not accept the API key."
        case .notFound: "BrandMeister does not know this hotspot ID. It appears once the hotspot has logged in."
        case .rateLimited: "Too many requests. Wait a minute and try again."
        case .server, .badResponse: "BrandMeister returned an error. Try again later."
        case .offline: "BrandMeister cannot be reached. Check your internet connection."
        }
    }
}
extension RadioModel.Problem {
    var message: LocalizedStringResource {
        switch self {
        case .gate(.invalidCallsign): "Enter your callsign in Settings to transmit. Listening needs no licence."
        case .gate(.licenceNotConfirmed): "Confirm that you hold an amateur radio licence to transmit."
        case .gate(.modeHasNoVoice): "Your hotspot carries voice in this mode. Talk from your radio and watch the activity here."
        case .gate(.notLinked): "Connect first, then hold to talk."
        case .gate(.channelBusy): "Someone is talking. Wait for them to finish."
        case .gate(.missingDMRID): "Enter your 7-digit DMR ID in Settings."
        case .microphone: "Allow the microphone in the Settings app to talk."
        case .setup(.vocoder): "This mode needs your own AMBE hardware. Add its address in Settings."
        case .setup(.network): "Add your BrandMeister server and hotspot password in Settings."
        case .setup(.reflector): "Add a reflector name and address in Settings."
        case .setup(.hotspot): "Add your hotspot's address in Settings."
        }
    }
}
