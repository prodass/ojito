public struct HostKeyMismatchError: Error, Hashable, Sendable {
    public var host: String
    public var port: Int
    public var expected: String
    public var actual: String

    public init(host: String, port: Int, expected: String, actual: String) {
        self.host = host
        self.port = port
        self.expected = expected
        self.actual = actual
    }
}
