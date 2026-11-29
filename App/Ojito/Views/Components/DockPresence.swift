import AppKit
import SwiftUI

extension View {
    func showsAppInDock() -> some View {
        background(DockPresenceProbe())
    }
}

@MainActor
private enum DockPresence {
    private static var openWindows: Set<ObjectIdentifier> = []

    static func set(_ window: NSWindow, isOpen: Bool) {
        let id = ObjectIdentifier(window)
        let changed = isOpen ? openWindows.insert(id).inserted : openWindows.remove(id) != nil
        guard changed else { return }
        NSApp.setActivationPolicy(openWindows.isEmpty ? .accessory : .regular)
    }
}

private struct DockPresenceProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> ProbeView { ProbeView() }

    func updateNSView(_ view: ProbeView, context: Context) {}

    static func dismantleNSView(_ view: ProbeView, coordinator: ()) {
        view.detach()
    }

    final class ProbeView: NSView {
        private var tokens: [NotificationCenter.ObservationToken] = []
        private weak var tracked: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard let window else { return }
            tracked = window
            let center = NotificationCenter.default
            tokens = [
                center.addObserver(of: window, for: .willClose) { message in
                    DockPresence.set(message.window, isOpen: false)
                },
                center.addObserver(of: window, for: .didBecomeKey) { message in
                    DockPresence.set(message.window, isOpen: true)
                },
            ]
            DockPresence.set(window, isOpen: true)
        }

        func detach() {
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            if let tracked { DockPresence.set(tracked, isOpen: false) }
            tracked = nil
        }
    }
}
