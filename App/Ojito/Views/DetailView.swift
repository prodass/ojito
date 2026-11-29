import SwiftUI
import OjitoCore

struct DetailView: View {
    @Environment(MonitorStore.self) private var store
    let serverID: UUID

    @State private var range: HistoryRange = .fifteenMinutes
    @State private var isTerminalOpen = false

    var body: some View {
        Group {
            if let server = store.server(serverID) {
                TerminalSplit(server: server, pool: store.terminalPool, isOpen: $isTerminalOpen) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Metrics.sectionGap) {
                            DetailHeader(server: server, isTerminalOpen: $isTerminalOpen)
                            HStack(spacing: 12) {
                                SegmentedRange(selection: $range)
                                Spacer(minLength: 12)
                                DetailLiveIndicator(serverID: serverID)
                            }
                            .staggeredAppearance(index: 3)
                            DetailCharts(serverID: serverID, range: range)
                                .staggeredAppearance(index: 5)
                            DetailBottomSections(server: server)
                                .staggeredAppearance(index: 7)
                        }
                        .padding(Theme.Metrics.windowPadding)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                }
                .navigationTitle(server.name)
            } else {
                EmptyState(title: "Servidor no encontrado", systemImage: "questionmark.circle", message: "Puede que lo hayan quitado de la lista.")
            }
        }
        .environment(\.locale, Format.locale)
        .background { TerminalShortcut(isOpen: $isTerminalOpen) }
        .onChange(of: serverID) { isTerminalOpen = false }
        .onAppear { store.focusedServerID = serverID }
        .onDisappear { if store.focusedServerID == serverID { store.focusedServerID = nil } }
    }
}

private struct DetailLiveIndicator: View {
    let serverID: UUID
    @Environment(MonitorStore.self) private var store

    var body: some View {
        LiveIndicator(lastUpdate: store.live(serverID).lastUpdate, interval: store.fastInterval, style: .cadence)
    }
}

private struct DetailBottomSections: View {
    let server: ServerConfig
    @Environment(MonitorStore.self) private var store

    var body: some View {
        let snapshot = store.live(server.id).snapshot
        VStack(spacing: Theme.Metrics.cardGap) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Metrics.cardGap) {
                    containers(snapshot).frame(minWidth: 600)
                    services(snapshot).frame(minWidth: 280, maxWidth: 360)
                }
                VStack(spacing: Theme.Metrics.cardGap) {
                    containers(snapshot)
                    services(snapshot)
                }
            }
            ProcessesSection(processes: snapshot?.processes)
            TrafficSection(server: server, traffic: snapshot?.traffic, now: snapshot?.timestamp ?? .now)
        }
    }

    private func containers(_ snapshot: MetricsSnapshot?) -> some View {
        ContainersSection(
            server: server, containers: snapshot?.containers, dockerTimedOut: snapshot?.dockerTimedOut ?? false, actions: store.actions, logs: store.logs,
            onVisibleChange: { store.setVisibleContainers($0, on: server.id) },
            onInspect: { store.setInspectedContainer($0, on: server.id) })
    }

    private func services(_ snapshot: MetricsSnapshot?) -> some View {
        ServicesSection(server: server, services: snapshot?.services ?? [], disks: snapshot?.disks ?? [], actions: store.actions, logs: store.logs)
    }
}

#Preview {
    NavigationStack {
        DetailView(serverID: PreviewData.server.id)
    }
    .environment(MonitorStore.bootstrap())
    .preferredColorScheme(.dark)
    .frame(width: 1180, height: 900)
    .background(AmbientBackground(mood: .calm))
}
