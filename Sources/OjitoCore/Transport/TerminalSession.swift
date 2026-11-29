public final class TerminalSession: Sendable {
    private enum Command: Sendable {
        case write([UInt8])
        case resize(TerminalSize)
    }

    public let output: AsyncStream<[UInt8]>
    private let commands: AsyncStream<Command>.Continuation

    init(channel: any PTYChannel, connection: (any SSHSession)? = nil) {
        output = channel.output
        let (stream, commands) = AsyncStream.makeStream(of: Command.self)
        self.commands = commands
        Task {
            for await command in stream {
                do {
                    switch command {
                    case .write(let bytes): try await channel.write(bytes)
                    case .resize(let size): try await channel.resize(size)
                    }
                } catch {
                    break
                }
            }
            commands.finish()
            await channel.close()
            await connection?.close()
        }
    }

    deinit {
        commands.finish()
    }

    public func send(_ bytes: [UInt8]) {
        commands.yield(.write(bytes))
    }

    public func resize(_ size: TerminalSize) {
        commands.yield(.resize(size))
    }

    public func close() {
        commands.finish()
    }
}
