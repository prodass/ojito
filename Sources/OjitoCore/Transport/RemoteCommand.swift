enum RemoteCommand {
    static func line(for command: String, stdin: String?) -> String {
        guard let stdin else { return command }
        return "head -c \(stdin.utf8.count) | {\n\(command)\n}"
    }
}
