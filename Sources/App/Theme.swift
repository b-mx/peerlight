// Colors and shapes of the design, for light and dark mode

import SwiftUI

// State is a macro in recent SDKs, which is only available with Xcode and not with the command line tools
typealias ViewState = SwiftUI.State

// The colors of the design, or those of macOS if the user prefers that
enum Theme {
    static var light: Color { return color(0xFFC24D, 0xFFC24D, .white) }
    static var surfaceRaised: Color { return color(0xFFFFFF, 0x181C45, .controlBackgroundColor) }
    static var borderStrong: Color { return color(0x6E759C, 0x757FC6, .secondaryLabelColor) }
    static var ink: Color { return color(0x12163F, 0xF1F2FC, .labelColor) }
    static var inkMuted: Color { return color(0x4F567C, 0xAEB4DB, .secondaryLabelColor) }
    static var accent: Color { return color(0x3A4FE0, 0x4F63EC, .controlAccentColor) }
    static var accentText: Color { return color(0x3A4FE0, 0x98A4FF, .linkColor) }
    static var switchOff: Color { return color(0x72768C, 0x74788F, .systemGray) }
    static var tunnel: Color { return color(0x141A5A, 0x4F63EC, .controlAccentColor) }
    static var danger: Color { return color(0xB3261E, 0xFF9385, .systemRed) }
    static var dangerSoft: Color { return color(0xFBE9E7, 0x3E1B2C, .systemRed, opacity: 0.12) }
    static var onDanger: Color { return color(0xFBE9E7, 0x3E1B2C, .white) }
    // the orange of macOS is too light to read as small text
    static var notice: Color { return Color(adaptive(hex(0x9A4B00), hex(0xFFB366))) }
    static var online: Color { return color(0x1E8E3E, 0x3DD68C, .systemGreen) }
    static var received: Color { return color(0x3A4FE0, 0x6B7CF5, .systemBlue) }
    static var sent: Color { return color(0x00839E, 0x2BB0BE, .systemOrange) }
    // on top of the blurred background, which is what menus of macOS have
    static var material: Color { return color(hex(0xF6F7FD, 0.95), hex(0x181C40, 0.97), .clear) }
    static var materialHover: Color {
        return color(hex(0x141A5A, 0.08), hex(0x000000, 0.26), .labelColor, opacity: 0.07)
    }
    static var panelBorder: Color { return color(hex(0x141A5A, 0.1), hex(0xAEB4DB, 0.22), .separatorColor) }

    private static func hex(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
        return NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: alpha)
    }

    private static func color(_ light: Int, _ dark: Int, _ system: NSColor, opacity: Double = 1) -> Color {
        return color(hex(light), hex(dark), system, opacity: opacity)
    }

    // opacity only applies to the system color
    private static func color(_ light: NSColor, _ dark: NSColor, _ system: NSColor, opacity: Double = 1) -> Color {
        if UserDefaults.standard.bool(forKey: Setting.systemColors) { return Color(system).opacity(opacity) }
        return Color(adaptive(light, dark))
    }

    private static func adaptive(_ light: NSColor, _ dark: NSColor) -> NSColor {
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

// Round at the top, (nearly) square at the bottom
struct Arch: Shape {
    var foot: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - foot))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.minY + radius), radius: radius,
                    startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - foot))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - foot, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + foot, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - foot), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// The real state of a tunnel. The shapes also differ without color.
struct StatusLamp: View {
    let state: TunnelState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isRising = false

    var body: some View {
        ZStack(alignment: .bottom) {
            switch state {
            case .off:
                Arch(foot: 1).stroke(Theme.borderStrong, lineWidth: 2).padding(1)
                Arch().stroke(Theme.borderStrong, lineWidth: 2).frame(width: 6, height: 9).padding(.bottom, 1)
            case .connecting:
                Arch(foot: 2).fill(Theme.tunnel)
                Rectangle().fill(Theme.light).frame(width: 8, height: reduceMotion ? 5 : isRising ? 9 : 3)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1.2).repeatForever(autoreverses: true),
                               value: isRising)
                    .onAppear { isRising = true }
            case .connected, .attention:
                Arch(foot: 2).fill(Theme.tunnel)
                Arch().fill(Theme.light).frame(width: 8, height: 12).shadow(color: Theme.light.opacity(0.7), radius: 3)
            case .failed:
                Arch(foot: 2).fill(Theme.danger)
                RoundedRectangle(cornerRadius: 1).fill(Theme.surfaceRaised).frame(width: 12, height: 3)
                    .padding(.bottom, 7)
            }
        }
        .frame(width: 20, height: 20)
        .overlay(badge, alignment: .topTrailing)
        .accessibility(hidden: true)
    }

    @ViewBuilder private var badge: some View {
        if state == .attention || state == .connected {
            Circle().fill(state == .connected ? Theme.online : Theme.danger).frame(width: 9, height: 9)
                .background(Circle().fill(Theme.surfaceRaised).padding(-2))
                .offset(x: 4, y: -3)
        }
    }
}

// Shows whether a tunnel should be connected. A control of its own as the native one turns gray in a panel.
struct TunnelSwitch: View {
    let name: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule().fill(isOn ? Theme.accent : Theme.switchOff).frame(width: 30, height: 18)
                .overlay(Circle().fill(Color.white).frame(width: 14, height: 14).offset(x: isOn ? 6 : -6))
                .animation(.easeOut(duration: 0.18), value: isOn)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibility(label: Text(name))
        .accessibility(value: Text(isOn ? "On" : "Off"))
    }
}

struct SmallButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13)).foregroundColor(Theme.ink)
            .padding(.horizontal, 8).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.surfaceRaised))
            .background(RoundedRectangle(cornerRadius: 6).stroke(Theme.borderStrong, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
