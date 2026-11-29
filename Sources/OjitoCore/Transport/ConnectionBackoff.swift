enum ConnectionBackoff {
    static let maximumSeconds = 30

    static func delay(afterFailures failures: Int) -> Duration {
        let exponent = min(max(failures - 1, 0), 5)
        return .seconds(min(1 << exponent, maximumSeconds))
    }
}
