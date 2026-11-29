import SwiftUI
import OjitoCore

struct ContainersOverview: View {
    let onSelect: (UUID) -> Void

    @Environment(MonitorStore.self) private var store
    @State private var sort = ContainerSort.cpu
    @State private var onlyProblems = false
    @State private var trends = ContainerTrends()

    var body: some View {
        let servers = store.servers
        let entries = servers.flatMap(entries)
        let withoutDocker = servers.filter { server in
            store.live(server.id).snapshot.map { $0.containers == nil } ?? false
        }
        DetailPage {
            OverviewHeader(title: "Contenedores")
            if !entries.isEmpty {
                ContainersOverviewKPIs(entries: entries, servers: Set(entries.map(\.server.id)).count)
            }
            DetailCard(title: "Contenedores de todos los servidores") {
                if !entries.isEmpty {
                    ContainerListControls(sort: $sort, onlyProblems: $onlyProblems)
                }
            } content: {
                if entries.isEmpty {
                    ContainerNote(text: servers.isEmpty ? "Agregá un servidor para ver sus contenedores." : "Ningún servidor informó contenedores todavía.",
                                  systemImage: "shippingbox")
                } else {
                    ContainerTable(entries: sort.ordered(entries, onlyProblems: onlyProblems), scope: .allServers, actions: store.actions) {
                        onSelect($0.server.id)
                    }
                }
                if !withoutDocker.isEmpty {
                    Text("Sin datos de Docker: \(withoutDocker.map(\.name).formatted(.list(type: .and)))")
                        .font(Theme.Fonts.small)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
        }
        .navigationTitle("Contenedores")
        .task(id: statsDates(servers)) {
            let next = await trends.refreshed(store, dates: statsDates(servers))
            if !Task.isCancelled, next != trends { trends = next }
        }
        .onAppear(perform: releaseFocus)
    }

    private func entries(for server: ServerConfig) -> [ContainerTableEntry] {
        let live = store.live(server.id)
        guard let snapshot = live.snapshot, let containers = snapshot.containers else { return [] }
        let since = snapshot.timestamp - DetailFacts.recentRestartWindow
        let serverTrends = trends.byServer[server.id] ?? [:]
        return containers.map {
            ContainerTableEntry(server: server, container: $0, trend: serverTrends[$0.id],
                                recentRestarts: live.events.restarts(of: $0.name, since: since),
                                memoryTotal: snapshot.memory.totalBytes, cores: snapshot.cpuCores, observedAt: snapshot.timestamp)
        }
    }

    private func statsDates(_ servers: [ServerConfig]) -> [UUID: Date] {
        servers.reduce(into: [:]) { dates, server in
            dates[server.id] = store.live(server.id).snapshot?.sectionDates[.stats]
        }
    }

    private func releaseFocus() {
        guard store.interest.focusedServerID != nil else { return }
        store.interest = store.interest.focusing(nil)
    }
}

private struct ContainerTrends: Equatable {
    private(set) var byServer: [UUID: [String: ContainerTrend]] = [:]
    private var loaded: [UUID: Date] = [:]

    @MainActor
    func refreshed(_ store: MonitorStore, dates: [UUID: Date]) async -> ContainerTrends {
        var next = ContainerTrends(byServer: byServer.filter { dates[$0.key] != nil }, loaded: loaded.filter { dates[$0.key] != nil })
        for (id, date) in dates where loaded[id] != date {
            next.byServer[id] = await ContainerTrend.load(store, serverID: id)
            next.loaded[id] = date
        }
        return next
    }
}

private struct ContainersOverviewKPIs: View {
    let entries: [ContainerTableEntry]
    let servers: Int

    private static let columns = [GridItem(.adaptive(minimum: 140), spacing: Theme.Spacing.group, alignment: .top)]

    var body: some View {
        let containers = entries.map(\.container)
        let running = containers.count { $0.state == .running }
        let unhealthy = containers.count { $0.health == .unhealthy }
        let restarting = containers.count { $0.state == .restarting }
        let recent = entries.map(\.recentRestarts).reduce(0, +)
        LazyVGrid(columns: Self.columns, spacing: Theme.Spacing.group) {
            StatTile(label: "Corriendo", value: "\(running)", caption: "de \(containers.count)", state: running == containers.count ? nil : Theme.Colors.warn)
            StatTile(label: "Unhealthy", value: "\(unhealthy)", caption: "health check", state: unhealthy == 0 ? nil : Theme.Colors.danger)
            StatTile(label: "Reiniciándose", value: "\(restarting)", caption: "ahora", state: restarting == 0 ? nil : Theme.Colors.danger)
            StatTile(label: "Reinicios", value: "\(recent)", caption: "última hora", state: recent == 0 ? nil : Theme.Colors.warn)
            StatTile(label: "Servidores", value: "\(servers)", caption: "con Docker", state: nil)
        }
    }
}

#Preview {
    NavigationStack {
        ContainersOverview { _ in }
    }
    .environment(MonitorStore.bootstrap())
    .preferredColorScheme(.dark)
    .frame(width: 1180, height: 820)
}
