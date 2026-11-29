import SwiftUI
import OjitoCore

struct DetailView: View {
    @Environment(MonitorStore.self) private var store
    let serverID: UUID
    let initialTab: DetailTab

    @State private var model: DetailModel?
    @State private var tab: DetailTab
    @State private var range: HistoryRange = .fifteenMinutes
    @State private var isTerminalOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(serverID: UUID, initialTab: DetailTab = .summary) {
        self.serverID = serverID
        self.initialTab = initialTab
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        Group {
            if let facts = model?.facts {
                TerminalSplit(server: facts.server, sessions: store.terminals, isOpen: $isTerminalOpen) {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
                            DetailHeader(facts: facts, lastUpdate: store.live(facts.server.id).lastUpdate, interval: store.fastInterval) {
                                open(.summary)
                            }
                            DetailTabBar(selection: $tab, problems: facts.problemTabs)
                        }
                        .contentColumn()
                        .padding(.top, Theme.Spacing.column)
                        .padding(.bottom, Theme.Spacing.group)
                        DetailTabContent(facts: facts, tab: tab, range: $range, open: open)
                            .id(tab)
                            .transition(.opacity)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .navigationTitle(facts.server.name)
                .toolbar {
                    DetailToolbar(server: facts.server, actions: store.actions, isRefreshing: store.isRefreshing(facts.server.id),
                                  refresh: { store.refresh(facts.server.id) }, isTerminalOpen: $isTerminalOpen)
                }
            } else if model?.serverID == serverID {
                EmptyState(title: "Servidor no encontrado", systemImage: "questionmark.circle", message: "Puede que lo hayan quitado de la lista.")
            } else {
                Color.clear
            }
        }
        .environment(\.locale, Format.locale)
        .background { TerminalShortcut(isOpen: $isTerminalOpen) }
        .task(id: serverID) {
            model?.stop()
            let next = DetailModel(store: store, serverID: serverID)
            next.start()
            model = next
            declareInterest()
        }
        .onChange(of: serverID) {
            isTerminalOpen = false
            tab = initialTab
        }
        .onChange(of: tab) { declareInterest() }
        .onDisappear {
            model?.stop()
            if store.interest.focusedServerID == serverID { store.interest = store.interest.focusing(nil) }
        }
    }

    private func declareInterest() {
        store.interest = store.interest.focusing(serverID, visibleSections: tab.visibleSections)
    }

    private func open(_ next: DetailTab) {
        withAnimation(reduceMotion ? nil : Theme.Motion.emphasis) { tab = next }
    }
}

private struct DetailTabContent: View {
    let facts: DetailFacts
    let tab: DetailTab
    @Binding var range: HistoryRange
    let open: (DetailTab) -> Void

    @Environment(MonitorStore.self) private var store

    var body: some View {
        let server = facts.server
        let snapshot = facts.snapshot
        switch tab {
        case .summary:
            SummaryTab(facts: facts, range: $range, open: open)
        case .containers:
            ContainersTab(facts: facts, actions: store.actions, logs: store.logs)
        case .servicesAndDisks:
            ServicesAndDisksTab(facts: facts)
        case .processes:
            DetailPage { ProcessesSection(processes: snapshot?.processes) }
        case .traffic:
            DetailPage { TrafficSection(server: server, traffic: snapshot?.traffic, now: snapshot?.timestamp ?? .now) }
        case .log:
            LogTab(facts: facts)
        }
    }
}

private struct ServicesAndDisksTab: View {
    let facts: DetailFacts

    @Environment(MonitorStore.self) private var store
    @State private var disks: [String: [ChartPoint]] = [:]

    var body: some View {
        let server = facts.server
        let snapshot = facts.snapshot
        DetailPage {
            DetailColumns {
                StaleDimming(freshness: store.freshness(of: .services, for: server.id), captionAlignment: .top) {
                    ServicesSection(server: server, services: snapshot?.services ?? [], actions: store.actions, logs: store.logs)
                }
                DisksSection(disks: snapshot?.disks ?? [], history: disks, threshold: facts.thresholds.diskPercent)
            }
        }
        .task(id: snapshot?.sectionDates[.disk]) {
            let next = await DiskSeries.load(store, serverID: server.id)
            if next != disks { disks = next }
        }
    }
}

#Preview {
    NavigationStack {
        DetailView(serverID: PreviewData.server.id)
    }
    .environment(MonitorStore.bootstrap())
    .preferredColorScheme(.dark)
    .frame(width: 1070, height: 748)
    .background(AmbientBackground(mood: .attention))
}
