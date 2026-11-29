import AppKit
import SwiftUI
import OjitoCore

struct MenuBarIcon: View {
    let worst: ServerStatus
    let newAlertCount: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(nsImage: StatusIconImage.make(dotColor: NSColor(Theme.statusColor(worst))))
            .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : newAlertCount)
            .accessibilityLabel("\(AppIdentity.name): \(Theme.statusLabel(worst))")
    }
}

enum StatusIconImage {
    private static let canvas = NSSize(width: 22, height: 16)
    private static let dotDiameter: CGFloat = 6
    private static let dotRing: CGFloat = 1.5

    static func make(dotColor: NSColor) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        let symbol = NSImage(systemSymbolName: "server.rack", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        let image = NSImage(size: canvas, flipped: false) { rect in
            if let symbol {
                let origin = NSPoint(x: 0, y: (rect.height - symbol.size.height) / 2)
                let symbolRect = NSRect(origin: origin, size: symbol.size)
                symbol.draw(in: symbolRect)
                NSColor.labelColor.set()
                symbolRect.fill(using: .sourceAtop)
            }
            let dot = NSRect(x: rect.width - dotDiameter, y: 0, width: dotDiameter, height: dotDiameter)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -dotRing, dy: -dotRing)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            dotColor.setFill()
            NSBezierPath(ovalIn: dot).fill()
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
        MenuBarIcon(worst: .down(since: .now), newAlertCount: 0)
        MenuBarIcon(worst: .unknown, newAlertCount: 0)
    }
    .padding(20)
}
