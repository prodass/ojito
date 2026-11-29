import SwiftUI
import OjitoCore

struct DashboardView: View {
    @State private var filter: ServerFilter? = .all
    @State private var query = ""
    @State private var path: [UUID] = []

    var body: some View {
        NavigationSplitView {
            DashboardSidebar(selection: $filter)
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            NavigationStack(path: $path) {
                content
                    .navigationDestination(for: UUID.self) { id in
                        DetailView(serverID: id)
                    }
            }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Buscar servidor…")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SettingsLink {
                    Label("Agregar servidor", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.glassProminent)
                .help("Agregar un servidor en Preferencias")
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .environment(\.locale, Format.locale)
        .onChange(of: filter) { path.removeAll() }
    }

    @ViewBuilder
    private var content: some View {
        switch filter ?? .all {
        case .containers:
            ContentUnavailableView("Contenedores", systemImage: "shippingbox", description: Text("Próximamente: los contenedores de todos los servidores en un solo lugar."))
                .navigationTitle("Contenedores")
        case .sshKeys:
            ContentUnavailableView("Llaves SSH", systemImage: "key", description: Text("Próximamente: gestión de llaves SSH."))
                .navigationTitle("Llaves SSH")
        case let selected:
            ServerOverview(filter: selected, query: query)
        }
    }
}

private struct ServerOverview: View {
    let filter: ServerFilter
    let query: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metrics.sectionGap) {
                SummaryRow()
                OverviewHeader(title: filter.title)
                ServerGrid(filter: filter, query: query)
            }
            .padding(Theme.Metrics.windowPadding)
        }
        .background(Theme.Colors.bgWindow)
        .navigationTitle("Servidores")
    }
}

private struct OverviewHeader: View {
    let title: String

    @Environment(MonitorStore.self) private var store

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            LiveIndicator(lastUpdate: store.latestUpdate, interval: store.slowInterval)
        }
    }
}

#Preview {
    DashboardView()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
        .frame(width: 1180, height: 820)
}
