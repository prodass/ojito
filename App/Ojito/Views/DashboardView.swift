import SwiftUI
import OjitoCore

struct DashboardView: View {
    @State private var filter: ServerFilter? = .all
    @State private var query = ""
    @State private var selection: UUID?
    @State private var selectionTab = DetailTab.summary
    @State private var scrollPosition = ScrollPosition(idType: UUID.self)
    @Namespace private var hero
    @Environment(MonitorStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView {
            DashboardSidebar(selection: $filter)
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            ZStack {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                StoreAmbientBackground()
                    .backgroundExtensionEffect()
            }
            .environment(\.heroNamespace, reduceMotion ? nil : hero)
        }
        .toolbar {
            if selection != nil {
                ToolbarItem(placement: .navigation) {
                    Button(action: closeDetail) {
                        Label("Volver", systemImage: "chevron.backward")
                    }
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Volver a los servidores")
                }
            }
            if selection == nil {
                ToolbarItem(placement: .primaryAction) {
                    RefreshButton(isRefreshing: store.isRefreshingAny, help: "Actualizar todos los servidores", action: store.refreshAll)
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) {
                    SettingsLink {
                        Label("Agregar servidor", systemImage: "plus")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.glassProminent)
                    .help("Agregar un servidor en Preferencias")
                }
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .environment(\.locale, Format.locale)
        .agentApprovals()
        .onChange(of: filter) {
            guard selection != nil else { return }
            withAnimation(transitionAnimation) { selection = nil }
        }
        .onChange(of: MenuBarNavigation.shared.pendingServerID, initial: true) {
            openPendingDetail()
        }
    }

    @ViewBuilder
    private var content: some View {
        if let selection {
            DetailView(serverID: selection, initialTab: selectionTab)
                .id(selection)
                .transition(.opacity)
                .onExitCommand(perform: closeDetail)
        } else {
            switch filter ?? .all {
            case .containers:
                ContainersOverview { openDetail($0, tab: .containers) }
                    .transition(.opacity)
            case let selected:
                ServerOverview(filter: selected, query: query, scrollPosition: $scrollPosition, onSelect: openDetail)
                    .searchable(text: $query, placement: .toolbar, prompt: "Buscar servidor…")
                    .transition(.opacity)
            }
        }
    }

    private var transitionAnimation: Animation {
        reduceMotion ? Theme.Motion.layout : Theme.Motion.hero
    }

    private func openDetail(_ id: UUID) {
        openDetail(id, tab: .summary)
    }

    private func openDetail(_ id: UUID, tab: DetailTab) {
        selectionTab = tab
        withAnimation(transitionAnimation) { selection = id }
    }

    private func openPendingDetail() {
        guard let id = MenuBarNavigation.shared.consume(), store.server(id) != nil else { return }
        openDetail(id)
    }

    private func closeDetail() {
        guard let current = selection else { return }
        if filter != .containers { scrollPosition.scrollTo(id: current, anchor: .center) }
        withAnimation(transitionAnimation) { selection = nil }
    }
}

private struct ServerOverview: View {
    let filter: ServerFilter
    let query: String
    @Binding var scrollPosition: ScrollPosition
    let onSelect: (UUID) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metrics.sectionGap) {
                OverviewHeader(title: filter.title)
                SummaryRow()
                ServerGrid(filter: filter, query: query, onSelect: onSelect)
            }
            .padding(Theme.Metrics.windowPadding)
        }
        .scrollPosition($scrollPosition, anchor: .center)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Servidores")
    }
}

struct OverviewHeader: View {
    let title: String

    @Environment(MonitorStore.self) private var store

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Panorama")
                    .overlineStyle()
                Text(title)
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            LiveIndicator(lastUpdate: store.latestUpdate, interval: store.slowInterval)
        }
        .animation(Theme.Motion.state, value: title)
    }
}

#Preview {
    DashboardView()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
        .frame(width: 1180, height: 820)
}
