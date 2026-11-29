public struct TerminalSize: Hashable, Sendable {
    public var cols: Int
    public var rows: Int

    public init(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
    }

    public static let standard = TerminalSize(cols: 80, rows: 24)
}
