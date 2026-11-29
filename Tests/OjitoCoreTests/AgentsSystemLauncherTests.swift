import Foundation
import Testing
@testable import OjitoCore

@Suite("SystemAgentLauncher")
struct AgentsSystemLauncherTests {
    private func launch(_ script: String, dir: borrowing TemporaryDirectory, input: String = "entrada\n") -> AgentLaunch {
        AgentLaunch(
            executable: URL(filePath: "/bin/sh"),
            arguments: ["-c", script],
            environment: AgentCommand.environment(home: dir.url.path, user: "demo"),
            workingDirectory: dir.url,
            input: Data(input.utf8)
        )
    }

    @Test func pasaStdinEntornoYCwdYDevuelveSalidaYExitCode() async throws {
        let dir = try TemporaryDirectory()
        let script = #"read line; printf '%s|%s|%s|%s\n' "$line" "$PATH" "$(pwd -P)" "${CLAUDECODE:-sin}"; echo falla >&2; exit 3"#
        let process = try SystemAgentLauncher().launch(launch(script, dir: dir))

        var output = Data()
        for await chunk in process.output { output.append(chunk) }
        let exit = await process.exit()

        let fields = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .newlines).split(separator: "|").map(String.init)
        #expect(fields.count == 4)
        #expect(fields.first == "entrada")
        #expect(fields.dropFirst().first == AgentCommand.path)
        #expect(fields.dropFirst(2).first.map { URL(filePath: $0).resolvingSymlinksInPath().path } == dir.url.resolvingSymlinksInPath().path)
        #expect(fields.last == "sin")
        #expect(exit.status == 3)
        #expect(exit.stderr.contains("falla"))
    }

    @Test func terminarCortaUnProcesoColgado() async throws {
        let dir = try TemporaryDirectory()
        let process = try SystemAgentLauncher().launch(launch("exec sleep 30", dir: dir))

        process.terminate()
        for await _ in process.output {}
        let exit = await process.exit()

        #expect(exit.status != 0)
    }

    @Test func siElProcesoTerminaSinLeerStdinNoCaeLaApp() async throws {
        let dir = try TemporaryDirectory()
        let big = String(repeating: "x", count: 1 << 20)
        let process = try SystemAgentLauncher().launch(launch("echo chau; exit 4", dir: dir, input: big))

        var output = Data()
        for await chunk in process.output { output.append(chunk) }
        let exit = await process.exit()

        #expect(String(decoding: output, as: UTF8.self) == "chau\n")
        #expect(exit.status == 4)
    }
}
