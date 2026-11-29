import SwiftUI

struct EmptyState: View {
    let title: String
    let message: String
    private let artwork: Artwork
    private let action: EmptyStateAction?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    init(title: String, systemImage: String, message: String, tint: Color = Theme.Colors.textSecondary) {
        self.title = title
        self.message = message
        self.artwork = .symbol(systemImage, tint)
        self.action = nil
    }

    init(title: String, message: String, mascot: MascotExpression, action: EmptyStateAction? = nil) {
        self.title = title
        self.message = message
        self.artwork = .mascot(mascot)
        self.action = action
    }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 14) {
                artworkView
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
            .accessibilityElement(children: .combine)
            if let action {
                Button(action: action.perform) {
                    Label(action.title, systemImage: action.systemImage)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }

    @ViewBuilder
    private var artworkView: some View {
        switch artwork {
        case let .symbol(systemImage, tint):
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .light))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .symbolEffect(.breathe, isActive: isVisible && !reduceMotion)
                .frame(width: 88, height: 88)
                .glassPanel(radius: 44)
        case let .mascot(expression):
            OjitoMascot(expression: expression, size: 112)
        }
    }
}

struct EmptyStateAction {
    let title: String
    let systemImage: String
    let perform: () -> Void
}

private enum Artwork {
    case symbol(String, Color)
    case mascot(MascotExpression)
}

#Preview("Símbolo") {
    EmptyState(title: "Sin alertas", systemImage: "checkmark.seal", message: "Todos los servidores están en línea.", tint: Theme.Colors.ok)
        .frame(width: 600, height: 400)
        .background(AmbientBackground(mood: .calm))
}

#Preview("Personaje") {
    EmptyState(
        title: "Todavía no estoy mirando nada",
        message: "Agregá un servidor y te aviso si algo se pone feo.",
        mascot: .calma,
        action: EmptyStateAction(title: "Agregar servidor", systemImage: "plus") {})
        .frame(width: 600, height: 400)
        .background(AmbientBackground(mood: .neutral))
}
