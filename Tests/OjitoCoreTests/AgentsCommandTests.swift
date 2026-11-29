import Foundation
import Testing
@testable import OjitoCore

@Suite("AgentCommand")
struct AgentsCommandTests {
    @Test func losArgumentosSonExactamenteLosDelComandoAisladoDeIA0() {
        #expect(AgentCommand.arguments(systemPrompt: "PROMPT") == [
            "-p",
            "--tools", "",
            "--output-format", "stream-json",
            "--input-format", "stream-json",
            "--verbose",
            "--no-session-persistence",
            "--setting-sources", "",
            "--strict-mcp-config",
            "--disable-slash-commands",
            "--permission-mode", "default",
            "--model", "sonnet",
            "--system-prompt", "PROMPT",
        ])
    }

    @Test func nuncaUsaBareNiSaltaPermisos() {
        let arguments = AgentCommand.arguments(systemPrompt: AgentPrompt.system)

        #expect(!arguments.contains("--bare"))
        #expect(!arguments.contains("--dangerously-skip-permissions"))
        #expect(!arguments.contains("--mcp-config"))
        #expect(!arguments.contains { $0.hasPrefix("--allowed") })
    }

    @Test func elEntornoEsMinimoYExplicito() {
        let environment = AgentCommand.environment(home: "/Users/demo", user: "demo")

        #expect(environment == [
            "HOME": "/Users/demo",
            "USER": "demo",
            "LOGNAME": "demo",
            "LANG": "en_US.UTF-8",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ])
    }

    @Test func elEntornoPorDefectoNoHeredaElDeLaApp() {
        let environment = AgentCommand.environment()

        #expect(Set(environment.keys) == ["HOME", "USER", "LOGNAME", "LANG", "PATH"])
        #expect(environment["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin")
        #expect(environment["HOME"]?.isEmpty == false)
    }

    @Test func laEntradaEsUnaLineaStreamJSONDeUsuario() throws {
        let input = AgentCommand.input("hola \"mundo\"\nfin")
        let text = try #require(String(data: input, encoding: .utf8))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.dropLast().utf8)) as? [String: Any])
        let message = try #require(object["message"] as? [String: Any])

        #expect(text.hasSuffix("\n"))
        #expect(text.dropLast().contains("\n") == false)
        #expect(object["type"] as? String == "user")
        #expect(message["role"] as? String == "user")
        #expect(message["content"] as? String == "hola \"mundo\"\nfin")
    }

    @Test func elPromptPideElFormatoFijoEnJSON() {
        for key in ["findings", "finding", "evidence", "action", "risk"] {
            #expect(AgentPrompt.system.contains("\"\(key)\""))
        }
    }
}
