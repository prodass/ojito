import Citadel
import NIOCore
import NIOSSH
import Synchronization

extension CitadelSession {
    func openPTY(_ size: TerminalSize) async throws -> any PTYChannel {
        let request = SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true,
            term: CitadelPTY.term,
            terminalCharacterWidth: size.cols,
            terminalRowHeight: size.rows,
            terminalPixelWidth: 0,
            terminalPixelHeight: 0,
            terminalModes: SSHTerminalModes([:])
        )
        let pty = CitadelPTY()
        let client = self.client
        pty.attach(Task {
            do {
                try await client.withPTY(request) { inbound, outbound in
                    pty.opened(outbound)
                    await pty.pump(inbound)
                }
            } catch {
                pty.failed(error)
            }
            pty.finishOutput()
        })
        do {
            return try await pty.ready()
        } catch {
            await pty.close()
            throw error
        }
    }
}

final class CitadelPTY: PTYChannel {
    static let term = "xterm-256color"

    private struct Writer: @unchecked Sendable {
        let base: TTYStdinWriter
    }

    private struct State {
        var task: Task<Void, Never>?
        var closed = false
        var writer: Writer?
        var opening: CheckedContinuation<Void, any Error>?
        var openResult: Result<Void, any Error>?
    }

    let output: AsyncStream<[UInt8]>
    private let sink: AsyncStream<[UInt8]>.Continuation
    private let state = Mutex(State())

    init() {
        (output, sink) = AsyncStream.makeStream()
    }

    func attach(_ task: Task<Void, Never>) {
        let closed = state.withLock { state in
            state.task = task
            return state.closed
        }
        if closed { task.cancel() }
    }

    func ready() async throws -> CitadelPTY {
        try await withCheckedThrowingContinuation { continuation in
            let result = state.withLock { state -> Result<Void, any Error>? in
                if state.openResult == nil { state.opening = continuation }
                return state.openResult
            }
            if let result { continuation.resume(with: result) }
        }
        return self
    }

    func opened(_ writer: TTYStdinWriter) {
        resolveOpening(.success(()), writer: Writer(base: writer))
    }

    func failed(_ error: any Error) {
        resolveOpening(.failure(error), writer: nil)
    }

    func pump(_ inbound: TTYOutput) async {
        do {
            for try await chunk in inbound {
                switch chunk {
                case .stdout(let buffer), .stderr(let buffer):
                    sink.yield(Array(buffer: buffer))
                }
            }
        } catch {
            return
        }
    }

    func finishOutput() {
        sink.finish()
    }

    func write(_ bytes: [UInt8]) async throws {
        try await currentWriter().base.write(ByteBuffer(bytes: bytes))
    }

    func resize(_ size: TerminalSize) async throws {
        try await currentWriter().base.changeSize(cols: size.cols, rows: size.rows, pixelWidth: 0, pixelHeight: 0)
    }

    func close() async {
        let task = state.withLock { state in
            state.closed = true
            state.writer = nil
            return state.task
        }
        task?.cancel()
        sink.finish()
    }

    private func currentWriter() throws -> Writer {
        guard let writer = state.withLock({ $0.writer }) else { throw ActionError.notConnected }
        return writer
    }

    private func resolveOpening(_ result: Result<Void, any Error>, writer: Writer?) {
        let continuation = state.withLock { state -> CheckedContinuation<Void, any Error>? in
            guard state.openResult == nil else { return nil }
            state.openResult = result
            if !state.closed { state.writer = writer }
            defer { state.opening = nil }
            return state.opening
        }
        continuation?.resume(with: result)
    }
}
