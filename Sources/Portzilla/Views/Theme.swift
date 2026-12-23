import AppKit
import SwiftUI

enum Theme {
    static let accent = dynamic(light: 0x11694A, dark: 0x74D3A6)
    static let danger = dynamic(light: 0xB3261E, dark: 0xFF8A7E)
    static let onDanger = dynamic(light: 0xFFFFFF, dark: 0x2C0906)
    static let secondary = dynamic(light: 0x55625C, dark: 0xA9B6AF)
    static let tertiary = dynamic(light: 0x65716B, dark: 0x8D9A93)
    static let tint = dynamic(light: 0xF7F9F6, dark: 0x1B2220)
    static let line = Color.primary.opacity(0.10)
    static let fill = Color.primary.opacity(0.065)
    static let selection = Color.primary.opacity(0.09)
    static let press = Color.primary.opacity(0.15)
    static let motion = Animation.snappy(duration: 0.2, extraBounce: 0)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Quiet text that gains a background under the pointer.
struct TextButton: ButtonStyle {
    var isDestructive = false
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        let color = isDestructive ? Theme.danger : Color.primary
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isHovering ? color : Theme.secondary)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(color.opacity(configuration.isPressed ? 0.18 : isHovering ? 0.09 : 0), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
            .onHover { isHovering = $0 }
    }
}

struct FilledButton: ButtonStyle {
    var isDestructive = false
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isDestructive ? Theme.onDanger : .primary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(isDestructive ? Theme.danger : isHovering ? Theme.press : Theme.fill, in: .rect(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(.rect)
            .onHover { isHovering = $0 }
    }
}

struct IconButton: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(isHovering ? .primary : Theme.secondary)
            .frame(width: 30, height: 30)
            .background(configuration.isPressed ? Theme.press : isHovering ? Theme.fill : .clear, in: .rect(cornerRadius: 9))
            .contentShape(.rect)
            .onHover { isHovering = $0 }
    }
}

struct KeyCap: View {
    let symbol: String

    var body: some View {
        Text(symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 19, minHeight: 19)
            .background(Theme.fill, in: .rect(cornerRadius: 5))
    }
}

/// Portzilla's mark: three dorsal plates, drawn on a 24 by 20 grid.
struct Fins: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        path.move(to: point(0.5, 18))
        path.addCurve(to: point(3.5, 9), control1: point(2.6, 15.5), control2: point(3.6, 12.5))
        path.addCurve(to: point(7.6, 18), control1: point(6, 11), control2: point(7.3, 14))
        path.closeSubpath()
        path.move(to: point(6.9, 9.5))
        path.addCurve(to: point(9, 1), control1: point(8.6, 7), control2: point(9.3, 4.5))
        path.addCurve(to: point(16.2, 18), control1: point(13.6, 4.5), control2: point(16, 10.5))
        path.addLine(to: point(8.7, 18))
        path.addCurve(to: point(6.9, 9.5), control1: point(8.6, 14.7), control2: point(8, 11.9))
        path.closeSubpath()
        path.move(to: point(16, 9.5))
        path.addCurve(to: point(17, 5.5), control1: point(16.7, 8.2), control2: point(17, 7))
        path.addCurve(to: point(23.2, 18), control1: point(20.5, 8.5), control2: point(22.7, 12.8))
        path.addLine(to: point(17.3, 18))
        path.addCurve(to: point(16, 9.5), control1: point(17.2, 14.8), control2: point(16.8, 12))
        path.closeSubpath()
        let scale = min(rect.width / 24, rect.height / 20)
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}
