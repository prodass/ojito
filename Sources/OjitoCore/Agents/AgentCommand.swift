import Foundation

public enum AgentCommand {
    public static let model = "sonnet"
    public static let path = "/usr/bin:/bin:/usr/sbin:/sbin"
    public static let language = "en_US.UTF-8"

    public static func arguments(systemPrompt: String) -> [String] {
        [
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
            "--model", model,
            "--system-prompt", systemPrompt,
        ]
    }

    public static let maxOperatorTurns = 12
    public static let approvalTool = AgentInit.operatorToolPrefix + OperatorToolbox.approveTool

    public static func operatorArguments(systemPrompt: String, mcpConfig: String) -> [String] {
        arguments(systemPrompt: systemPrompt) + [
            "--mcp-config", mcpConfig,
            "--permission-prompt-tool", approvalTool,
            "--allowedTools", OperatorToolbox.readOnlyTools.map { AgentInit.operatorToolPrefix + $0 }.joined(separator: ","),
            "--max-turns", String(maxOperatorTurns),
        ]
    }

    public static func environment(
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        user: String = NSUserName()
    ) -> [String: String] {
        ["HOME": home, "USER": user, "LOGNAME": user, "LANG": language, "PATH": path]
    }

    public static func input(_ context: String) -> Data {
        let line: [String: Any] = ["type": "user", "message": ["role": "user", "content": context]]
        let data = (try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return data + Data("\n".utf8)
    }
}
