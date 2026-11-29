extension SSHConnectionPool {
    public func openTerminal(
        on server: ServerConfig,
        size: TerminalSize,
        timeout: Duration = SSHConnectionPool.connectTimeout
    ) async throws -> TerminalSession {
        let session = try await session(for: server, ignoringBackoff: true)
        do {
            let channel = try await withDeadline(timeout, onLateSuccess: { await $0.close() }) {
                try await session.openPTY(size)
            }
            return TerminalSession(channel: channel)
        } catch let error as ActionError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ActionError.notConnected
        }
    }
}
