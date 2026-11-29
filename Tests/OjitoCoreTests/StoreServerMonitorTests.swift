import Foundation
import Synchronization
import Testing
@testable import OjitoCore

@MainActor
@Suite("ServerMonitor")
struct ServerMonitorTests {
    let clock = TestClock()
    let web = ServerConfig(name: "web-prod-01", host: "203.0.113.14", auth: .privateKeyInKeychain)
    let db = ServerConfig(name: "db-01", host: "198.51.100.8", auth: .privateKeyInKeychain,
                          provider: ProviderRef(kind: .hetzner, machineID: "77"))

    let immediate = PollCadences.uniform(.zero)
    let sleepy = PollCadences.uniform(.seconds(3_600))

    private func makeMonitor(
        _ source: ScriptedMetricsSource,
        cadences: PollCadences,
        providers: @escaping ServerMonitor.ProviderLookup = { _ in nil },
        launchGrace: TimeInterval = 0
    ) -> ServerMonitor {
        let clock = clock
        return ServerMonitor(source: source, providers: providers, cadences: cadences, now: { clock.now }, scheduleNow: { clock.now },
                             launchGrace: launchGrace)
    }

    @Test func okFallaTresVecesCaidoYRecuperaConEventosDeIdaYVuelta() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        var events: [AlertEvent] = []
        monitor.onAlertEvents = { events += $0 }
        monitor.setServers([web])
        #expect(monitor.status(of: web.id) == .unknown)
        monitor.start()

        await source.enqueue([.ok], for: web.id)
        try await waitUntil("primer poll") { await source.isParked(web.id) && monitor.status(of: web.id) == .online }
        #expect(monitor.snapshots[web.id] != nil)
        #expect(monitor.lastUpdate[web.id] == clock.now)

        let firstFailure = clock.now
        await source.enqueue([.fail, .fail], for: web.id)
        try await waitUntil("dos fallas") { await source.isParked(web.id, afterFetches: 4) }
        #expect(monitor.status(of: web.id) == .online)
        #expect(events.isEmpty)

        clock.advance(by: 4)
        await source.enqueue([.fail], for: web.id)
        try await waitUntil("caído") { monitor.status(of: web.id) == .down(since: firstFailure) }
        #expect(events == [.serverDown(AlertServer(id: web.id, name: web.name))])
        #expect(monitor.activeAlerts.map(\.kind) == [.down])
        #expect(monitor.worstStatus == .down(since: firstFailure))

        await source.enqueue([.ok], for: web.id)
        try await waitUntil("recuperado") { monitor.status(of: web.id) == .online }
        #expect(events.last == .serverRecovered(AlertServer(id: web.id, name: web.name)))
        #expect(monitor.activeAlerts.isEmpty)
        #expect(monitor.newAlertCount == 1)
    }

    @Test func servidorBorradoDejaDePollearseYLiberaSusRecursos() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        monitor.setServers([web, db])
        monitor.start()
        await source.enqueue([.ok], for: web.id)
        await source.enqueue([.ok, .fail, .fail, .fail], for: db.id)
        try await waitUntil("ambos pollearon") { await source.areParked([web.id, db.id]) }
        #expect(monitor.activeAlerts.count == 1)
        monitor.setInterest(MonitorInterest(focusedServerID: db.id))

        monitor.setServers([web])

        try await waitUntil("forget de db") { await source.forgotten == [db.id] }
        let fetchesAfterRemoval = await source.fetchCount(db.id)
        #expect(monitor.servers == [web])
        #expect(monitor.snapshots[db.id] == nil)
        #expect(monitor.status(of: db.id) == .unknown)
        #expect(monitor.activeAlerts.isEmpty)
        #expect(monitor.interest.focusedServerID == nil)
        try await waitUntil("historial borrado") { await monitor.series(.cpu, server: db.id, range: .minutes15).isEmpty }

        await source.enqueue([.ok(cpu: 40)], for: web.id)
        try await waitUntil("web sigue") { monitor.snapshots[web.id]?.cpuPercent == 40 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(await source.fetchCount(db.id) == fetchesAfterRemoval)
    }

    @Test func fallasReintentanRapidoHastaCaerYDespuesVuelvenAlIntervaloLento() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: .uniform(.seconds(3_600), retry: .zero))
        monitor.setServers([web])
        await source.enqueue([.fail, .fail, .fail, .fail], for: web.id)
        monitor.start()

        try await waitUntil("caído") { if case .down = monitor.status(of: web.id) { true } else { false } }
        try await Task.sleep(for: .milliseconds(30))
        #expect(await source.fetchCount(web.id) == 3)
    }

    @Test func unCambioDeLlaveDeHostSeVeTipadoYNoComoCaido() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        var events: [AlertEvent] = []
        monitor.onAlertEvents = { events += $0 }
        monitor.setServers([web])
        monitor.start()
        let changed = ActionError.hostKeyChanged(host: web.host, expected: "SHA256:a", actual: "SHA256:b")
        let rejection = ConnectionRejection.hostKeyChanged(expected: "SHA256:a", actual: "SHA256:b")

        await source.enqueue([.ok, .error(changed), .error(changed), .error(changed), .error(changed)], for: web.id)
        try await waitUntil("cuatro rechazos") { await source.isParked(web.id, afterFetches: 6) }

        #expect(monitor.status(of: web.id) == .attention([.connectionRejected(rejection)]))
        #expect(monitor.status(of: web.id).connectionRejection == rejection)
        #expect(events == [.raised(AlertServer(id: web.id, name: web.name), .connectionRejected(rejection))])
        #expect(AttentionReason.connectionRejected(rejection).summary == "La llave del servidor cambió: verificalo antes de volver a confiar")

        await source.enqueue([.ok], for: web.id)
        try await waitUntil("vuelve a estar en línea") { monitor.status(of: web.id) == .online }
        #expect(monitor.status(of: web.id).connectionRejection == nil)
    }

    @Test(arguments: [
        (ActionError.permissionDenied("El servidor rechazó la llave."), ConnectionRejection.permissionDenied("El servidor rechazó la llave.")),
        (ActionError.unsupported("Sin agente SSH."), ConnectionRejection.unsupported("Sin agente SSH.")),
    ])
    func losRechazosDeAutenticacionSeVenTipados(error: ActionError, rejection: ConnectionRejection) async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        monitor.setServers([web])
        monitor.start()

        await source.enqueue([.error(error), .error(error), .error(error)], for: web.id)
        try await waitUntil("tres rechazos") { await source.isParked(web.id, afterFetches: 4) }

        #expect(monitor.status(of: web.id) == .attention([.connectionRejected(rejection)]))
        #expect(AttentionReason.connectionRejected(rejection).summary == rejection.message)
    }

    @Test func unTimeoutDespuesDeUnRechazoVuelveAContarComoFalla() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        monitor.setServers([web])
        monitor.start()
        let denied = ActionError.permissionDenied("rechazada")

        await source.enqueue([.error(denied), .fail, .fail, .fail], for: web.id)
        try await waitUntil("caído") { if case .down = monitor.status(of: web.id) { true } else { false } }
        #expect(monitor.status(of: web.id).connectionRejection == nil)
    }

    @Test func pausaCancelaElPollEnCursoYReanudarPolleaSinSolaparse() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        monitor.setServers([web])
        monitor.start()
        try await waitUntil("poll en curso") { await source.isParked(web.id) }

        monitor.pause()
        try await waitUntil("poll cancelado") { await !source.isParked(web.id) }
        try await Task.sleep(for: .milliseconds(30))
        #expect(await source.fetchCount(web.id) == 1)
        #expect(await source.forgotten.isEmpty)

        monitor.resume()
        try await waitUntil("poll tras reanudar") { await source.isParked(web.id, afterFetches: 2) }
        #expect(await source.maxInFlight == 1)
    }

    @Test func reanudarNoEsperaElIntervaloLento() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: sleepy)
        monitor.setServers([web])
        await source.enqueue([.ok, .ok], for: web.id)
        monitor.start()
        try await waitUntil("primer poll") { monitor.snapshots[web.id] != nil }

        monitor.pause()
        monitor.resume()

        try await waitUntil("poll tras despertar") { await source.fetchCount(web.id) == 2 }
    }

    @Test func fallasEnLaGraciaTrasDespertarNoCuentanParaCaido() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        monitor.setServers([web])
        monitor.start()
        await source.enqueue([.ok], for: web.id)
        try await waitUntil("online") { monitor.status(of: web.id) == .online }
        try await waitUntil("segundo poll en curso") { await source.isParked(web.id, afterFetches: 2) }

        monitor.pause()
        try await waitUntil("poll cancelado") { await !source.isParked(web.id) }
        monitor.resume()
        try await waitUntil("poll tras despertar") { await source.isParked(web.id, afterFetches: 3) }
        await source.enqueue([.fail, .fail, .fail, .fail], for: web.id)
        try await waitUntil("fallas en la gracia") { await source.isParked(web.id, afterFetches: 7) }
        #expect(monitor.status(of: web.id) == .online)

        clock.advance(by: ServerMonitor.wakeGrace + 1)
        await source.enqueue([.fail, .fail, .fail], for: web.id)
        try await waitUntil("caído fuera de la gracia") { if case .down = monitor.status(of: web.id) { true } else { false } }
    }

    @Test func fallasEnLaGraciaAlArrancarNoCuentanParaCaido() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate, launchGrace: ServerMonitor.launchGrace)
        monitor.setServers([web])
        monitor.start()
        await source.enqueue([.fail, .fail, .fail, .fail], for: web.id)
        try await waitUntil("fallas en la gracia") { await source.isParked(web.id, afterFetches: 5) }
        if case .down = monitor.status(of: web.id) { Issue.record("Marcó caído durante la gracia del arranque") }

        clock.advance(by: ServerMonitor.launchGrace + 1)
        await source.enqueue([.fail, .fail, .fail], for: web.id)
        try await waitUntil("caído fuera de la gracia") { if case .down = monitor.status(of: web.id) { true } else { false } }
    }

    @Test func historialDeCPUSaleDeMetricsHistory() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        monitor.setServers([web])
        monitor.start()
        await source.enqueue([.ok(cpu: 20)], for: web.id)
        try await waitUntil("primer punto") { monitor.cpuHistory(of: web.id).count == 1 }
        clock.advance(by: 2)
        await source.enqueue([.ok(cpu: 30)], for: web.id)
        try await waitUntil("segundo punto") { monitor.cpuHistory(of: web.id).count == 2 }

        #expect(monitor.cpuHistory(of: web.id).map(\.value) == [20, 30])
        #expect(await monitor.series(.memory, server: web.id, range: .minutes15).count == 2)
    }

    @Test func editarElServidorReiniciaLaConexionSinPerderElHistorial() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source, cadences: immediate)
        monitor.setServers([web])
        monitor.start()
        await source.enqueue([.ok], for: web.id)
        try await waitUntil("online") { await source.isParked(web.id) && monitor.snapshots[web.id] != nil }

        var edited = web
        edited.host = "203.0.113.99"
        monitor.setServers([edited])

        try await waitUntil("forget por edición") { await source.forgotten == [web.id] }
        try await waitUntil("vuelve a pollear") { await source.isParked(web.id, afterFetches: 3) }
        #expect(monitor.cpuHistory(of: web.id).count == 1)
        #expect(monitor.servers == [edited])
    }

    @Test func estadoDelProveedorHabilitaEncenderSoloSiEstaCaidoYApagado() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let provider = FakeProvider(power: .off)
        let monitor = makeMonitor(source, cadences: immediate) { $0.provider == nil ? nil : provider }
        monitor.setServers([web, db])
        monitor.start()
        await source.enqueue([.fail, .fail, .fail], for: db.id)

        try await waitUntil("estado del proveedor") { monitor.providerStates[db.id]?.power == .off }
        try await waitUntil("caído") { if case .down = monitor.status(of: db.id) { true } else { false } }
        #expect(monitor.providerStates[web.id] == nil)
        #expect(monitor.canPowerOn(db.id))
        #expect(!monitor.canPowerOn(web.id))

        provider.setPower(.starting)
        try await monitor.powerOn(db.id)
        #expect(provider.recorded.contains("powerOn:77"))
        try await waitUntil("refresca el proveedor") { monitor.providerStates[db.id]?.power == .starting }
        #expect(!monitor.canPowerOn(db.id))
    }

    @Test func cargarElTokenDespuesSeAplicaSinReiniciar() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let provider = FakeProvider(power: .off)
        let token = Mutex<Bool>(false)
        let monitor = makeMonitor(source, cadences: sleepy) { server in
            server.provider != nil && token.withLock { $0 } ? provider : nil
        }
        monitor.setServers([db])
        monitor.start()
        try await waitUntil("primer poll") { await source.isParked(db.id) }
        #expect(monitor.providerStates[db.id] == nil)

        token.withLock { $0 = true }
        monitor.refreshProvider(db.id)

        try await waitUntil("estado con el token nuevo") { monitor.providerStates[db.id]?.power == .off }
    }

    @Test func rotarOBorrarElTokenLlegaAlPoller() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let viejo = FakeProvider(power: .off)
        let nuevo = FakeProvider(power: .running)
        let actual = Mutex<FakeProvider?>(viejo)
        let monitor = makeMonitor(source, cadences: sleepy) { _ in actual.withLock { $0 } }
        monitor.setServers([db])
        monitor.start()
        try await waitUntil("estado con el token viejo") { monitor.providerStates[db.id]?.power == .off }

        actual.withLock { $0 = nuevo }
        monitor.refreshProvider(db.id)
        try await waitUntil("estado con el token rotado") { monitor.providerStates[db.id]?.power == .running }

        actual.withLock { $0 = nil }
        monitor.refreshProvider(db.id)
        try await waitUntil("sin token no hay estado") { monitor.providerStates[db.id] == nil }
        #expect(viejo.recorded == ["state:77"])
    }

    @Test func elPollerDelProveedorReleeElTokenEnCadaVuelta() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let viejo = FakeProvider(power: .off)
        let nuevo = FakeProvider(power: .running)
        let actual = Mutex<FakeProvider>(viejo)
        let monitor = makeMonitor(source, cadences: .uniform(.seconds(3_600), provider: .milliseconds(20))) { _ in
            actual.withLock { $0 }
        }
        monitor.setServers([db])
        monitor.start()
        try await waitUntil("estado con el token viejo") { monitor.providerStates[db.id]?.power == .off }

        actual.withLock { $0 = nuevo }
        clock.advance(by: 1)

        try await waitUntil("estado con el token nuevo") { monitor.providerStates[db.id]?.power == .running }
    }

    @Test func encenderConElMonitorDetenidoNoLevantaElPollerDelProveedor() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let provider = FakeProvider(power: .off)
        let monitor = makeMonitor(source, cadences: .uniform(.seconds(3_600), provider: .milliseconds(20))) { _ in provider }
        monitor.setServers([db])

        try await monitor.powerOn(db.id)
        try await Task.sleep(for: .milliseconds(100))

        #expect(provider.recorded == ["powerOn:77"])
    }

    @Test func encenderSinProveedorFalla() async throws {
        let monitor = makeMonitor(ScriptedMetricsSource(clock: clock), cadences: sleepy)
        monitor.setServers([web])
        await #expect(throws: ActionError.self) { try await monitor.powerOn(web.id) }
    }
}

@Suite("ServerMonitor.credentialProviders")
struct CredentialProvidersTests {
    let withProvider = ServerConfig(name: "db-01", host: "198.51.100.8", auth: .privateKeyInKeychain,
                                    provider: ProviderRef(kind: .vultr, machineID: "abc"))

    @Test func sinTokenNoHayCliente() throws {
        let lookup = ServerMonitor.credentialProviders(InMemoryCredentialStore())
        #expect(try lookup(withProvider) == nil)
    }

    @Test func sinProveedorNoHayCliente() throws {
        let server = ServerConfig(name: "web", host: "203.0.113.1", auth: .privateKeyInKeychain)
        let credentials = InMemoryCredentialStore([CredentialKey(serverID: server.id, kind: .providerToken): "t"])
        #expect(try ServerMonitor.credentialProviders(credentials)(server) == nil)
    }

    @Test func conTokenArmaElClienteDelProveedor() throws {
        let credentials = InMemoryCredentialStore([CredentialKey(serverID: withProvider.id, kind: .providerToken): "t"])
        #expect(try ServerMonitor.credentialProviders(credentials)(withProvider)?.kind == .vultr)
    }
}
