import Foundation
import Testing
@testable import OjitoCore

@Suite("Planificador de secciones")
struct MonitoringPollPlannerTests {
    let start = Date(timeIntervalSince1970: 100_000)

    static let focused = ServerInterest(level: .focused, visibleSections: [])
    static let focusedWithTabs = ServerInterest(level: .focused, visibleSections: [.processes, .nginx])
    static let visible = ServerInterest(level: .visible, visibleSections: [])
    static let hidden = ServerInterest(level: .hidden, visibleSections: [])
    static let immersive = ServerInterest(level: .immersive, visibleSections: [.processes, .nginx])

    struct Simulation {
        var sections: [MetricSection: [TimeInterval]] = [:]
        var provider: [TimeInterval] = []
        var execs = 0
    }

    private func simulate(_ interest: ServerInterest, seconds: TimeInterval = 3_600) -> Simulation {
        var planner = PollPlanner()
        var result = Simulation()
        var now = start
        while now < start + seconds {
            let due = planner.due(at: now, for: interest)
            if !due.isEmpty {
                planner.markPolled(due, at: now, for: interest)
                result.execs += 1
                for section in due { result.sections[section, default: []].append(now.timeIntervalSince(start)) }
            }
            if planner.isProviderDue(at: now, for: interest.level) {
                planner.markProviderPolled(at: now)
                result.provider.append(now.timeIntervalSince(start))
            }
            guard let next = planner.nextDue(for: interest), next > now else {
                Issue.record("el planificador no avanza en \(now.timeIntervalSince(start))")
                return result
            }
            now = next
        }
        return result
    }

    private func intervals(_ times: [TimeInterval]) -> Set<TimeInterval> {
        Set(zip(times.dropFirst(), times).map { $0 - $1 })
    }

    private func expectCadences(_ simulation: Simulation, _ expected: [MetricSection: TimeInterval], provider: TimeInterval,
                                sourceLocation: SourceLocation = #_sourceLocation) {
        for section in MetricSection.allCases {
            let times = simulation.sections[section] ?? []
            switch (section, expected[section]) {
            case (.os, _):
                #expect(times == [0], "os", sourceLocation: sourceLocation)
            case (_, nil):
                #expect(times.isEmpty, "\(section) no debería pollearse", sourceLocation: sourceLocation)
            case (_, let cadence?):
                #expect(times.first == 0, "\(section) arranca en el primer poll", sourceLocation: sourceLocation)
                #expect(intervals(times) == [cadence], "\(section) cada \(cadence) s", sourceLocation: sourceLocation)
            }
        }
        #expect(simulation.provider.first == 0, sourceLocation: sourceLocation)
        #expect(intervals(simulation.provider) == [provider], "proveedor", sourceLocation: sourceLocation)
    }

    @Test func enfocadoSigueLaTabla() {
        expectCadences(simulate(Self.focused),
                       [.core: 5, .disk: 60, .docker: 10, .stats: 10, .restarts: 120, .services: 30, .recorder: 120], provider: 300)
    }

    @Test func enfocadoConProcesosYTraficoVisiblesLosSumaConSuCadencia() {
        expectCadences(simulate(Self.focusedWithTabs),
                       [.core: 5, .disk: 60, .docker: 10, .stats: 10, .restarts: 120, .services: 30, .processes: 10, .nginx: 60, .recorder: 120],
                       provider: 300)
    }

    @Test func visibleNoEnfocadoSigueLaTabla() {
        expectCadences(simulate(Self.visible), [.core: 30, .disk: 300, .docker: 60, .restarts: 300, .services: 60, .recorder: 120], provider: 900)
    }

    @Test func visibleNoEnfocadoIgnoraPestanasPedidas() {
        let interest = ServerInterest(level: .visible, visibleSections: [.processes, .nginx])
        expectCadences(simulate(interest), [.core: 30, .disk: 300, .docker: 60, .restarts: 300, .services: 60, .recorder: 120], provider: 900)
    }

    @Test func appOcultaSigueLaTabla() {
        expectCadences(simulate(Self.hidden), [.core: 60, .disk: 600, .docker: 120, .restarts: 600, .services: 120, .recorder: 120], provider: 1_800)
    }

    @Test func inmersivoPideSoloCoreCadaDosSegundosYDockerCadaDiez() {
        expectCadences(simulate(Self.immersive), [.core: 2, .docker: 10, .recorder: 120], provider: 300)
    }

    @Test func entrarAlInmersivoNoPideNadaMasQueElCore() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.focusedWithTabs), at: start, for: Self.focusedWithTabs)

        #expect(planner.due(at: start + 2, for: Self.immersive) == [.core])
        #expect(planner.due(at: start + 10, for: Self.immersive) == [.core, .docker])
    }

    @Test func salirDelInmersivoTraeEnseguidaLoQueNoSePedia() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.immersive), at: start, for: Self.immersive)
        planner.markPolled(planner.due(at: start + 2, for: Self.immersive), at: start + 2, for: Self.immersive)

        let pending = planner.due(at: start + 3, for: Self.focused)
        planner.markPolled(pending, at: start + 3, for: Self.focused)

        #expect(pending == [.disk, .stats, .docker, .restarts, .services])
        #expect(planner.due(at: start + 4, for: Self.focused).isEmpty)
        #expect(planner.due(at: start + 7, for: Self.focused).contains(.core))
    }

    @Test func todasLasSeccionesDeUnTickVanEnUnSoloExec() {
        #expect(simulate(Self.focusedWithTabs).execs == 720)
        #expect(simulate(Self.visible).execs == 120)
        #expect(simulate(Self.hidden).execs == 60)
    }

    @Test func llamadasADockerdPorMinutoDelEnfocado() {
        let simulation = simulate(Self.focusedWithTabs, seconds: 600)
        let calls = [MetricSection.docker, .stats, .restarts].reduce(0) { $0 + (simulation.sections[$1]?.count ?? 0) }

        #expect(Double(calls) / 10 == 12.5)
        #expect(Double(calls - (simulation.sections[.stats]?.count ?? 0)) / 10 == 6.5)
    }

    @Test func cambiarElInteresPideSoloLasSeccionesNuevas() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.focused), at: start, for: Self.focused)

        #expect(planner.due(at: start + 1, for: Self.focused).isEmpty)
        #expect(planner.due(at: start + 1, for: Self.focusedWithTabs) == [.processes, .nginx])
    }

    @Test func enfocarUnServidorVisibleTraeEnseguidaLasStatsConSuDocker() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.visible), at: start, for: Self.visible)

        #expect(planner.due(at: start + 2, for: Self.focused) == [.stats, .docker])
        #expect(planner.due(at: start + 6, for: Self.focused) == [.core, .stats, .docker])
    }

    @Test func unaSeccionPedidaFueraDeTiempoSeAlineaConElCore() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.focused), at: start, for: Self.focused)
        planner.markPolled(planner.due(at: start + 3, for: Self.focusedWithTabs), at: start + 3, for: Self.focusedWithTabs)

        #expect(planner.nextDue(for: Self.focusedWithTabs, includingProvider: false) == start + 5)
        #expect(planner.due(at: start + 5, for: Self.focusedWithTabs) == [.core])
        planner.markPolled([.core], at: start + 5, for: Self.focusedWithTabs)
        #expect(planner.due(at: start + 10, for: Self.focusedWithTabs) == [.core, .docker, .stats, .processes])
        planner.markPolled(planner.due(at: start + 10, for: Self.focusedWithTabs), at: start + 10, for: Self.focusedWithTabs)
        #expect(planner.nextDue(for: Self.focusedWithTabs, includingProvider: false) == start + 15)
    }

    @Test func seccionesQueVencenCasiJuntasSeJuntanEnUnExec() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.focused), at: start, for: Self.focused)
        var late = planner
        late.markPolled([.core], at: start + 5.4, for: Self.focused)
        var offGrid = planner
        offGrid.markPolled([.core], at: start + 7, for: Self.focused)

        #expect(late.due(at: start + 10, for: Self.focused) == [.core, .docker, .stats])
        #expect(offGrid.due(at: start + 10, for: Self.focused) == [.docker, .stats])
    }

    @Test func elOSSePideUnaVezPorConexion() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.focused), at: start, for: Self.focused)
        #expect(!planner.everything(for: Self.focused).contains(.os))

        planner.resetConnection()

        #expect(planner.due(at: start + 1, for: Self.focused) == [.os])
        #expect(planner.everything(for: Self.focused).contains(.os))
    }

    @Test func unPollFallidoConLaBajadaNoLaVuelveAPedirEnLosReintentos() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.hidden), at: start, for: Self.hidden)
        let failed = planner.due(at: start + 120, for: Self.hidden)
        #expect(failed.contains(.recorder))

        planner.markFailed(failed, at: start + 120, for: Self.hidden)

        let retry = planner.due(at: start + 122, for: Self.hidden)
        #expect(retry.contains(.os))
        #expect(!retry.contains(.recorder))
        #expect(!planner.due(at: start + 124, for: Self.hidden).contains(.recorder))
        #expect(planner.due(at: start + 240, for: Self.hidden).contains(.recorder))
    }

    @Test func unPollFallidoSinLaBajadaSoloReiniciaLaConexion() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.hidden), at: start, for: Self.hidden)

        planner.markFailed([.core], at: start + 60, for: Self.hidden)

        #expect(planner.due(at: start + 62, for: Self.hidden) == [.core, .os])
        #expect(planner.due(at: start + 120, for: Self.hidden).contains(.recorder))
    }

    @Test func losReiniciosSeAdelantanAlProximoPollDeDocker() {
        var planner = PollPlanner()
        planner.markPolled(planner.due(at: start, for: Self.focused), at: start, for: Self.focused)
        planner.markPolled([.core], at: start + 5, for: Self.focused)

        planner.pullRestartsForward(for: Self.focused)

        #expect(planner.due(at: start + 8, for: Self.focused).isEmpty)
        #expect(planner.due(at: start + 10, for: Self.focused) == [.core, .docker, .stats, .restarts])
    }

    @Test func actualizarAhoraPideTodoLoVisible() {
        let planner = PollPlanner()

        #expect(planner.everything(for: Self.focusedWithTabs) == Set(MetricSection.allCases))
        #expect(planner.everything(for: Self.hidden) == [.core, .disk, .os, .docker, .restarts, .services, .recorder])
    }

    @Test func elProveedorSeReprogramaAlInvalidarlo() {
        var planner = PollPlanner()
        planner.markProviderPolled(at: start)
        #expect(!planner.isProviderDue(at: start + 10, for: .focused))

        planner.invalidateProvider()

        #expect(planner.isProviderDue(at: start + 10, for: .focused))
    }

    @Test func elInteresDeLaAppSeTraduceAlDeCadaServidor() {
        let web = UUID()
        let db = UUID()
        let interest = MonitorInterest.default.focusing(web, visibleSections: [.processes])

        #expect(interest.server(web) == ServerInterest(level: .focused, visibleSections: [.processes]))
        #expect(interest.server(db) == ServerInterest(level: .visible))
        #expect(MonitorInterest.default.server(web) == ServerInterest(level: .visible))
    }

    @Test func elModoInmersivoSoloAfectaAlServidorEnfocado() {
        let web = UUID()
        let db = UUID()
        let interest = MonitorInterest.default.focusing(web, visibleSections: [.processes], immersive: true)

        #expect(interest.server(web) == ServerInterest(level: .immersive, visibleSections: [.processes]))
        #expect(interest.server(db) == ServerInterest(level: .visible))
        #expect(interest.focusing(web, visibleSections: [.processes]).server(web) == ServerInterest(level: .focused, visibleSections: [.processes]))
        #expect(interest.focusing(nil).isImmersive == false)
    }

    @Test func conLaAppOcultaElModoInmersivoQuedaOculto() {
        let web = UUID()
        let hidden = MonitorInterest(isAppVisible: false).focusing(web, immersive: true)

        #expect(hidden.server(web) == ServerInterest(level: .hidden))
    }

    @Test func conLaAppOcultaTodosQuedanOcultosYEnfocarConservaLaVisibilidad() {
        let web = UUID()
        let hidden = MonitorInterest(isAppVisible: false).focusing(web, visibleSections: [.processes])

        #expect(hidden.server(web) == ServerInterest(level: .hidden))
        #expect(!hidden.isAppVisible)
        #expect(hidden.focusing(nil, visibleSections: [.nginx]) == MonitorInterest(isAppVisible: false))
    }
}
