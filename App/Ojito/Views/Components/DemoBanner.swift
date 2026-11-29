import SwiftUI

struct DemoBanner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SettingsLink {
            Label("Modo demo · Agregá tu primer servidor", systemImage: "sparkles")
                .font(Theme.Fonts.bodyMedium)
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .glassEffect(.regular.tint(Theme.Colors.accent.opacity(0.35)).interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
        .accessibilityHint("Abre las preferencias para agregar un servidor")
    }
}
