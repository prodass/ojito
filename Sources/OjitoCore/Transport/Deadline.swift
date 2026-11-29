import Synchronization

func withDeadline<T: Sendable>(
    _ timeout: Duration,
    onTimeout: @escaping @Sendable () async -> Void = {},
    onLateSuccess: @escaping @Sendable (T) async -> Void = { _ in },
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let race = DeadlineRace<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            race.start(continuation, timeout: timeout, onTimeout: onTimeout, onLateSuccess: onLateSuccess, operation: operation)
        }
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

private final class DeadlineRace<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, any Error>?
        var outcome: Result<T, any Error>?
        var tasks: [Task<Void, Never>] = []
    }

    private let state = Mutex(State())

    func start(
        _ continuation: CheckedContinuation<T, any Error>,
        timeout: Duration,
        onTimeout: @escaping @Sendable () async -> Void,
        onLateSuccess: @escaping @Sendable (T) async -> Void,
        operation: @escaping @Sendable () async throws -> T
    ) {
        let work = Task {
            do {
                let value = try await operation()
                if !self.finish(.success(value)) {
                    await onLateSuccess(value)
                }
            } catch {
                self.finish(.failure(error))
            }
        }
        let timer = Task {
            guard (try? await Task.sleep(for: timeout)) != nil else { return }
            if self.finish(.failure(ActionError.timeout), cancellingTimer: false) {
                await onTimeout()
            }
        }
        let earlyOutcome = state.withLock { state -> Result<T, any Error>? in
            state.tasks = [work, timer]
            guard let outcome = state.outcome else {
                state.continuation = continuation
                return nil
            }
            return outcome
        }
        if let earlyOutcome {
            work.cancel()
            timer.cancel()
            continuation.resume(with: earlyOutcome)
        }
    }

    @discardableResult
    func finish(_ outcome: Result<T, any Error>, cancellingTimer: Bool = true) -> Bool {
        let claimed = state.withLock { state -> (CheckedContinuation<T, any Error>?, [Task<Void, Never>])? in
            guard state.outcome == nil else { return nil }
            state.outcome = outcome
            defer { state.continuation = nil }
            return (state.continuation, state.tasks)
        }
        guard let (continuation, tasks) = claimed else { return false }
        if case .failure = outcome { tasks.first?.cancel() }
        if cancellingTimer { tasks.last?.cancel() }
        continuation?.resume(with: outcome)
        return true
    }
}
