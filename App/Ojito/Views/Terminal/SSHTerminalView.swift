import AppKit
import SwiftTerm
import SwiftUI

struct SSHTerminalView: NSViewRepresentable {
    let connection: TerminalConnection

    func makeCoordinator() -> Coordinator {
        Coordinator(connection: connection)
    }

    func makeNSView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero, font: TerminalStyle.font)
        TerminalStyle.apply(to: view)
        view.terminalDelegate = context.coordinator
        connection.attach(view)
        return view
    }

    func updateNSView(_ view: TerminalView, context: Context) {}

    @MainActor
    final class Coordinator: @preconcurrency TerminalViewDelegate {
        let connection: TerminalConnection

        init(connection: TerminalConnection) {
            self.connection = connection
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            connection.send(data)
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            connection.resize(cols: newCols, rows: newRows, of: source)
        }

        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()) else { return }
            NSWorkspace.shared.open(url)
        }

        func bell(source: TerminalView) {}
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}

        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func clipboardCopy(source: TerminalView, content: Data) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}

@MainActor
enum TerminalStyle {
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    static func apply(to view: TerminalView) {
        view.nativeBackgroundColor = NSColor(Theme.Colors.canvas)
        view.nativeForegroundColor = NSColor(Theme.Colors.textPrimary)
        view.caretColor = NSColor(Theme.Colors.accent)
        view.selectedTextBackgroundColor = NSColor(Theme.Colors.accent).withAlphaComponent(0.35)
        view.optionAsMetaKey = false
        view.installColors(palette)
    }

    private static let palette: [SwiftTerm.Color] = [
        color(Theme.Colors.surfaceSolid), color(Theme.Colors.danger), color(Theme.Colors.ok), color(Theme.Colors.warn),
        color(Theme.Colors.accent), color(Theme.Colors.memory), color(Theme.Colors.disk), color(Theme.Colors.textMuted),
        color(hex: 0x6E6E73), color(Theme.Colors.dangerText), color(hex: 0x5EE07D), color(Theme.Colors.warnText),
        color(Theme.Colors.netIn), color(hex: 0xDA8FFF), color(hex: 0x9BE3FF), color(Theme.Colors.textPrimary),
    ]

    private static func color(_ color: SwiftUI.Color) -> SwiftTerm.Color {
        let srgb = NSColor(color).usingColorSpace(.sRGB) ?? .white
        return SwiftTerm.Color(red: channel(srgb.redComponent), green: channel(srgb.greenComponent), blue: channel(srgb.blueComponent))
    }

    private static func color(hex: UInt32) -> SwiftTerm.Color {
        SwiftTerm.Color(red: UInt16((hex >> 16) & 0xFF) * 257, green: UInt16((hex >> 8) & 0xFF) * 257, blue: UInt16(hex & 0xFF) * 257)
    }

    private static func channel(_ component: CGFloat) -> UInt16 {
        UInt16((min(max(component, 0), 1) * 65535).rounded())
    }
}
