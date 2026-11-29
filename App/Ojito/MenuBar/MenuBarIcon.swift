import AppKit
import SwiftUI
import OjitoCore

struct MenuBarIcon: View {
    let worst: ServerStatus
    let newAlertCount: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(nsImage: StatusIconImage.make(expression: MascotExpression(worst), led: ledColor))
            .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : newAlertCount)
            .accessibilityLabel("\(AppIdentity.name): \(Theme.statusLabel(worst))")
    }

    private var ledColor: NSColor? {
        switch MascotExpression(worst) {
        case .atencion, .caido: NSColor(Theme.statusColor(worst))
        case .calma, .conectando: nil
        }
    }
}

enum StatusIconImage {
    private static let side: CGFloat = 18

    static func make(expression: MascotExpression, led: NSColor?) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            OjitoGlyph.draw(expression, in: rect, ink: .labelColor, led: led ?? .labelColor)
            return true
        }
        image.isTemplate = led == nil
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
