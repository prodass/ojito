import Foundation
import Testing
@testable import OjitoCore

struct ShortDirectory: ~Copyable {
    let url: URL

    init() throws {
        url = URL(filePath: NSTemporaryDirectory()).appending(path: "oj-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(returning: work()) }
    }
}

func makeOrphanSocket(at path: String) {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    _ = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    Darwin.close(fd)
}

func exitStatus(of process: Process) -> AsyncStream<Int32> {
    let (stream, continuation) = AsyncStream.makeStream(of: Int32.self, bufferingPolicy: .bufferingNewest(1))
    process.terminationHandler = { finished in
        continuation.yield(finished.terminationStatus)
        continuation.finish()
    }
    return stream
}

final class SocketClient: @unchecked Sendable {
    let fd: Int32

    init(path: String) throws {
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: path.utf8.prefix(buffer.count - 1))
        }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else {
            Darwin.close(fd)
            throw POSIXError(.ECONNREFUSED)
        }
    }

    deinit {
        Darwin.close(fd)
    }

    func send(_ text: String) {
        _ = Array(text.utf8).withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    }

    func readsEndOfStream() -> Bool {
        var byte: UInt8 = 0
        return read(fd, &byte, 1) == 0
    }

    func readLine() async -> String? {
        await offPool { self.readLineBlocking() }
    }

    func readLineBlocking() -> String? {
        var collected = Data()
        var byte: UInt8 = 0
        while read(fd, &byte, 1) == 1 {
            if byte == 0x0A { return String(decoding: collected, as: UTF8.self) }
            collected.append(byte)
        }
        return collected.isEmpty ? nil : String(decoding: collected, as: UTF8.self)
    }
}

@Suite("MCP por socket Unix")
struct AgentsMCPSocketTests {
    private struct Tools: MCPToolProvider {
        func tools() async -> [MCPTool] { [MCPTool(name: "uno", description: "", inputSchema: .object([:]))] }
        func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult {
            MCPToolResult(text: name == "grande" ? AgentsMCPSocketTests.big : "ok", isError: false)
        }
    }

    static let big = String(repeating: "0123456789abcdeñ", count: 4_200)

    private static let initialize = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#

    @Test func creaElSocket0600EnLaCarpetaYLoBorraAlCerrar() throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url)

        let attributes = try FileManager.default.attributesOfItem(atPath: listener.path)
        #expect(URL(filePath: listener.path).deletingLastPathComponent().standardizedFileURL == dir.url.standardizedFileURL)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        #expect(attributes[.type] as? FileAttributeType == .typeSocket)

        listener.close()

        #expect(!FileManager.default.fileExists(atPath: listener.path))
    }

    @Test func soltarElListenerConUnEnvioPendienteNoCuelgaNiRompe() throws {
        let dir = try ShortDirectory()
        for _ in 0..<300 {
            var listener: UnixSocketListener? = try UnixSocketListener(directory: dir.url)
            let path = try #require(listener?.path)
            listener?.send(Data("x".utf8))
            listener = nil
            #expect(!FileManager.default.fileExists(atPath: path))
        }
    }

    @Test func cadaCorridaUsaUnSocketDistinto() throws {
        let dir = try ShortDirectory()
        let first = try UnixSocketListener(directory: dir.url)
        let second = try UnixSocketListener(directory: dir.url)
        defer { first.close(); second.close() }

        #expect(first.path != second.path)
    }

    @Test func unaRutaDemasiadoLargaFallaAntesDeCrearNada() throws {
        let dir = try ShortDirectory()
        let deep = dir.url.appending(path: String(repeating: "d", count: 120), directoryHint: .isDirectory)

        #expect(throws: UnixSocketListener.Failure.pathTooLong) {
            try UnixSocketListener(directory: deep)
        }
    }

    @Test func atiendeElProtocoloPorElSocket() async throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url)
        let server = Task { await MCPServer(listener: listener, tools: Tools()).serve() }
        defer { listener.close(); server.cancel() }
        let client = try SocketClient(path: listener.path)

        client.send(Self.initialize + "\n" + #"{"jsonrpc":"2.0","method":"notifications/initialized"}"# + "\n" + #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"# + "\n")

        let lines = [try #require(await client.readLine()), try #require(await client.readLine())]
        #expect(lines.contains { $0.contains(#""id":1"#) && $0.contains("protocolVersion") })
        #expect(lines.contains { $0.contains(#""id":2"#) && $0.contains(#""name":"uno""#) })
    }

    @Test func rechazaUnaConexionDeOtroUsuario() async throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url, allowedUID: getuid() + 1)
        let server = Task { await MCPServer(listener: listener, tools: Tools()).serve() }
        defer { listener.close(); server.cancel() }
        let client = try SocketClient(path: listener.path)

        client.send(Self.initialize + "\n")

        #expect(await client.readLine() == nil)
    }

    @Test func rechazaUnaSegundaConexion() async throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url)
        let server = Task { await MCPServer(listener: listener, tools: Tools()).serve() }
        defer { listener.close(); server.cancel() }
        let first = try SocketClient(path: listener.path)
        first.send(Self.initialize + "\n")
        #expect(await first.readLine() != nil)

        let second = try? SocketClient(path: listener.path)
        second?.send(Self.initialize + "\n")

        #expect(await second?.readLine() == nil)
        first.send(#"{"jsonrpc":"2.0","id":9,"method":"ping"}"# + "\n")
        #expect(await first.readLine()?.contains(#""id":9"#) == true)
    }

    @Test func tampocoAceptaOtraConexionDespuesDeQueSeFueLaPrimera() async throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url)
        let server = Task { await MCPServer(listener: listener, tools: Tools()).serve() }
        defer { listener.close(); server.cancel() }
        var first: SocketClient? = try SocketClient(path: listener.path)
        first?.send(Self.initialize + "\n")
        #expect(await first?.readLine() != nil)
        first = nil

        let again = try? SocketClient(path: listener.path)
        again?.send(Self.initialize + "\n")

        #expect(await again?.readLine() == nil)
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: MCPBridge.netcat)))
    func elPuenteConNcHaceIdaYVuelta() async throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url)
        let server = Task { await MCPServer(listener: listener, tools: Tools()).serve() }
        defer { listener.close(); server.cancel() }
        let bridge = MCPBridge.server(socket: listener.path)
        let process = Process()
        process.executableURL = URL(filePath: bridge.command)
        process.arguments = bridge.arguments
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        let exit = exitStatus(of: process)
        try process.run()
        defer { if process.isRunning { process.terminate() } }

        try input.fileHandleForWriting.write(contentsOf: Data((Self.initialize + "\n" + #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"uno","arguments":{}}}"# + "\n").utf8))
        let reader = output.fileHandleForReading
        let received = await offPool {
            var received = Data()
            while received.filter({ $0 == 0x0A }).count < 2 {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                received.append(chunk)
            }
            return received
        }
        try input.fileHandleForWriting.close()
        for await _ in exit {}

        let lines = String(decoding: received, as: UTF8.self).split(separator: "\n")
        #expect(lines.count == 2, "\(lines)")
        #expect(lines.contains { $0.contains(#""id":1"#) && $0.contains("protocolVersion") }, "\(lines)")
        #expect(lines.contains { $0.contains(#""id":2"#) && $0.contains(#""text":"ok""#) }, "\(lines)")
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: MCPBridge.netcat)))
    func elPuenteConNcTransportaUnaRespuestaDe64KBSinCortarla() async throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url)
        let server = Task { await MCPServer(listener: listener, tools: Tools()).serve() }
        defer { listener.close(); server.cancel() }
        let bridge = MCPBridge.server(socket: listener.path)
        let process = Process()
        process.executableURL = URL(filePath: bridge.command)
        process.arguments = bridge.arguments
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        let exit = exitStatus(of: process)
        try process.run()
        defer { if process.isRunning { process.terminate() } }

        let watchdog = Task {
            try await Task.sleep(for: .seconds(10))
            process.terminate()
        }
        defer { watchdog.cancel() }
        try input.fileHandleForWriting.write(contentsOf: Data((#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"grande","arguments":{}}}"# + "\n" + #"{"jsonrpc":"2.0","id":4,"method":"ping"}"# + "\n").utf8))
        let reader = output.fileHandleForReading
        let received = await offPool {
            var received = Data()
            while received.filter({ $0 == 0x0A }).count < 2 {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                received.append(chunk)
            }
            return received
        }
        try input.fileHandleForWriting.close()
        for await _ in exit {}

        let lines = received.split(separator: 0x0A).map { Data($0) }
        #expect(lines.count == 2)
        let big = try #require(lines.first { String(decoding: $0, as: UTF8.self).contains(#""id":3"#) })
        let object = try #require(try JSONDecoder().decode(JSONValue.self, from: big).objectValue)
        let text = object["result"]?.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue
        #expect(big.count > 64 * 1024)
        #expect(text == Self.big)
        #expect(lines.contains { String(decoding: $0, as: UTF8.self).contains(#""id":4"#) })
    }

    @Test func unaLineaDeEntradaDeMasDe1MBCierraLaConexion() async throws {
        let dir = try ShortDirectory()
        let listener = try UnixSocketListener(directory: dir.url)
        defer { listener.close() }
        let client = try SocketClient(path: listener.path)
        let chunk = String(repeating: "x", count: 64 * 1024)

        let closed = await offPool {
            for _ in 0..<20 { client.send(chunk) }
            return client.readsEndOfStream()
        }
        var received = 0
        for await _ in listener.lines { received += 1 }

        #expect(closed)
        #expect(received == 0)
    }

    @Test func elSocketAparece0600EnSuRutaSinCarpetaTemporalNiTocarElUmask() throws {
        let dir = try ShortDirectory()
        let before = umask(0o022)
        umask(before)

        let listener = try UnixSocketListener(directory: dir.url)
        defer { listener.close() }
        let after = umask(0o022)
        umask(after)

        #expect(try FileManager.default.attributesOfItem(atPath: listener.path)[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.url.path) == [URL(filePath: listener.path).lastPathComponent])
        #expect(after == before)
    }

    @Test func borraSocketsHuerfanosPeroNoLosDeCorridasVivas() throws {
        let dir = try ShortDirectory()
        let live = try UnixSocketListener(directory: dir.url)
        defer { live.close() }
        let orphan = dir.url.appending(path: "mcp-0rphan00.sock").path
        let other = dir.url.appending(path: "notas.txt").path
        let staging = dir.url.appending(path: ".mcp-0rphan00")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        makeOrphanSocket(at: staging.appending(path: "s").path)
        makeOrphanSocket(at: orphan)
        try Data().write(to: URL(filePath: other))

        UnixSocketListener.removeOrphans(in: dir.url)

        #expect(!FileManager.default.fileExists(atPath: orphan))
        #expect(!FileManager.default.fileExists(atPath: staging.path))
        #expect(FileManager.default.fileExists(atPath: live.path))
        #expect(FileManager.default.fileExists(atPath: other))
    }

    @Test func elServidorMCPDelPuenteApuntaAlSocket() throws {
        let config = MCPBridge.config(socket: "/tmp/x/mcp.sock")

        let object = try #require(try JSONDecoder().decode(JSONValue.self, from: Data(config.utf8)).objectValue)
        let ojito = try #require(object["mcpServers"]?.objectValue?["ojito"]?.objectValue)
        #expect(object["mcpServers"]?.objectValue?.count == 1)
        #expect(ojito["command"] == .string("/usr/bin/nc"))
        #expect(ojito["args"] == .array([.string("-U"), .string("/tmp/x/mcp.sock")]))
    }
}
