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
            HStack {
                Text("Logs de \(container.name)")
                    .font(Theme.Fonts.cardTitle)
                Text("· \(server.name)")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                Button("Cerrar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.Colors.bgCard, in: RoundedRectangle(cornerRadius: Theme.Metrics.buttonRadius))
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            ContentUnavailableView("No se pudieron leer los logs", systemImage: "exclamationmark.triangle", description: Text(message))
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
