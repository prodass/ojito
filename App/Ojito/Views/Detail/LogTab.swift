import AppKit
import SwiftUI
import OjitoCore

struct LogTab: View {
    let facts: DetailFacts

    @Environment(MonitorStore.self) private var store

    var body: some View {
        let snapshot = facts.snapshot
        DetailPage {
            EventsCard(events: facts.events)
            ConnectionLogCard(server: facts.server, journal: store.journal)
            LiveLogsCard(server: facts.server, containers: snapshot?.containers ?? [], services: snapshot?.services ?? [], logs: store.logs)
        }
    }
}

private struct EventsCard: View {
    let events: [PrototypeEvent]

    var body: some View {
        let open = events.count { $0.isOpen }
        DetailCard(title: "Eventos") {
            Text(open == 0 ? "Ninguna alerta abierta" : open == 1 ? "1 alerta abierta" : "\(open) alertas abiertas")
                .font(Theme.Fonts.caption)
                .foregroundStyle(open == 0 ? Theme.Colors.textSecondary : Theme.Colors.dangerText)
        } content: {
            EventList(events: events, showsDetail: true)
        }
    }
}

private struct LiveLogsCard: View {
    let server: ServerConfig
    let containers: [ContainerInfo]
    let services: [ServiceInfo]
    let logs: any LogStreaming

    @State private var choice: LogSource?

    private static let height: CGFloat = 360

    var body: some View {
        let sources = containers.map { LogSource.container($0.name) } + services.map { LogSource.service($0.name) }
        let source = choice.flatMap { sources.contains($0) ? $0 : nil } ?? sources.first
        DetailCard(title: "Logs en vivo") {
            if let source {
                Picker("Origen", selection: Binding(get: { source }, set: { choice = $0 })) {
                    if !containers.isEmpty {
                        Section("Contenedores") {
                            ForEach(containers) { Text($0.name).tag(LogSource.container($0.name)) }
                        }
                    }
                    if !services.isEmpty {
                        Section("Servicios") {
                            ForEach(services) { Text($0.name).tag(LogSource.service($0.name)) }
                        }
                    }
                }
                .labelsHidden()
                .fixedSize()
                .help("Elegir de qué contenedor o servicio ver los logs")
            }
        } content: {
            if let source {
                LiveLogsView(source: source, server: server, logs: logs)
                    .id(source)
                    .frame(height: Self.height)
            } else {
                Label("Sin contenedores ni servicios de los que leer logs.", systemImage: "tray")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}

private struct ConnectionLogCard: View {
    let server: ServerConfig
    let journal: ConnectionJournal?

    @State private var events: [ConnectionEvent] = []

    private static let refreshInterval: Duration = .seconds(2)
    private static let height: CGFloat = 220

    var body: some View {
        DetailCard(title: "Conexión") {
            if let fileURL = journal?.fileURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                } label: {
                    Label("Mostrar en Finder", systemImage: "folder")
                }
                .buttonStyle(RowActionButtonStyle())
                .help("Abre el archivo con el historial completo de todos los servidores")
            }
        } content: {
            content
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .task(id: server.id) {
            guard let journal else { return }
            while !Task.isCancelled {
                let latest = await journal.events(for: server.id)
                if latest != events { events = latest }
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if journal == nil {
            message("En modo demo no hay registro de conexión: se llena con tus servidores reales.", systemImage: "sparkles")
        } else if events.isEmpty {
            message("Todavía no hubo intentos de conexión con \(server.name) desde que abriste Ojito.", systemImage: "list.bullet.rectangle")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(events.reversed()) { event in
                        ConnectionEventRow(event: event)
                    }
                }
            }
            .frame(height: Self.height)
        }
    }

    private func message(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.vertical, 8)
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

#Preview {
    let store = MonitorStore.bootstrap()
    LogTab(facts: DetailFacts.make(server: PreviewData.server, store: store))
        .environment(store)
        .environment(\.locale, Format.locale)
        .frame(width: 1000, height: 760)
        .background(AmbientBackground(mood: .calm))
}
