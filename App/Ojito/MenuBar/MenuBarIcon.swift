import AppKit
import SwiftUI
import OjitoCore

struct MenuBarIcon: View {
    let worst: ServerStatus
    let newAlertCount: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(nsImage: StatusIconImage.make(expression: MascotExpression(worst), dot: NSColor(Theme.statusColor(worst))))
            .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : newAlertCount)
            .accessibilityLabel("\(AppIdentity.name): \(Theme.statusLabel(worst))")
    }
}

enum StatusIconImage {
    private static let glyphSide: CGFloat = 18
    private static let canvas = NSSize(width: 21, height: 18)
    private static let dotDiameter: CGFloat = 7
    private static let dotRing: CGFloat = 1.5

    static func make(expression: MascotExpression, dot: NSColor) -> NSImage {
        let image = NSImage(size: canvas, flipped: true) { rect in
            let glyph = NSRect(x: 0, y: 0, width: glyphSide, height: glyphSide)
            OjitoGlyph.draw(expression, in: glyph, ink: .labelColor, led: .clear)
            let dotRect = NSRect(x: rect.maxX - dotDiameter, y: rect.maxY - dotDiameter, width: dotDiameter, height: dotDiameter)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dotRect.insetBy(dx: -dotRing, dy: -dotRing)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            dot.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

#Preview {
    HStack(spacing: 16) {
        MenuBarIcon(worst: .online, newAlertCount: 0)
        MenuBarIcon(worst: .attention([]), newAlertCount: 0)
        MenuBarIcon(worst: .attention([.connectionRejected(.permissionDenied("Llave rechazada"))]), newAlertCount: 0)
        MenuBarIcon(worst: .down(since: .now), newAlertCount: 0)
        MenuBarIcon(worst: .unknown, newAlertCount: 0)
    }
    .padding(20)
}
