public struct CommandResult: Hashable, Sendable {
    public var stdout: String
    public var stderr: String
    public var exitCode: Int

    public init(stdout: String, stderr: String, exitCode: Int) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }
}
