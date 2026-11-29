import Foundation
import Testing
@testable import OjitoCore

@Suite("Panel del agente")
struct AgentsPanelTests {
    private func server() -> ServerConfig {
        ServerConfig(name: "api-prod", host: "203.0.113.10", port: 2222, username: "deployer",
                     auth: .privateKeyFile(path: "/Users/demo/.ssh/id_prod"))
    }

    @Test func unComandoLimpioSeInsertaTalCual() {
        let insertion = TerminalInsertion(command: "docker logs --tail 50 api")

        #expect(insertion.text == "docker logs --tail 50 api")
        #expect(!insertion.wasAltered)
        #expect(insertion.bytes == Array("docker logs --tail 50 api".utf8))
    }

    @Test func losSaltosDeLineaYRetornosSeVuelvenEspaciosYSeAvisa() {
        let insertion = TerminalInsertion(command: "ls -la\nrm -rf /tmp/x\r\n")

        #expect(insertion.text == "ls -la rm -rf /tmp/x")
        #expect(insertion.wasAltered)
        #expect(!insertion.bytes.contains(0x0A))
        #expect(!insertion.bytes.contains(0x0D))
    }

    @Test func seSacanCaracteresDeControlYEscapes() {
        let insertion = TerminalInsertion(command: "echo hola\u{1B}[2J\u{07}\u{00}\u{7F}\u{08} chau\u{0B}\u{0C}\u{85}\u{2028}fin")

        #expect(insertion.wasAltered)
        #expect(insertion.text.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && !(0x80...0x9F).contains($0.value) })
        #expect(insertion.text == "echo hola[2J chau fin")
    }

    @Test func seSacanBidiInvisiblesYRellenos() {
        let command = "ls\u{202E}txt.sh\u{200B}\u{2066}\u{2069}\u{FEFF}\u{3164}\u{00A0}x"
        let insertion = TerminalInsertion(command: command)

        #expect(insertion.wasAltered)
        #expect(insertion.text == "lstxt.sh x")
    }

    @Test func soloEspaciosDeMasEnLosBordesNoCuentanComoAlteracion() {
        let insertion = TerminalInsertion(command: "  uptime  ")

        #expect(insertion.text == "uptime")
        #expect(!insertion.wasAltered)
    }

    @Test func unComandoQueQuedaVacioNoSeInserta() {
        #expect(TerminalInsertion(command: "\n\r\u{200B}").isEmpty)
        #expect(!TerminalInsertion(command: "df -h").isEmpty)
    }

    @Test func elHistorialQuedaAcotadoALasUltimasSeisPreguntas() {
        let turns = (1...9).map { AgentTurn(question: "pregunta \($0)", answer: "respuesta \($0)") }

        let recent = AgentConversation.recent(turns)

        #expect(AgentConversation.turnLimit == 6)
        #expect(recent.map(\.question) == (4...9).map { "pregunta \($0)" })
        #expect(AgentConversation.recent(Array(turns.prefix(2))).count == 2)
    }

    @Test func elMensajeLlevaContextoHistorialAcotadoYPregunta() {
        let turns = (1...8).map { AgentTurn(question: "pregunta \($0)", answer: "respuesta \($0)") }

        let message = AgentConversation.message(context: "Servidor: api-prod", history: turns, terminal: nil,
                                                question: "¿Y ahora?", server: server())

        #expect(message.hasPrefix("Servidor: api-prod"))
        #expect(!message.contains("pregunta 2\n"))
        #expect(message.contains("Pregunta: pregunta 3\nRespuesta: respuesta 3"))
        #expect(message.contains("Pregunta: pregunta 8\nRespuesta: respuesta 8"))
        #expect(message.hasSuffix("Pregunta del usuario: ¿Y ahora?"))
        #expect(!message.contains("Salida reciente de la terminal"))
    }

    @Test func laPrimeraPreguntaNoLlevaConversacionAnterior() {
        let message = AgentConversation.message(context: "ctx", history: [], terminal: nil, question: "hola", server: server())

        #expect(message == "ctx\n\nPregunta del usuario: hola")
    }

    @Test func laPreguntaYElHistorialPasanPorElFiltroDePrivacidad() {
        let message = AgentConversation.message(
            context: "ctx",
            history: [AgentTurn(question: "entré como deployer a 203.0.113.10", answer: "ok")],
            terminal: "deployer@api:~$ ping 198.51.100.7",
            question: "¿qué pasa en 203.0.113.10?",
            server: server()
        )

        #expect(!message.contains("203.0.113.10"))
        #expect(!message.contains("198.51.100.7"))
        #expect(!message.contains("deployer"))
        #expect(message.contains("Salida reciente de la terminal"))
    }

    @Test func laRespuestaSeResumeParaElHistorial() {
        let answer = AgentAnswer.findings([
            AgentFinding(finding: "Disco lleno", evidence: "95 %", action: "Limpiá logs", risk: .high, command: "du -sh /var/log"),
        ])

        #expect(AgentConversation.summary(of: answer) == "- Disco lleno (riesgo high). Evidencia: 95 %. Acción: Limpiá logs. Comando: du -sh /var/log")
        #expect(AgentConversation.summary(of: .text("hola")) == "hola")
    }

    @Test func elHallazgoAceptaUnComandoOpcional() {
        let text = #"{"findings":[{"finding":"a","evidence":"b","action":"c","risk":"low","command":"df -h"},{"finding":"d","command":"  "}]}"#

        guard case .findings(let findings) = AgentAnswer.parse(text) else {
            Issue.record("no parseó hallazgos")
            return
        }
        #expect(findings[0].command == "df -h")
        #expect(findings[1].command == nil)
    }

    @Test func elScrollbackSaleSinEscapesNiControlYConRetornoDeCarro() {
        let raw = "\u{1B}[1;32mdeployer@api\u{1B}[0m:~$ ls\r\nuno  dos\r\nbajando 10%\rbajando 100%\r\n\u{1B}]0;titulo\u{07}fin\u{202E}x\u{08}y\r\n"

        let text = TerminalTranscript.recentText(Array(raw.utf8), server: server())

        #expect(text == "[oculto]@api:~$ ls\nuno  dos\nbajando 100%\nfiny")
    }

    @Test func elScrollbackSeAcotaALasUltimasLineas() {
        let raw = (1...300).map { "linea \($0)" }.joined(separator: "\r\n") + "\r\n"

        let text = TerminalTranscript.recentText(Array(raw.utf8), server: server())
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)

        #expect(TerminalTranscript.lineLimit == 200)
        #expect(lines.count == 200)
        #expect(lines.first == "linea 101")
        #expect(lines.last == "linea 300")
    }

    @Test func elScrollbackPasaPorElFiltroDePrivacidad() {
        let raw = "ssh deployer@203.0.113.10 desde 2001:db8::10 con /Users/demo/.ssh/id_prod\r\n"

        let text = TerminalTranscript.recentText(Array(raw.utf8), server: server())

        for secret in ["deployer", "203.0.113.10", "2001:db8::10", "id_prod"] {
            #expect(!text.contains(secret), "se filtró \(secret)")
        }
    }

    @Test func elScrollbackRecortadoDescartaLaPrimeraLineaParcial() {
        let raw = Array(("x".repeated(TerminalTranscript.byteWindow) + "\r\nlinea buena\r\n").utf8)

        let text = TerminalTranscript.recentText(raw, server: server())

        #expect(text == "linea buena")
    }

    @Test func unScrollbackVacioDaTextoVacio() {
        #expect(TerminalTranscript.recentText([], server: server()).isEmpty)
        #expect(TerminalTranscript.recentText(Array("\r\n\r\n".utf8), server: server()).isEmpty)
    }

    @Test func elComandoDelUsuarioPasaPorLaValidacionDeIA2() {
        #expect(OperatorRequest.command("df -h") == .runCommand("df -h"))
        #expect(OperatorRequest.command("ls\u{202E}x") == nil)
        #expect(OperatorRequest.command("   ") == nil)
    }

    @Test func laAprobacionDelUsuarioSeDistingueDeLaDelAgente() {
        let approval = OperatorApproval(serverName: "api-prod", request: .runCommand("uptime"), requestedByUser: true)

        #expect(approval.requestedByUser)
        #expect(!OperatorApproval(serverName: "api-prod", request: .runCommand("uptime")).requestedByUser)
    }

    @Test func laSalidaDelComandoDelUsuarioSeAcota() {
        let long = String(repeating: "a", count: OperatorStep.previewLimit + 50)

        let step = OperatorStep.userCommand("cat x", output: OperatorOutput(text: long, exitCode: 2))

        #expect(step.request == .runCommand("cat x"))
        #expect(step.failed)
        #expect(step.output.hasSuffix("…"))
        #expect(step.output.utf8.count <= OperatorStep.previewLimit + 4)
        #expect(!OperatorStep.userCommand("true", output: OperatorOutput(text: "", exitCode: 0)).failed)
    }

    @Test func elPromptDelPanelPideComandosOpcionales() {
        #expect(AgentPrompt.conversation.contains(#""command""#))
        #expect(AgentPrompt.conversation.contains("conversación anterior"))
    }
}

private extension String {
    func repeated(_ count: Int) -> String {
        String(repeating: self, count: count)
    }
}
