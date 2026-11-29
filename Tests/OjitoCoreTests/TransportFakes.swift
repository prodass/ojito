import Foundation
import Synchronization
@testable import OjitoCore

struct FallaDeTransporte: Error {}

final class FakeSession: SSHSession {
    enum Comportamiento: Sendable {
        case responde(CommandResult)
        case seCuelga
        case fallaElCanal
        case seCuelgaCon(String)
        case fallaCon(String)
    }

    private struct Estado {
        var conectada = true
        var cerrada = false
        var comandos: [(String, String?)] = []
        var topes: [Duration?] = []
        var pedidosDePTY = 0
    }

    private let estado = Mutex(Estado())
    private let comportamiento: Comportamiento
    private let pty: FakePTY
    private let compuertaPTY: Compuerta?
    private let fallaDelPTY: (any Error & Sendable)?
    private let alCorrer: @Sendable () -> Void

    init(
        _ comportamiento: Comportamiento = .responde(CommandResult(stdout: "ok", stderr: "", exitCode: 0)),
        alCorrer: @escaping @Sendable () -> Void = {},
        pty: FakePTY = FakePTY(),
        compuertaPTY: Compuerta? = nil,
        fallaDelPTY: (any Error & Sendable)? = nil
    ) {
        self.comportamiento = comportamiento
        self.pty = pty
        self.compuertaPTY = compuertaPTY
        self.fallaDelPTY = fallaDelPTY
        self.alCorrer = alCorrer
    }

    var isConnected: Bool { estado.withLock { $0.conectada && !$0.cerrada } }
    var cerrada: Bool { estado.withLock { $0.cerrada } }
    var comandos: [(String, String?)] { estado.withLock { $0.comandos } }
    var topes: [Duration?] { estado.withLock { $0.topes } }
    var pedidosDePTY: Int { estado.withLock { $0.pedidosDePTY } }

    func caer() { estado.withLock { $0.conectada = false } }

    func run(_ command: String, stdin: String?, remoteLimit: Duration?) async throws -> CommandResult {
        estado.withLock {
            $0.comandos.append((command, stdin))
            $0.topes.append(remoteLimit)
        }
        alCorrer()
        switch comportamiento {
        case .responde(let resultado):
            return resultado
        case .seCuelga:
            try await Task.sleep(for: .seconds(60))
            return CommandResult(stdout: "", stderr: "", exitCode: 0)
        case .fallaElCanal:
            throw FallaDeTransporte()
        case .seCuelgaCon(let lento):
            guard command == lento else { return CommandResult(stdout: "ok", stderr: "", exitCode: 0) }
            try await Task.sleep(for: .seconds(60))
            return CommandResult(stdout: "", stderr: "", exitCode: 0)
        case .fallaCon(let roto):
            guard command == roto else { return CommandResult(stdout: "ok", stderr: "", exitCode: 0) }
            throw FallaDeTransporte()
        }
    }

    func openPTY(_ size: TerminalSize) async throws -> any PTYChannel {
        estado.withLock { $0.pedidosDePTY += 1 }
        await compuertaPTY?.esperar()
        if let fallaDelPTY { throw fallaDelPTY }
        pty.abrir(size)
        return pty
    }

    func close() async {
        estado.withLock { $0.cerrada = true }
    }
}

final class FakePTY: PTYChannel {
    enum Evento: Equatable, Sendable {
        case escribe(String)
        case redimensiona(TerminalSize)
    }

    private struct Estado {
        var tamanoInicial: TerminalSize?
        var eventos: [Evento] = []
        var cierres = 0
    }

    let output: AsyncStream<[UInt8]>
    private let salida: AsyncStream<[UInt8]>.Continuation
    private let estado = Mutex(Estado())

    init() {
        (output, salida) = AsyncStream.makeStream()
    }

    var tamanoInicial: TerminalSize? { estado.withLock { $0.tamanoInicial } }
    var eventos: [Evento] { estado.withLock { $0.eventos } }
    var cerrado: Bool { estado.withLock { $0.cierres > 0 } }

    func abrir(_ size: TerminalSize) {
        estado.withLock { $0.tamanoInicial = size }
    }

    func emitir(_ texto: String) {
        salida.yield(Array(texto.utf8))
    }

    func terminarRemoto() {
        salida.finish()
    }

    func write(_ bytes: [UInt8]) async throws {
        estado.withLock { $0.eventos.append(.escribe(String(decoding: bytes, as: UTF8.self))) }
    }

    func resize(_ size: TerminalSize) async throws {
        estado.withLock { $0.eventos.append(.redimensiona(size)) }
    }

    func close() async {
        estado.withLock { $0.cierres += 1 }
        salida.finish()
    }
}

final class FakeConnector: Sendable {
    enum Respuesta: Sendable {
        case sesion(FakeSession)
        case error(any Error & Sendable)
    }

    private struct Estado {
        var respuestas: [Respuesta]
        var intentos: [ServerConfig] = []
        var sesiones: [FakeSession] = []
    }

    private let estado: Mutex<Estado>
    private let demora: Duration

    init(_ respuestas: [Respuesta] = [], demora: Duration = .zero) {
        estado = Mutex(Estado(respuestas: respuestas))
        self.demora = demora
    }

    var intentos: Int { estado.withLock { $0.intentos.count } }
    var sesiones: [FakeSession] { estado.withLock { $0.sesiones } }

    func encolar(_ respuesta: Respuesta) {
        estado.withLock { $0.respuestas.append(respuesta) }
    }

    func connect(_ server: ServerConfig) async throws -> any SSHSession {
        if demora > .zero { try await Task.sleep(for: demora) }
        let respuesta = estado.withLock { estado -> Respuesta in
            estado.intentos.append(server)
            let siguiente = estado.respuestas.isEmpty ? .sesion(FakeSession()) : estado.respuestas.removeFirst()
            if case .sesion(let sesion) = siguiente { estado.sesiones.append(sesion) }
            return siguiente
        }
        switch respuesta {
        case .sesion(let sesion): return sesion
        case .error(let error): throw error
        }
    }
}

final class FakeClock: Sendable {
    private let instante = Mutex(ContinuousClock.now)

    func now() -> ContinuousClock.Instant { instante.withLock { $0 } }
    func avanzar(_ duracion: Duration) { instante.withLock { $0 += duracion } }
}

extension ServerConfig {
    static func prueba(host: String = "203.0.113.10") -> ServerConfig {
        ServerConfig(name: "prueba", host: host, auth: .password)
    }
}

final class Compuerta: Sendable {
    private struct Estado {
        var abierta = false
        var esperando: [CheckedContinuation<Void, Never>] = []
    }

    private let estado = Mutex(Estado())

    func esperar() async {
        await withCheckedContinuation { continuacion in
            let abierta = estado.withLock { estado -> Bool in
                if !estado.abierta { estado.esperando.append(continuacion) }
                return estado.abierta
            }
            if abierta { continuacion.resume() }
        }
    }

    func abrir() {
        let esperando = estado.withLock { estado -> [CheckedContinuation<Void, Never>] in
            estado.abierta = true
            defer { estado.esperando = [] }
            return estado.esperando
        }
        esperando.forEach { $0.resume() }
    }
}

func eventualmente(_ condicion: () -> Bool) async -> Bool {
    for _ in 0..<200 {
        if condicion() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condicion()
}

final class SesionDeShellLocal: SSHSession {
    private let path: String
    private let alCorrer: @Sendable () -> Void

    init(path: String, alCorrer: @escaping @Sendable () -> Void) {
        self.path = path
        self.alCorrer = alCorrer
    }

    var isConnected: Bool { true }

    func run(_ command: String, stdin: String?, remoteLimit: Duration?) async throws -> CommandResult {
        let proceso = Process()
        proceso.executableURL = URL(filePath: "/bin/sh")
        proceso.arguments = ["-c", RemoteCommand.line(for: command, stdin: stdin, remoteLimit: remoteLimit)]
        proceso.environment = ["PATH": path]
        let salida = Pipe()
        let errores = Pipe()
        proceso.standardInput = FileHandle.nullDevice
        proceso.standardOutput = salida
        proceso.standardError = errores
        try proceso.run()
        let datos = salida.fileHandleForReading.readDataToEndOfFile()
        let diagnostico = errores.fileHandleForReading.readDataToEndOfFile()
        proceso.waitUntilExit()
        alCorrer()
        return CommandResult(stdout: String(decoding: datos, as: UTF8.self),
                             stderr: String(decoding: diagnostico, as: UTF8.self),
                             exitCode: Int(proceso.terminationStatus))
    }

    func openPTY(_ size: TerminalSize) async throws -> any PTYChannel { throw ActionError.notConnected }

    func close() async {}
}

struct DirectorioDeHerramientas {
    let url = FileManager.default.temporaryDirectory.appending(path: "ojito-tests-\(UUID().uuidString)")
    var path: String { url.path(percentEncoded: false) }

    init(_ herramientas: [String]) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for herramienta in herramientas {
            try FileManager.default.createSymbolicLink(at: url.appending(path: URL(filePath: herramienta).lastPathComponent),
                                                       withDestinationURL: URL(filePath: herramienta))
        }
    }

    func limpiar() { try? FileManager.default.removeItem(at: url) }
}
