import Foundation

actor MCPServer {
    private let listener: UnixSocketListener
    private let tools: any MCPToolProvider

    init(listener: UnixSocketListener, tools: any MCPToolProvider) {
        self.listener = listener
        self.tools = tools
    }

    func serve() async {
        let listener = listener
        let tools = tools
        await withTaskGroup(of: Void.self) { group in
            for await line in listener.lines {
                group.addTask {
                    if let response = await MCPProtocol.response(to: line, tools: tools) {
                        listener.send(response)
                    }
                }
            }
            group.cancelAll()
        }
    }
}

enum MCPBridge {
    static let netcat = "/usr/bin/nc"
    static let serverName = "ojito"

    static func server(socket path: String) -> (command: String, arguments: [String]) {
        (netcat, ["-U", path])
    }

    static func config(socket path: String) -> String {
        let bridge = server(socket: path)
        return JSONValue.object(["mcpServers": .object([
            serverName: .object(["command": .string(bridge.command), "args": .array(bridge.arguments.map(JSONValue.string))]),
        ])]).compactText
    }
}
