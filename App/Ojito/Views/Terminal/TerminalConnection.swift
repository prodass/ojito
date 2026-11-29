import Foundation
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

    private(set) var phase: Phase = .connecting
    private(set) var attempt = UUID()

    @ObservationIgnored private let dialer: TerminalDialer
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var session: TerminalSession?
    @ObservationIgnored private weak var view: TerminalView?
    @ObservationIgnored private var scrollback = ScrollbackBuffer()
    @ObservationIgnored private var awaitingReplay = false
    @ObservationIgnored private var size = TerminalSize.standard

    init(dialer: TerminalDialer) {
        self.dialer = dialer
    }

    func start(_ server: ServerConfig) {
        stop()
        scrollback = ScrollbackBuffer()
        attempt = UUID()
        phase = .connecting
        task = Task { await run(server) }
    }

    func close() {
        stop()
        phase = .ended
    }

    func attach(_ view: TerminalView) {
        self.view = view
        awaitingReplay = true
    }

    func send(_ data: ArraySlice<UInt8>) {
        session?.send(Array(data))
    }

    var recentOutput: [UInt8] {
        scrollback.replay
    }

    func insert(_ insertion: TerminalInsertion) {
        guard phase == .connected, let session, !insertion.isEmpty else { return }
        session.send(insertion.bytes)
        focus()
    }

    func resize(cols: Int, rows: Int, of source: TerminalView) {
        guard source === view, cols > 0, rows > 0 else { return }
        replayIfNeeded()
        let next = TerminalSize(cols: cols, rows: rows)
        guard next != size else { return }
        size = next
        session?.resize(next)
    }

    private func stop() {
        task?.cancel()
        task = nil
        session?.close()
        session = nil
    }

    private func run(_ server: ServerConfig) async {
        let requested = size
        do {
            let session = try await dialer.open(on: server, size: requested)
            guard !Task.isCancelled else {
                session.close()
                return
            }
            self.session = session
            if size != requested { session.resize(size) }
            phase = .connected
            focus()
            for await chunk in session.output {
                guard self.session === session else { break }
                feed(chunk)
            }
            session.close()
            guard self.session === session else { return }
            self.session = nil
            phase = .ended
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(ActionFailure.message(for: error))
        }
    }

    private func feed(_ chunk: [UInt8]) {
        scrollback.append(chunk)
        guard !awaitingReplay else { return }
        view?.feed(byteArray: chunk[...])
    }

    private func replayIfNeeded() {
        guard awaitingReplay, let view else { return }
        awaitingReplay = false
        let replay = scrollback.replay
        guard !replay.isEmpty else { return }
        view.feed(byteArray: replay[...])
    }

    private func focus() {
        guard let view else { return }
        view.window?.makeFirstResponder(view)
    }
}
