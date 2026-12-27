import SwiftUI

extension Color {
    private static func pair(_ day: Int, _ night: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
            return NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let canvas = pair(0xF9FAFD, 0x1C1D24)
    static let rail = pair(0xF0F1F8, 0x23242D)
    static let card = pair(0xFFFFFF, 0x282A35)
    static let ink = pair(0x1E2133, 0xF3F3FA)
    static let muted = pair(0x62677C, 0xB3B6CA)
    static let brand = pair(0x5146C9, 0xB0A7FF)
    static let primaryButton = pair(0x554AD4, 0x5B51D8)
    static let highlight = pair(0xE0E0FF, 0x38365C)
    static let edge = pair(0xDEE0EC, 0x414455)
}

extension View {
    func cardSurface(radius: CGFloat = 12, fill: Color = .card, stroke: Color = .edge) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self.background(shape.fill(fill)).overlay(shape.strokeBorder(stroke, lineWidth: 1))
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(primary ? Color.white : Color.ink)
            .padding(.horizontal, 13).frame(height: 33)
            .cardSurface(radius: 9, fill: primary ? .primaryButton : .card,
                         stroke: !primary && hovering ? .brand : primary ? .primaryButton : .edge)
            .brightness(configuration.isPressed ? -0.08 : hovering && primary ? 0.045 : 0)
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink)
    }
}

struct Heading<Tools: View>: View {
    let title: String
    @ViewBuilder let tools: Tools

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 26, weight: .bold)).tracking(-0.6)
                .foregroundStyle(Color.ink)
            Spacer()
            tools
        }
        .frame(minHeight: 34)
    }
}

struct AppIcon: View {
    let bundleID: String
    var size: CGFloat = 28
    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "macwindow").resizable().scaledToFit().foregroundStyle(Color.muted)
            }
        }.frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct BrandMark: View {
    var body: some View {
        Image(nsImage: BrandArtwork.image(size: 40))
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
    }
}

struct Feedback: View {
    let notice: Notice
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: notice.warning ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(notice.warning ? .orange : Color(red: 0.73, green: 0.70, blue: 1.0))
                .font(.system(size: 16))
            Text(notice.message)
                .font(.system(size: 13, weight: .medium)).lineLimit(4)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(Color(red: 0.1, green: 0.15, blue: 0.19).opacity(0.97),
                    in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 3)
    }
}

struct RefreshButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "arrow.clockwise").frame(width: 20, height: 22) }
            .buttonStyle(.plain)
            .foregroundStyle(Color.muted)
            .help("Refresh")
            .accessibilityLabel("Refresh")
            .keyboardShortcut("r")
    }
}
