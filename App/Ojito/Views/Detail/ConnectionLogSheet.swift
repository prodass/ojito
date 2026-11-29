import AppKit
import SwiftUI
import OjitoCore

struct ConnectionLogSheet: View {
    let server: ServerConfig
    let journal: ConnectionJournal

    @Environment(\.dismiss) private var dismiss
    @State private var events: [ConnectionEvent] = []

    private static let refreshInterval: Duration = .seconds(2)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if events.isEmpty {
                EmptyState(title: "Sin eventos", systemImage: "list.bullet.rectangle", message: "Todavía no hubo intentos de conexión con \(server.name) desde que abriste Ojito.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(events.reversed()) { event in
                    ConnectionEventRow(event: event)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 420)
        .environment(\.locale, Format.locale)
        .task(id: server.id) {
            while !Task.isCancelled {
                let latest = await journal.events(for: server.id)
                if latest != events { events = latest }
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "list.bullet.rectangle.fill")
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Registro de conexión")
                    .font(Theme.Fonts.cardTitle)
                Text("\(server.name) · últimos \(events.count) eventos")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            if let fileURL = journal.fileURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                } label: {
                    Label("Mostrar en Finder", systemImage: "folder")
                }
                .buttonStyle(.glass)
                .help("Abre el archivo con el historial completo de todos los servidores")
            }
            Button("Cerrar") { dismiss() }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
        }
    }
}

private struct ConnectionEventRow: View {
    let event: ConnectionEvent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(event.date.formatted(date: .abbreviated, time: .standard))
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(event.kind.text)
                .foregroundStyle(Theme.Colors.textPrimary)
                .textSelection(.enabled)
        }
        .font(Theme.Fonts.body)
    }

    private var symbol: String {
        switch event.kind {
        case .connecting: "arrow.triangle.2.circlepath"
        case .connected: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .closed: "minus.circle"
        }
    }

    private var tint: Color {
        switch event.kind {
        case .connecting: Theme.Colors.textSecondary
        case .connected: Theme.Colors.ok
        case .failed: Theme.Colors.danger
        case .closed: Theme.Colors.warn
        }
    }
}
