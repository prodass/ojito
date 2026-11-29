import Foundation
import Synchronization
import Testing
@testable import OjitoCore

final class SesionGuionada: SSHSession {
    enum Paso: Sendable {
        case responde(CommandResult)
        case fallaElCanal
    }

    private struct Estado {
        var pasos: [Paso]
        var comandos: [(String, String?)] = []
        var cerrada = false
    }

    private let estado: Mutex<Estado>

    init(_ pasos: [Paso]) {
        estado = Mutex(Estado(pasos: pasos))
    }

    convenience init(salidas: [String]) {
        self.init(salidas.map { .responde(CommandResult(stdout: $0, stderr: "", exitCode: 0)) })
    }

    var isConnected: Bool { estado.withLock { !$0.cerrada } }
    var cerrada: Bool { estado.withLock { $0.cerrada } }
    var comandos: [String] { estado.withLock { $0.comandos.map(\.0) } }
    var entradas: [String?] { estado.withLock { $0.comandos.map(\.1) } }

    func run(_ command: String, stdin: String?, remoteLimit: Duration?) async throws -> CommandResult {
        let paso = estado.withLock { estado -> Paso? in
            estado.comandos.append((command, stdin))
            return estado.pasos.isEmpty ? nil : estado.pasos.removeFirst()
        }
        switch paso {
        case .responde(let resultado):
            return resultado
        case .fallaElCanal, nil:
            throw FallaDeTransporte()
        }
    }

    func close() async {
        estado.withLock { $0.cerrada = true }
    }
}

final class ConectorGuionado: Sendable {
    enum Respuesta: Sendable {
        case sesion(SesionGuionada)
        case error(any Error & Sendable)
    }

    private let respuestas: Mutex<[Respuesta]>
    private let cuenta = Mutex(0)

    init(_ respuestas: [Respuesta]) {
        self.respuestas = Mutex(respuestas)
    }

    var intentos: Int { cuenta.withLock { $0 } }

    func pool() -> SSHConnectionPool {
        SSHConnectionPool(connect: { try await self.connect($0) }, now: { .now })
    }

    private func connect(_ server: ServerConfig) async throws -> any SSHSession {
        cuenta.withLock { $0 += 1 }
        let respuesta = respuestas.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        switch respuesta {
        case .sesion(let sesion): return sesion
        case .error(let error): throw error
        case nil: throw FallaDeTransporte()
        }
    }
}

final class ProveedorFalso: ProviderClient {
    let kind = ProviderKind.hetzner
    private let reinicios = Mutex<[ProviderRef]>([])

    var reiniciados: [ProviderRef] { reinicios.withLock { $0 } }

    func machineState(_ ref: ProviderRef) async throws -> ProviderMachineState { ProviderMachineState(power: .running) }
    func powerOn(_ ref: ProviderRef) async throws {}
    func powerOff(_ ref: ProviderRef) async throws {}
    func reboot(_ ref: ProviderRef) async throws { reinicios.withLock { $0.append(ref) } }
}

enum LiveFixture {
    static func texto(_ nombre: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: nombre, withExtension: "txt", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }
}

final class RelojFalso: Sendable {
    private let fecha = Mutex(Date(timeIntervalSince1970: 1_800_000_000))

    func ahora() -> Date { fecha.withLock { $0 } }
    func avanzar(_ segundos: TimeInterval) { fecha.withLock { $0 += segundos } }
}

func resultado(_ stdout: String = "", stderr: String = "", codigo: Int = 0) -> SesionGuionada.Paso {
    .responde(CommandResult(stdout: stdout, stderr: stderr, exitCode: codigo))
}
