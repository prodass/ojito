import SwiftUI
import OjitoCore

struct SummaryTab: View {
    let facts: DetailFacts
    @Binding var range: HistoryRange
    let open: (DetailTab) -> Void

    @Environment(MonitorStore.self) private var store
    @Environment(AgentStore.self) private var agent: AgentStore?
    @State private var series = DetailSeries()

    private struct SeriesKey: Hashable {
        let update: Date?
        let range: HistoryRange
    }

    var body: some View {
        let lastUpdate = store.live(facts.server.id).lastUpdate
        DetailPage {
            StatusCard(facts: facts, open: open)
            AgentCard(server: facts.server)
            StaleDimming(freshness: store.freshness(of: .core, for: facts.server.id), captionAlignment: .top) {
                VitalsCard(facts: facts, series: series, range: $range)
            }
            DetailColumns {
                DetailCard(title: "Eventos recientes") {
                    SeeAllButton(tab: .log, open: open)
                } content: {
                    EventList(events: facts.events, limit: SummaryMetrics.recentEvents)
                }
                WorkloadsCard(snapshot: facts.snapshot, dockerCPU: series.dockerCPU, dockerMemory: series.dockerMemory, open: open)
            }
        }
        .sheet(item: disclosure) { disclosure in
            AgentDisclosureSheet(disclosure: disclosure)
        }
        .task(id: SeriesKey(update: lastUpdate, range: range)) {
            let next = await DetailSeries.load(store, serverID: facts.server.id, range: range, cores: facts.cores)
            if next != series { series = next }
        }
    }

    private var disclosure: Binding<AgentStore.Disclosure?> {
        Binding(
            get: { agent?.pendingDisclosure.flatMap { $0.server.id == facts.server.id ? $0 : nil } },
            set: { if $0 == nil { agent?.declineDisclosure() } }
        )
    }
}

enum SummaryMetrics {
    static let recentEvents = 6
}
