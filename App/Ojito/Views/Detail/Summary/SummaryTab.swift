import SwiftUI
import OjitoCore

struct SummaryTab: View {
    let facts: DetailFacts
    @Binding var range: HistoryRange
    let open: (DetailTab) -> Void

    @Environment(MonitorStore.self) private var store
    @State private var series = DetailSeries()

    private struct SeriesKey: Hashable {
        let update: Date?
        let range: HistoryRange
    }

    var body: some View {
        let lastUpdate = store.live(facts.server.id).lastUpdate
        DetailPage {
            StatusCard(facts: facts, open: open)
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
        .task(id: SeriesKey(update: lastUpdate, range: range)) {
            let next = await DetailSeries.load(store, serverID: facts.server.id, range: range, cores: facts.cores)
            if next != series { series = next }
        }
    }
}

enum SummaryMetrics {
    static let recentEvents = 6
}
