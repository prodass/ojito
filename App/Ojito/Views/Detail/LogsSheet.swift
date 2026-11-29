import SwiftUI
import OjitoCore

struct LogsSheet: View {
    let container: ContainerInfo
    let server: ServerConfig
    let actions: any ServerActions

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.loading

    private static let lines = 200

    private enum Phase {
        case loading
        case loaded(String)
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "text.alignleft")
                    .foregroundStyle(Theme.Colors.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Logs de \(container.name)")
                        .font(Theme.Fonts.cardTitle)
                    Text(server.name)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer()
                Button("Cerrar") { dismiss() }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.Colors.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.Colors.hairline, lineWidth: 1) }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 420)
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Cargando logs…")
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .shimmer(isActive: true)
        case let .loaded(text):
            ScrollView {
                Text(text.isEmpty ? "Sin salida." : text)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .defaultScrollAnchor(.bottom)
        case let .failed(message):
            EmptyState(title: "No se pudieron leer los logs", systemImage: "exclamationmark.triangle", message: message, tint: Theme.Colors.warn)
        }
    }

    private func load() async {
        do {
            phase = .loaded(try await actions.containerLogs(container.name, lines: Self.lines, on: server))
        } catch {
            phase = .failed(ActionFailure.message(for: error))
        }
    }
}

#Preview {
    LogsSheet(container: PreviewData.snapshot.containers![0], server: PreviewData.server, actions: MockMetricsSource())
}
