enum RemoteCommand {
    static func line(for command: String, stdin: String?, remoteLimit: Duration? = nil) -> String {
        let line = plainLine(for: command, stdin: stdin)
        guard let remoteLimit else { return line }
        let seconds = max(1, remoteLimit.components.seconds)
        return "if timeout -k 2 1 true 2>/dev/null; then set -- timeout -k 2 \(seconds); fi\nexec \"$@\" sh -c \(ShellQuote.quote(line))"
    }

    private static func plainLine(for command: String, stdin: String?) -> String {
        guard let stdin else { return "{\n\(command)\n} </dev/null" }
        return "head -c \(stdin.utf8.count) | {\n\(command)\n}"
    }
}
