enum RemoteCommand {
    static func line(for command: String, stdin: String?, remoteLimit: Duration? = nil) -> String {
        let line = plainLine(for: command, stdin: stdin)
        guard let remoteLimit else { return line }
        let seconds = max(1, remoteLimit.components.seconds)
        return "if timeout -k 2 1 true 2>/dev/null; then timeout -k 2 \(seconds) /bin/sh -c \(ShellQuote.quote(line)); s=$?; "
            + "[ \"$s\" -ne 124 ] || printf '\\n\(timeoutMark)\\n' >&2; exit \"$s\"; fi\n\(line)"
    }

    static let timeoutMark = "ojito:remote-timeout"

    static func stderrWithoutTimeoutMark(_ stderr: String) -> String? {
        let mark = Array("\n\(timeoutMark)\n".utf8)
        let bytes = Array(stderr.utf8)
        guard bytes.count >= mark.count, bytes.suffix(mark.count).elementsEqual(mark) else { return nil }
        return String(decoding: bytes.dropLast(mark.count), as: UTF8.self)
    }

    private static func plainLine(for command: String, stdin: String?) -> String {
        guard let stdin else { return "{\n\(command)\n} </dev/null" }
        return "head -c \(stdin.utf8.count) | {\n\(command)\n}"
    }
}
