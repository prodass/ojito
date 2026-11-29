import SwiftUI
import OjitoCore

struct ServerGrid: View {
    let filter: ServerFilter
    let query: String
    let onSelect: (UUID) -> Void

    @Environment(MonitorStore.self) private var store

    private static let sparklinePoints = 60
    private static let columns = [GridItem(.adaptive(minimum: Theme.Metrics.gridMinimum), spacing: Theme.Metrics.cardGap, alignment: .top)]

    var body: some View {
        let items = visibleItems
        if items.isEmpty {
            emptyState
        } else {
            LazyVGrid(columns: Self.columns, spacing: Theme.Metrics.cardGap) {
                ForEach(Array(items.enumerated()), id: \.element.server.id) { index, item in
                    Button {
                        onSelect(item.server.id)
                    } label: {
                        ServerCard(server: item.server, status: item.status, snapshot: item.snapshot, sparkline: item.sparkline)
                            .equatable()
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre el detalle del servidor")
                    .staggeredAppearance(index: index)
                    .id(item.server.id)
                }
            }
            .scrollTargetLayout()
        }
    }

    private struct Item {
        let server: ServerConfig
        let status: ServerStatus
        let snapshot: MetricsSnapshot?
        let sparkline: [Double]
    }

    private var visibleItems: [Item] {
        store.servers.compactMap { server in
            let status = store.status(of: server.id)
            guard filter.includes(server, status: status), ServerFilter.matches(server, query: query) else { return nil }
            let sparkline = store.cpuSeries(for: server.id, range: .fifteenMinutes, maxPoints: Self.sparklinePoints).map(\.value)
            return Item(server: server, status: status, snapshot: store.snapshots[server.id], sparkline: sparkline)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            EmptyState(title: "Sin resultados", systemImage: "magnifyingglass", message: "Ningún servidor coincide con «\(query)».")
        } else if filter == .alerts {
            EmptyState(title: "Sin alertas", systemImage: "checkmark.seal", message: "Todos los servidores están en línea.", tint: Theme.Colors.ok)
        } else {
            EmptyState(title: "Sin servidores", systemImage: "server.rack", message: "No hay servidores para este filtro.")
        }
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
