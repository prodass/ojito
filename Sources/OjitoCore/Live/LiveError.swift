enum LiveError {
    static func mapped(_ error: any Error) -> any Error {
        guard let mismatch = error as? HostKeyMismatchError else { return error }
        return ActionError.hostKeyChanged(host: mismatch.host, expected: mismatch.expected, actual: mismatch.actual)
    }
}
