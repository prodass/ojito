import Foundation
import OjitoCore

struct VitalTrack: Equatable {
    var recent: [Double] = []
    var normal: Double?
}

struct VitalHistory: Equatable {
    var cpu = VitalTrack()
    var memory = VitalTrack()
    var disk = VitalTrack()
    var rx = VitalTrack()
    var diskDaysUntilFull: Double?

    @MainActor
    static func load(_ store: MonitorStore, serverID: UUID, diskMount: String?) async -> VitalHistory {
        async let cpuDay = store.series(.cpu, for: serverID, range: .hours24)
        async let cpuRecent = store.series(.cpu, for: serverID, range: .minutes15)
        async let memoryDay = store.series(.memory, for: serverID, range: .hours24)
        async let memoryRecent = store.series(.memory, for: serverID, range: .minutes15)
        async let rxDay = store.series(.networkRx, for: serverID, range: .hours24)
        async let rxRecent = store.series(.networkRx, for: serverID, range: .minutes15)
        async let disks = store.diskHistory(of: serverID)
        let allDisks = await disks
        let diskDay = diskMount.flatMap { allDisks[$0] } ?? []
        let diskCutoff = (diskDay.last?.date ?? .now) - OjitoCore.HistoryRange.minutes15.duration
        return await VitalHistory(
            cpu: track(day: cpuDay, recent: cpuRecent),
            memory: track(day: memoryDay, recent: memoryRecent),
            disk: track(day: diskDay, recent: diskDay.filter { $0.date > diskCutoff }),
            rx: track(day: rxDay, recent: rxRecent),
            diskDaysUntilFull: DiskForecast.daysUntilFull(diskDay))
    }

    private static func track(day: [HistoryPoint], recent: [HistoryPoint]) -> VitalTrack {
        let spark = ChartPoint.downsampled(recent.map(ChartPoint.init), window: OjitoCore.HistoryRange.minutes15.duration,
                                           maxPoints: DetailSeries.sparkPoints)
        return VitalTrack(recent: spark.map(\.value), normal: VitalBaseline.normal(of: day))
    }
}
