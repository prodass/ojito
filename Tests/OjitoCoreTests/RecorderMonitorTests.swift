import Foundation
import Testing
@testable import OjitoCore

@MainActor
@Suite("Grabador: sincronización y estado")
struct RecorderMonitorTests {
    private let server = ServerConfig(name: "Fixture", host: "203.0.113.20", auth: .privateKeyInKeychain)
    private let time: Int64 = 1_800_000_000

    @Test func retomaElCursorEncadenaLotesDeUnDiaYNoDuplicaLaBajadaSiHayOtroPoll() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let old = time - 480
        let last = time
        let now = date(time)
        let history = HistoryStore(fileURL: file.url, now: { now })
        let baseline = try #require(RecorderLine.parse(line(at: old)))
        await history.recordRecorder([baseline], server: server.id)
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            output(hash: hash, times: [old + 120], matched: 3, hasCore: true),
            output(hash: hash, times: [old + 240, old + 360], matched: 3),
            coreOutput,
            output(hash: hash, times: [last], matched: 1),
        ], holdAt: 1)
        let monitor = makeMonitor(session, history: history)
        defer {
            monitor.stop()
            Task { await session.release() }
        }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("primera bajada extra") { await session.requests.count == 2 }
        #expect(monitor.recorderStatuses[server.id] == .installed(usedKiB: 25, lastSample: date(old + 120)))
        monitor.pollNow(server.id)
        try await waitUntil("poll vivo en paralelo") { await session.requests.count == 3 }
        #expect(await history.recorderCursor(server: server.id) == old + 120)
        await session.release()
        try await waitUntil("segundo lote extra") { await history.recorderCursor(server: server.id) == last }
        try await waitUntil("estado al día") {
            monitor.recorderStatuses[server.id] == .installed(usedKiB: 25, lastSample: date(last))
        }
        let requests = await session.requests
        #expect(requests.count == 4)
        #expect(requests[0].command.contains("'OJITO_SECTIONS=core,os,recorder'"))
        #expect(requests[0].command.contains("'OJITO_RECORDER_SINCE=\(old)'"))
        #expect(requests[0].command.contains("'OJITO_RECORDER_MAX=30'"))
        #expect(requests[1].command.contains("'OJITO_SECTIONS=recorder'"))
        #expect(requests[1].command.contains("'OJITO_RECORDER_SINCE=\(old + 120)'"))
        #expect(requests[1].command.contains("'OJITO_RECORDER_MAX=720'"))
        #expect(!requests[2].command.contains("OJITO_RECORDER_"))
        #expect(requests[3].command.contains("'OJITO_SECTIONS=recorder'"))
        #expect(requests[3].command.contains("'OJITO_RECORDER_SINCE=\(old + 360)'"))
        #expect(requests[3].command.contains("'OJITO_RECORDER_MAX=720'"))
        #expect(requests[1].remoteLimit == .seconds(19))
        #expect(requests[3].remoteLimit == .seconds(19))
        let collector = try CollectorInvocation.script()
        #expect(requests.allSatisfy { $0.stdin == collector })
    }

    @Test func setecientasVeinteLineasInvalidasSeguidasDeUnaValidaHacenAvanzarLaBajada() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let start = time - 751 * 120
        let history = HistoryStore(fileURL: file.url, now: { [time] in Date(timeIntervalSince1970: Double(time)) })
        let hash = try RecorderScript.load().hash
        func invalid(_ range: Range<Int64>) -> [String] { range.map { "1 \(start + $0 * 120) truncada" } }
        let session = RecorderSSHFixture([
            output(hash: hash, raw: invalid(0..<30), matched: 751, hasCore: true),
            output(hash: hash, raw: invalid(30..<750), matched: 721),
            output(hash: hash, raw: [line(at: start + 750 * 120)], matched: 1),
        ])
        let monitor = makeMonitor(session, history: history)
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("la válida entra") { await history.recorderCursor(server: server.id) == start + 750 * 120 }
        let requests = await session.requests
        #expect(requests.count == 3)
        #expect(requests[0].command.contains("'OJITO_RECORDER_SINCE=0'"))
        #expect(requests[1].command.contains("'OJITO_RECORDER_SINCE=\(start + 29 * 120)'"))
        #expect(requests[2].command.contains("'OJITO_RECORDER_SINCE=\(start + 749 * 120)'"))
    }

    @Test func unaLineaDeVersionDesconocidaSeDescartaYNoSeVuelveAPedir() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let history = HistoryStore(fileURL: file.url, now: { [time] in Date(timeIntervalSince1970: Double(time)) })
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            output(hash: hash, raw: [line(at: time - 240), "2 \(time - 120) formato futuro"], matched: 2, hasCore: true),
            output(hash: hash, raw: [], matched: 0, hasCore: true),
        ])
        let monitor = makeMonitor(session, history: history)
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("primer lote") { await history.recorderCursor(server: server.id) == time - 240 }
        try await waitUntil("estado") { monitor.recorderStatuses[server.id] != nil }
        try await waitUntil("segundo poll") {
            monitor.pollNow(server.id)
            return await session.requests.count == 2
        }
        let requests = await session.requests
        #expect(requests[1].command.contains("'OJITO_RECORDER_SINCE=\(time - 120)'"))
        #expect(await history.recorderCursor(server: server.id) == time - 240)
    }

    @Test(arguments: [false, true])
    func unaFuenteVivaLeeEstadoConLimiteCeroSinAlmacenUtil(deshabilitado: Bool) async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let history: HistoryStore?
        if deshabilitado {
            try file.prepararDirectorio()
            try Data("base inválida de prueba".utf8).write(to: file.url)
            history = HistoryStore(fileURL: file.url)
        } else {
            history = nil
        }
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([output(hash: hash, times: [], matched: 300, hasCore: true)])
        let monitor = makeMonitor(session, history: history)
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("estado sin almacén") { monitor.recorderStatuses[server.id] != nil }
        #expect(monitor.recorderStatuses[server.id] == .installed(usedKiB: 25, lastSample: nil))
        let calls = await session.requests
        #expect(calls.count == 1)
        #expect(calls.first?.command.contains("'OJITO_RECORDER_SINCE=0'") == true)
        #expect(calls.first?.command.contains("'OJITO_RECORDER_MAX=0'") == true)
    }

    @Test func laDemoNoPideElGrabador() async throws {
        let clock = TestClock()
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = ServerMonitor(source: source, now: { clock.now }, scheduleNow: { clock.now })
        defer { monitor.stop() }
        await source.enqueue([.ok], for: server.id)
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("poll sin grabador") { monitor.snapshots[server.id] != nil }
        let first = try #require(await source.fetches.first)
        #expect(!first.sections.contains(.recorder))
        #expect(monitor.recorderStatuses.isEmpty)
    }

    @Test func unaModificacionGeneraUnaAlertaDeSeguridadSinReinstalarYSeResuelve() async throws {
        let actual = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            output(hash: String(repeating: "a", count: 64), times: [], matched: 0, hasCore: true),
            output(hash: String(repeating: "a", count: 64), times: [], matched: 0, hasCore: true),
            output(hash: actual, times: [], matched: 0, hasCore: true),
        ])
        let monitor = makeMonitor(session, history: nil)
        defer { monitor.stop() }
        var events: [AlertEvent] = []
        monitor.onAlertEvents = { events += $0 }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("alerta del grabador") { events.count == 1 }
        let alertServer = AlertServer(id: server.id, name: server.name)
        #expect(monitor.recorderStatuses[server.id] == .modified)
        #expect(monitor.status(of: server.id) == .attention([.recorderModified]))
        #expect(monitor.status(of: server.id).connectionRejection == nil)
        #expect(events == [.raised(alertServer, .recorderModified)])
        #expect(events.first?.body == "El script del grabador cambió por fuera de Ojito")
        #expect(monitor.events[server.id]?.first?.kind == .alert(.recorderModified))
        monitor.pollNow(server.id)
        try await waitUntil("segundo poll sin alerta duplicada") {
            let count = await session.requests.count
            return count == 2 && !monitor.refreshing.contains(server.id)
        }
        #expect(events.count == 1)
        monitor.pollNow(server.id)
        try await waitUntil("alerta resuelta") { events.count == 2 }
        #expect(events.last == .resolved(alertServer, .recorderModified))
        #expect(monitor.status(of: server.id) == .online)
        let scripts = await session.requests.map(\.stdin)
        let collector = try CollectorInvocation.script()
        #expect(scripts == Array(repeating: collector, count: 3))
    }

    @Test func distingueLaIntegridadElCronElTopeYLaFrescura() {
        let now = date(time)
        func state(_ hash: String, cron: Int = 1, full: Bool = false, last: Date? = nil, first: Date? = nil) -> RecorderStatus {
            RecorderStatus.evaluate(.installed(hash: hash, cronEntries: cron, full: full, usedKiB: 25),
                                    currentHash: "current", knownHashes: ["previous"], lastSample: last, observedSince: first, at: now)
        }
        #expect(RecorderStatus.evaluate(.absent, currentHash: "current", knownHashes: [], lastSample: now,
                                       observedSince: now, at: now) == .absent)
        #expect(state("current", last: now - 600) == .installed(usedKiB: 25, lastSample: now - 600))
        #expect(state("previous") == .outdated)
        #expect(state("unknown", cron: 0, full: true) == .modified)
        #expect(state("current", cron: 0) == .cronMissing)
        #expect(state("current", full: true) == .full)
        #expect(state("current", last: now - 601) == .stale)
        #expect(state("current", first: now - 601) == .stale)
        #expect(state("current", first: now) == .installed(usedKiB: 25, lastSample: nil))
    }

    @Test func unReintentoPorFalloNoVuelveAPedirLaBajada() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let now = date(time)
        let history = HistoryStore(fileURL: file.url, now: { now })
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            output(hash: hash, times: [time - 120], matched: 1, hasCore: true),
            .init(stdout: "", stderr: "caída", exitCode: 1),
            coreOutput,
        ])
        let monitor = makeMonitor(session, history: history, retry: .milliseconds(10))
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("primer poll con la bajada") { monitor.recorderStatuses[server.id] != nil }
        try await waitUntil("poll manual") {
            if await session.requests.count == 1 { monitor.pollNow(server.id) }
            return await session.requests.count >= 2
        }
        try await waitUntil("reintento") { await session.requests.count == 3 }
        let requests = await session.requests
        #expect(requests[1].command.contains("recorder"))
        #expect(!requests[2].command.contains("recorder"))
    }

    @Test func unPrimerPollFallidoConLaBajadaNoLaRepiteEnElReintento() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let now = date(time)
        let history = HistoryStore(fileURL: file.url, now: { now })
        let session = RecorderSSHFixture([
            .init(stdout: "", stderr: "caída", exitCode: 1),
            coreOutput,
        ])
        let monitor = makeMonitor(session, history: history, retry: .milliseconds(10))
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("reintento") { await session.requests.count == 2 }
        let requests = await session.requests
        #expect(requests[0].command.contains("recorder"))
        #expect(!requests[1].command.contains("recorder"))
    }

    @Test func unPrimerPollFallidoNoPostergaElGrabadorConLaHoraDelSistema() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let now = date(time)
        let history = HistoryStore(fileURL: file.url, now: { now })
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            .init(stdout: "", stderr: "caída", exitCode: 1),
            coreOutput,
            output(hash: hash, times: [], matched: 0, hasCore: true),
        ])
        let monotonic = TestClock(Date(timeIntervalSinceReferenceDate: 3))
        let monitor = makeMonitor(session, history: history, retry: .milliseconds(10), scheduleNow: { monotonic.now })
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("reintento sin la bajada") { await session.requests.count == 2 }

        monotonic.advance(by: 121)
        monitor.setInterest(MonitorInterest(focusedServerID: server.id))
        try await waitUntil("siguiente poll") { await session.requests.count == 3 }

        #expect(await session.requests[2].command.contains("recorder"))
        try await waitUntil("estado del grabador") { monitor.recorderStatuses[server.id] != nil }
    }

    @Test func pideElCronUnaVezPorConexionYConservaElUltimoValorHastaGestionarElGrabador() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let now = date(time)
        let history = HistoryStore(fileURL: file.url, now: { now })
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            output(hash: hash, times: [time - 120], matched: 1, hasCore: true, cron: "0"),
            output(hash: hash, times: [], matched: 0, hasCore: true, cron: "-"),
            output(hash: hash, times: [], matched: 0, hasCore: true, cron: "1"),
        ])
        let monitor = makeMonitor(session, history: history)
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("primer poll") { monitor.recorderStatuses[server.id] == .cronMissing }
        try await waitUntil("poll manual") {
            if await session.requests.count == 1 { monitor.pollNow(server.id) }
            return await session.requests.count == 2
        }
        try await waitUntil("sin consultar el cron") { monitor.refreshing.isEmpty }
        #expect(monitor.recorderStatuses[server.id] == .cronMissing)
        monitor.refreshRecorder(server.id)
        try await waitUntil("tras gestionar el grabador") {
            monitor.recorderStatuses[server.id] == .installed(usedKiB: 25, lastSample: date(time - 120))
        }
        let requests = await session.requests
        #expect(requests.map { $0.command.contains("'OJITO_RECORDER_CRON=1'") } == [true, false, true])
        #expect(requests.allSatisfy { $0.command.contains("OJITO_SECTIONS=") && $0.command.contains("recorder") })
    }

    @Test func sinDatosNuevosVuelveAConsultarElCronParaOfrecerReinstalar() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let now = date(time)
        let history = HistoryStore(fileURL: file.url, now: { now })
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            output(hash: hash, times: [time - 700], matched: 1, hasCore: true, cron: "1"),
            output(hash: hash, times: [], matched: 0, hasCore: true, cron: "0"),
        ])
        let monitor = makeMonitor(session, history: history)
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("primer poll") { monitor.recorderStatuses[server.id] == .stale }
        try await waitUntil("poll manual") {
            if await session.requests.count == 1 { monitor.pollNow(server.id) }
            return await session.requests.count == 2
        }
        try await waitUntil("falta el cron") { monitor.recorderStatuses[server.id] == .cronMissing }
        let requests = await session.requests
        #expect(requests.map { $0.command.contains("'OJITO_RECORDER_CRON=1'") } == [true, true])
    }

    @Test func trasUnFalloLaProximaBajadaVuelveAConsultarElCron() async throws {
        let file = ArchivoDeHistorial()
        defer { file.limpiar() }
        let now = date(time)
        let history = HistoryStore(fileURL: file.url, now: { now })
        let hash = try RecorderScript.load().hash
        let session = RecorderSSHFixture([
            output(hash: hash, times: [time - 120], matched: 1, hasCore: true),
            .init(stdout: "", stderr: "caída", exitCode: 1),
            coreOutput,
            output(hash: hash, times: [], matched: 0, hasCore: true),
        ])
        let monitor = makeMonitor(session, history: history, retry: .milliseconds(10))
        defer { monitor.stop() }
        monitor.setServers([server])
        monitor.start()
        try await waitUntil("primer poll") { monitor.recorderStatuses[server.id] != nil }
        try await waitUntil("poll que falla") {
            if await session.requests.count == 1 { monitor.pollNow(server.id) }
            return await session.requests.count >= 2
        }
        try await waitUntil("reintento") { await session.requests.count == 3 }
        try await waitUntil("bajada en la conexión nueva") {
            if await session.requests.count == 3 { monitor.pollNow(server.id) }
            return await session.requests.count == 4
        }
        let requests = await session.requests
        #expect(requests[3].command.contains("'OJITO_RECORDER_CRON=1'"))
    }

    private var coreOutput: CommandResult { .init(stdout: core + "===END===\n", stderr: "", exitCode: 0) }

    private var core: String {
        "===STAT===\ncpu 1 0 0 9 0 0 0 0\n===MEMINFO===\nMemTotal: 1000 kB\nMemAvailable: 900 kB\n===OS===\nPRETTY_NAME=Fixture\n"
    }

    private func date(_ seconds: Int64) -> Date { .init(timeIntervalSince1970: Double(seconds)) }

    private func line(at time: Int64) -> String {
        "1 \(time) 42 2 c 100 0 100 700 50 0 20 30 m 2048 1536 0 0 n 100 200 l 1 2 3 p 0 0 0 0 0 0"
    }

    private func output(hash: String, times: [Int64], matched: Int, hasCore: Bool = false, cron: String = "1") -> CommandResult {
        output(hash: hash, raw: times.map(line(at:)), matched: matched, hasCore: hasCore, cron: cron)
    }

    private func output(hash: String, raw: [String], matched: Int, hasCore: Bool = false, cron: String = "1") -> CommandResult {
        let section = ["===RECORDER===", "H \(hash) \(cron) 0 25"] + raw + ["R \(matched)", "===END===", ""]
        return RecorderSSHFixture.output((hasCore ? core : "") + section.joined(separator: "\n"))
    }

    private func makeMonitor(_ session: RecorderSSHFixture, history: HistoryStore?,
                             retry: Duration = PollCadences.default.retry,
                             scheduleNow: (@Sendable () -> Date)? = nil) -> ServerMonitor {
        let now = date(time)
        let source = SSHMetricsSource(pool: session.pool(), now: { now })
        var cadences = PollCadences.default
        cadences.retry = retry
        cadences.sections = cadences.sections.filter { [.core, .recorder].contains($0.key) }
        return ServerMonitor(source: source, persistence: history, recorderSource: source, cadences: cadences,
                             now: { now }, scheduleNow: scheduleNow ?? { now })
    }
}
