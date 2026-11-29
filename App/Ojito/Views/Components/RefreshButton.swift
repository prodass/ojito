import SwiftUI

struct RefreshButton: View {
    let isRefreshing: Bool
    var help = "Actualizar ahora"
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            guard !isRefreshing else { return }
            action()
        } label: {
            Label("Actualizar ahora", systemImage: "arrow.clockwise")
                .symbolEffect(.rotate, options: .repeat(.continuous), isActive: isRefreshing && !reduceMotion)
        }
        .keyboardShortcut("r", modifiers: .command)
        .disabled(isRefreshing)
        .help(isRefreshing ? "Actualizando…" : help)
        .accessibilityValue(isRefreshing ? "Actualizando" : "")
    }
}

#Preview {
    HStack(spacing: 24) {
        RefreshButton(isRefreshing: false) {}
        RefreshButton(isRefreshing: true) {}
    }
    .padding(24)
}
