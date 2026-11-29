protocol PTYChannel: AnyObject, Sendable {
    var output: AsyncStream<[UInt8]> { get }
    func write(_ bytes: [UInt8]) async throws
    func resize(_ size: TerminalSize) async throws
    func close() async
}
