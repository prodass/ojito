import SwiftUI
import OjitoCore

struct ConfirmedActionButton: View {
    enum Appearance {
        case glass
        case row
    }

    let title: String
    let systemImage: String
    let confirmation: String
    let confirmLabel: String
    var isDestructive = false
    var appearance: Appearance = .row
    let perform: @MainActor () async throws -> Void

    @State private var isConfirming = false
    @State private var isRunning = false
    @State private var completions = 0
    @State private var failure: String?

    var body: some View {
        styledButton
            .disabled(isRunning)
            .confirmationDialog(confirmation, isPresented: $isConfirming, titleVisibility: .visible) {
                Button(confirmLabel, role: isDestructive ? .destructive : nil, action: run)
                Button("Cancelar", role: .cancel) {}
            }
            .alert("No se pudo completar la acción", isPresented: isShowingFailure, presenting: failure) { _ in
                Button("Aceptar", role: .cancel) {}
            } message: { message in
                Text(message)
            }
            .sensoryFeedback(.success, trigger: completions)
    }

    @ViewBuilder
    private var styledButton: some View {
        let button = Button {
            isConfirming = true
        } label: {
            ActionLabel(title: title, systemImage: systemImage, isRunning: isRunning, completions: completions)
        }
        switch appearance {
        case .glass:
            button
                .buttonStyle(.glass)
                .tint(isDestructive ? Theme.Colors.danger : nil)
        case .row:
            button.buttonStyle(RowActionButtonStyle())
        }
    }

    private var isShowingFailure: Binding<Bool> {
        Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    }

    private func run() {
        isRunning = true
        Task {
            do {
                try await perform()
                completions += 1
            } catch {
                failure = ActionFailure.message(for: error)
            }
            isRunning = false
        }
    }
}

struct ActionLabel: View {
    let title: String
    let systemImage: String
    let isRunning: Bool
    let completions: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .symbolEffect(.rotate, isActive: isRunning && !reduceMotion)
                .symbolEffect(.bounce, value: completions)
                .animation(Theme.Motion.emphasis, value: completions)
        }
    }
}

struct RowActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowActionBody(configuration: configuration)
    }
}

private struct RowActionBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .labelStyle(RowActionLabelStyle())
            .font(Theme.Fonts.rowAction)
            .foregroundStyle(Theme.Colors.textPrimary.opacity(isEnabled ? 1 : 0.5))
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(fill, in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.Colors.hairline, lineWidth: 1) }
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
            .animation(Theme.Motion.tap, value: configuration.isPressed)
            .animation(Theme.Motion.tap, value: isHovered)
    }

    private var fill: Color {
        if configuration.isPressed { return Theme.Colors.controlRaised }
        return isHovered && isEnabled ? Theme.Colors.surfaceHover : Theme.Colors.surface
    }
}

private struct RowActionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

enum ActionFailure {
    static func message(for error: Error) -> String {
        guard let error = error as? ActionError else { return error.localizedDescription }
        return switch error {
        case .notConnected: "No hay conexión con el servidor."
        case .timeout: "El servidor no respondió a tiempo."
        case let .commandFailed(exitCode, stderr): "El comando falló (código \(exitCode)). \(stderr)"
        case let .permissionDenied(detail): "Permiso denegado: \(detail)"
        case let .unsupported(detail): "No soportado: \(detail)"
        case let .hostKeyChanged(host, expected, actual): "La llave de \(host) cambió (esperada \(expected), recibida \(actual)). Verificá el servidor antes de volver a confiar en él."
        }
    }
}

#Preview {
    HStack(spacing: 8) {
        ConfirmedActionButton(title: "Reiniciar", systemImage: "arrow.clockwise", confirmation: "¿Reiniciar worker en web-prod-01?", confirmLabel: "Reiniciar") {
            try await Task.sleep(for: .seconds(1))
        }
        ConfirmedActionButton(title: "Reboot", systemImage: "arrow.clockwise", confirmation: "¿Reiniciar web-prod-01?", confirmLabel: "Reboot", isDestructive: true, appearance: .glass) {
            try await Task.sleep(for: .seconds(1))
        }
    }
    .padding(24)
    .background(Theme.Colors.canvas)
}
