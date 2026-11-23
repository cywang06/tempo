import SwiftUI
import AppKit

enum Palette {
    static let background = Color.adaptive(light: 0xF8F7F2, dark: 0x1D2521)
    static let sidebar = Color.adaptive(light: 0xECEFE8, dark: 0x26342C)
    static let ink = Color.adaptive(light: 0x263C30, dark: 0xEEF2E8)
    static let muted = Color.adaptive(light: 0x68786D, dark: 0xABB9AC)
    static let accent = Color.adaptive(light: 0x426B50, dark: 0x9BC4A4)
    static let line = Color.adaptive(light: 0xD9E1D8, dark: 0x45584B)
    static let surface = Color.adaptive(light: 0xFFFEFB, dark: 0x2A3930)
    static let buttonFill = Color.adaptive(light: 0x263C30, dark: 0xA9D0B2)
    static let buttonText = Color.adaptive(light: 0xFFFFFF, dark: 0x1D2920)
}
extension Color {
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let darkMode = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = darkMode ? dark : light
            return NSColor(red: CGFloat((hex >> 16) & 255) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
extension Category {
    var tint: Color {
        switch self {
        case .study: return .adaptive(light: 0x5F7864, dark: 0xACD2B5)
        case .personal: return .adaptive(light: 0xA58261, dark: 0xD9B698)
        case .health: return .adaptive(light: 0x678A89, dark: 0xA8CFCC)
        case .class: return .adaptive(light: 0x8E89A3, dark: 0xCBC4DF)
        }
    }
    var wash: Color {
        switch self {
        case .study: return .adaptive(light: 0xE4EBDF, dark: 0x354B3B)
        case .personal: return .adaptive(light: 0xF2ECE3, dark: 0x514337)
        case .health: return .adaptive(light: 0xE5EFEC, dark: 0x344C49)
        case .class: return .adaptive(light: 0xEFEDF3, dark: 0x484459)
        }
    }
}
struct Eyebrow: View {
    let text: String
    var serif = false
    var body: some View { Text(text).font(.system(size: 10, weight: .semibold, design: serif ? .serif : .default)).tracking(2).foregroundStyle(Palette.muted) }
}
struct QuietButton: ButtonStyle {
    var prominent = false
    var serif = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium, design: serif ? .serif : .default))
            .padding(.horizontal, 19).padding(.vertical, 12)
            .foregroundStyle(prominent ? Palette.buttonText : Palette.ink)
            .background(prominent ? Palette.buttonFill : Palette.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 11))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}
struct HoverSurface: ViewModifier {
    @State private var hovered = false
    func body(content: Content) -> some View {
        content.brightness(hovered ? -0.025 : 0)
            .onHover { hovered = $0 }.animation(.easeOut(duration: 0.18), value: hovered)
    }
}

// One restrained easing curve for spatial state changes; never spring or bounce.
enum TempoMotion {
    static func flow(reduced: Bool) -> Animation {
        .timingCurve(0.22, 0.7, 0.2, 1, duration: reduced ? 0 : 0.65)
    }
}

struct LiveIndicator: View {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !active || reduceMotion)) { context in
            let phase = active && !reduceMotion ? (sin(context.date.timeIntervalSinceReferenceDate * .pi / 3.5) + 1) / 2 : 0.5
            ZStack {
                Circle().fill(Palette.accent.opacity(0.035 + phase * 0.025)).frame(width: 16, height: 16)
                Circle().fill(active ? Palette.accent : Palette.muted)
                    .frame(width: 6, height: 6).opacity(active ? 0.8 + phase * 0.15 : 0.7)
            }
        }.frame(width: 16, height: 16).accessibilityHidden(true)
    }
}
