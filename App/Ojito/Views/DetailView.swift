import SwiftUI
import OjitoCore

struct DetailView: View {
    @Environment(MonitorStore.self) private var store
    let serverID: UUID

    @State private var range: HistoryRange = .fifteenMinutes

    var body: some View {
        Group {
            if let server = store.server(serverID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        DetailHeader(server: server)
                        HStack(spacing: 12) {
                            SegmentedRange(selection: $range)
                            Spacer(minLength: 12)
                            DetailLiveIndicator(serverID: serverID)
                        }
                        DetailCharts(serverID: serverID, range: range)
                        DetailBottomSections(server: server)
                    }
                    .padding(Theme.Metrics.windowPadding)
                }
                .background(Theme.Colors.bgWindow)
                .navigationTitle(server.name)
            } else {
                ContentUnavailableView("Servidor no encontrado", systemImage: "questionmark.circle")
            }
        }
        .environment(\.locale, Format.locale)
        .onAppear { store.focusedServerID = serverID }
        .onDisappear { if store.focusedServerID == serverID { store.focusedServerID = nil } }
    }
}

private struct DetailLiveIndicator: View {
    let serverID: UUID
    @Environment(MonitorStore.self) private var store

    var body: some View {
        LiveIndicator(lastUpdate: store.lastUpdate[serverID], interval: store.fastInterval, style: .cadence)
    }
}

private struct DetailBottomSections: View {
    let server: ServerConfig
    @Environment(MonitorStore.self) private var store

    var body: some View {
        let snapshot = store.snapshots[server.id]
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Theme.Metrics.cardGap) {
                containers(snapshot).frame(minWidth: 560)
                services(snapshot).frame(minWidth: 280, maxWidth: 360)
            }
            VStack(spacing: Theme.Metrics.cardGap) {
                containers(snapshot)
                services(snapshot)
            }
        }
    }

    private func containers(_ snapshot: MetricsSnapshot?) -> some View {
        ContainersSection(server: server, containers: snapshot?.containers, actions: store.actions)
    }

    private func services(_ snapshot: MetricsSnapshot?) -> some View {
        ServicesSection(services: snapshot?.services ?? [], disks: snapshot?.disks ?? [])
    }
}

#Preview {
    NavigationStack {
        DetailView(serverID: PreviewData.server.id)
    }
    .environment(MonitorStore.bootstrap())
    .preferredColorScheme(.dark)
    .frame(width: 1180, height: 900)
}
