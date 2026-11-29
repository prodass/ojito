import Foundation
import Testing
@testable import OjitoCore

@Suite("Grabador: planes de instalación")
struct RecorderInstallerTests {
    let server = ServerConfig(name: "Fixture", host: "203.0.113.12", auth: .privateKeyInKeychain)

    @Test func muestraYEnviaElComandoExactoConScriptYTopeSoloCuandoCorresponde() async throws {
        let script = try RecorderScript.load()
        let line = try LiveFixture.texto("recorder-v1")
        let success = RecorderSSHFixture.output("\(script.hash)  /fixture/recorder.sh\n\(line)")
        let session = RecorderSSHFixture([success, success, .init(stdout: "", stderr: "", exitCode: 0)])
        let installer = RecorderInstaller(pool: session.pool())
        let install = try installer.plan(for: .install)
        let update = try installer.plan(for: .update)
        let uninstall = try installer.plan(for: .uninstall)
        let expectedInstall = try fixture("install").replacingOccurrences(of: "<expected-hash>", with: "'\(script.hash)'")
        let expectedUninstall = try fixture("uninstall")

        #expect(install.command.contains("[ \"${actual%% *}\" = '\(script.hash)' ] || { rm -f \"$dir/recorder.sh.new\"; exit 6; }"))
        #expect(install.command == expectedInstall)
        #expect(update.command == expectedInstall)
        #expect(uninstall.command == expectedUninstall)
        #expect([install.stdin, update.stdin, uninstall.stdin] == [script.text, script.text, nil])
        #expect([install, update, uninstall].allSatisfy { $0.timeout == .seconds(20) && !$0.summary.isEmpty && !$0.rollback.isEmpty })
        for plan in [install, update, uninstall] { try await installer.execute(plan, on: server) }

        let calls = await session.requests
        #expect(calls.map(\.command) == [expectedInstall, expectedInstall, expectedUninstall])
        #expect(calls.map(\.stdin) == [script.text, script.text, nil])
        #expect(calls.map(\.remoteLimit) == Array(repeating: .seconds(19), count: 3))
    }

    @Test func noAceptaCodigoDistintoDeCeroHashAjenoOMuestraInvalida() async throws {
        let hash = try RecorderScript.load().hash
        let line = try LiveFixture.texto("recorder-v1")
        let session = RecorderSSHFixture([
            .init(stdout: "\(hash)  /fixture/recorder.sh\n\(line)", stderr: "crontab de prueba", exitCode: 4),
            RecorderSSHFixture.output(String(repeating: "a", count: 64) + "  /fixture/recorder.sh\n" + line),
            RecorderSSHFixture.output("\(hash)  /fixture/recorder.sh\n1 5 2"),
        ])
        let installer = RecorderInstaller(pool: session.pool())
        let plan = try installer.plan(for: .install)
        await #expect(throws: ActionError.commandFailed(exitCode: 4, stderr: "crontab de prueba")) {
            try await installer.execute(plan, on: server)
        }
        await #expect(throws: RecorderInstaller.ValidationError.hashMismatch) {
            try await installer.execute(plan, on: server)
        }
        await #expect(throws: RecorderInstaller.ValidationError.invalidCheck) {
            try await installer.execute(plan, on: server)
        }
        #expect(await session.requests.count == 3)
    }

    private func fixture(_ command: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: "recorder-" + command, withExtension: "sh", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
    }
}

actor RecorderSSHFixture: SSHSession {
    struct Request: Sendable {
        let command: String
        let stdin: String?
        let remoteLimit: Duration?
    }

    private let replies: [CommandResult]
    private let holdAt: Int?
    private var gate: CheckedContinuation<Void, Never>?
    private var released = false
    private(set) var requests: [Request] = []
    nonisolated let isConnected = true

    init(_ replies: [CommandResult], holdAt: Int? = nil) {
        self.replies = replies
        self.holdAt = holdAt
    }

    nonisolated func pool() -> SSHConnectionPool { SSHConnectionPool(connect: { _ in self }, now: { .now }) }

    static func output(_ stdout: String) -> CommandResult { .init(stdout: stdout, stderr: "", exitCode: 0) }

    func run(_ command: String, stdin: String?, remoteLimit: Duration?) async throws -> CommandResult {
        let index = requests.count
        requests.append(.init(command: command, stdin: stdin, remoteLimit: remoteLimit))
        if index == holdAt, !released { await withCheckedContinuation { gate = $0 } }
        guard replies.indices.contains(index) else { throw ActionError.notConnected }
        return replies[index]
    }

    func release() {
        released = true
        gate?.resume()
        gate = nil
    }

    func close() { release() }
}
