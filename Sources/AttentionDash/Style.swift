import SwiftUI

extension Color {
    static let canvas = adaptive(0xfbf7ef, 0x1c201c)
    static let card = adaptive(0xfffdf8, 0x252a24)
    static let quiet = adaptive(0xefebe4, 0x30352e)
    static let muted = adaptive(0x70685d, 0xbab8aa)
    static let ink = adaptive(0x28231e, 0xf9f3e5)
    static let accent = adaptive(0x315c39, 0xadd5a9)
    static let line = adaptive(0xddd6cc, 0x42483e)
    static let wash = adaptive(0xe1ead9, 0x354a39)
    static let moss = adaptive(0x48734e, 0x83b480)
    static let rust = adaptive(0x965e40, 0xf3ab7f)
    static let teal = adaptive(0x3a6560, 0x98cdc1)

    static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let n = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
                           blue: CGFloat(n & 255) / 255, alpha: 1)
        })
    }
}

extension Font {
    static func book(_ size: CGFloat) -> Font { .custom("Georgia", size: size) }
}

extension View {
    func heading() -> some View { self.font(.book(20)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader) }
    func allWidth() -> some View { self.frame(maxWidth: .infinity, alignment: .leading) }
}

struct PlainAction: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.accent.opacity(hover ? 0.08 : 0)))
            .onHover { hover = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hover)
    }
}

struct TextLink: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.accent)
            .underline(hover).opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}

struct ShareTrack: View {
    let value: Double
    let total: Double
    var tint: Color = .moss
    var body: some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: 1.5).fill(Color.line.opacity(0.6))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(tint).frame(width: total > 0 ? geo.size.width * value / total : 0)
                }
        }.frame(height: 4).accessibilityHidden(true)
    }
}

func percent(_ value: Double, of total: Double) -> String {
    total > 0 ? (value / total).formatted(.percent.precision(.fractionLength(0))) : "—"
}
