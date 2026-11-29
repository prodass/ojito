import SwiftUI

struct EmptyState: View {
    let title: String
    let systemImage: String
    let message: String
    var tint: Color = Theme.Colors.textSecondary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .light))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .symbolEffect(.breathe, isActive: isVisible && !reduceMotion)
                .frame(width: 88, height: 88)
                .glassPanel(radius: 44)
            VStack(spacing: 6) {
                Text(title)
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(message)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    EmptyState(title: "Sin alertas", systemImage: "checkmark.seal", message: "Todos los servidores están en línea.", tint: Theme.Colors.ok)
        .frame(width: 600, height: 400)
        .background(AmbientBackground(mood: .calm))
}
