import AppKit
import SwiftUI

extension View {
    func reportsWindowVisibility(_ onChange: @escaping (Bool) -> Void) -> some View {
        background(WindowVisibilityProbe(onChange: onChange))
    }
}

private struct WindowVisibilityProbe: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ProbeView, context: Context) {
        view.onChange = onChange
    }

    static func dismantleNSView(_ view: ProbeView, coordinator: ()) {
        view.stopObserving()
        view.report(false)
    }

    final class ProbeView: NSView {
        var onChange: (Bool) -> Void = { _ in }
        private var tokens: [NotificationCenter.ObservationToken] = []
        private var lastReported: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let window else {
                report(false)
                return
            }
            let center = NotificationCenter.default
            tokens = [
                center.addObserver(of: window, for: .didChangeOcclusionState) { [weak self] message in
                    self?.report(message.window.occlusionState.contains(.visible))
                },
                center.addObserver(of: window, for: .willClose) { [weak self] _ in
                    self?.report(false)
                },
            ]
            report(window.occlusionState.contains(.visible))
        }

        func stopObserving() {
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
        }

        func report(_ isVisible: Bool) {
            guard lastReported != isVisible else { return }
            lastReported = isVisible
            onChange(isVisible)
        }
    }
}
