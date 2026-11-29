import SwiftUI
import OjitoCore

struct ServerGrid: View {
    let filter: ServerFilter
    let query: String
    let onSelect: (UUID) -> Void

    @Environment(MonitorStore.self) private var store
    @Environment(\.openSettings) private var openSettings

    private static let columns = [GridItem(.adaptive(minimum: Theme.Metrics.gridMinimum), spacing: Theme.Metrics.cardGap, alignment: .top)]

    var body: some View {
        let servers = visibleServers
        if servers.isEmpty {
            emptyState
        } else {
            LazyVGrid(columns: Self.columns, spacing: Theme.Metrics.cardGap) {
                ForEach(Array(servers.enumerated()), id: \.element.id) { index, server in
                    Button {
                        onSelect(server.id)
                    } label: {
                        LiveServerCard(server: server, state: store.live(server.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre el detalle del servidor")
                    .staggeredAppearance(index: index)
                    .id(server.id)
                }
            }
            .scrollTargetLayout()
        }
    }

    private var visibleServers: [ServerConfig] {
        store.servers.filter { server in
            filter.includes(server, status: store.live(server.id).status) && ServerFilter.matches(server, query: query)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if store.servers.isEmpty {
            EmptyState(
                title: "Todavía no estoy mirando nada",
                message: "Agregá un servidor y te aviso si algo se pone feo.",
                mascot: .calma,
                action: EmptyStateAction(title: "Agregar servidor", systemImage: "plus") { openSettings() })
        } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            EmptyState(title: "Sin resultados", systemImage: "magnifyingglass", message: "Ningún servidor coincide con «\(query)».")
        } else if filter == .alerts {
            EmptyState(title: "Sin alertas", systemImage: "checkmark.seal", message: "Todos los servidores están en línea.", tint: Theme.Colors.ok)
        } else {
            EmptyState(title: "Sin servidores", systemImage: "server.rack", message: "No hay servidores para este filtro.")
        }
    }
}

private struct LiveServerCard: View {
    let server: ServerConfig
    let state: ServerLiveState

    @Environment(MonitorStore.self) private var store

    private static let sparklinePoints = 60

    var body: some View {
        ServerCard(
            server: server,
            status: state.status,
            snapshot: state.snapshot,
            sparkline: state.cpuSeries(range: .fifteenMinutes, maxPoints: Self.sparklinePoints).map(\.value),
            freshness: store.freshness(of: .core, for: server.id))
            .equatable()
    }
}

#Preview {
    NavigationStack {
        ScrollView {
            ServerGrid(filter: .all, query: "", onSelect: { _ in })
                .padding(24)
        }
    }
    .environment(MonitorStore.bootstrap())
    .environment(\.locale, Format.locale)
    .frame(width: 900, height: 700)
    .background(AmbientBackground(mood: .calm))
}
