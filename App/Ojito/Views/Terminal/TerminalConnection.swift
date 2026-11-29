import Observation
import OjitoCore
import SwiftTerm

@MainActor
@Observable
final class TerminalConnection {
    enum Phase: Equatable {
        case connecting
        case connected
        case ended
        case failed(String)
    }

    private static let pendingLimit = 256 * 1024

    private(set) var phase: Phase = .connecting

    @ObservationIgnored private var session: TerminalSession?
    @ObservationIgnored private weak var view: TerminalView?
    @ObservationIgnored private var pending: [UInt8] = []
    @ObservationIgnored private var size = TerminalSize.standard

    func attach(_ view: TerminalView) {
        self.view = view
        guard !pending.isEmpty else { return }
        view.feed(byteArray: pending[...])
        pending = []
    }

    func run(server: ServerConfig, pool: SSHConnectionPool) async {
        phase = .connecting
        let requested = size
        do {
            let session = try await pool.openTerminal(on: server, size: requested)
            self.session = session
            if size != requested { session.resize(size) }
            phase = .connected
            focus()
            for await chunk in session.output { feed(chunk) }
            session.close()
            if self.session === session { self.session = nil }
            if !Task.isCancelled { phase = .ended }
        } catch is CancellationError {
            return
        } catch {
            phase = .failed(ActionFailure.message(for: error))
        }
    }

    func send(_ data: ArraySlice<UInt8>) {
        session?.send(Array(data))
    }

    func resize(cols: Int, rows: Int) {
        let next = TerminalSize(cols: cols, rows: rows)
        guard next != size, cols > 0, rows > 0 else { return }
        size = next
        session?.resize(next)
    }

    private func feed(_ chunk: [UInt8]) {
        if let view {
            view.feed(byteArray: chunk[...])
        } else if pending.count + chunk.count <= Self.pendingLimit {
            pending += chunk
        }
    }

    private func focus() {
        guard let view else { return }
        view.window?.makeFirstResponder(view)
    }
}
