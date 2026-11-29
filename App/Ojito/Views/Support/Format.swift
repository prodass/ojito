import Foundation
import OjitoCore

enum Format {
    static let locale = Locale(identifier: "es_AR")

    private static let integer = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)).locale(locale)
    private static let oneDecimal = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(locale)
    private static let twoDecimals = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2)).locale(locale)
    private static let kibibyte = 1024.0
    private static let mebibyte = kibibyte * 1024
    private static let gibibyte = mebibyte * 1024
    private static let tebibyte = gibibyte * 1024

    static func interval(seconds: Int) -> String {
        seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min"
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))%"
    }

    static func bytes(_ value: UInt64) -> String {
        let parts = byteParts(Double(value))
        return "\(parts.value) \(parts.unit)"
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let parts = rateParts(bytesPerSecond)
        return "\(parts.value) \(parts.unit)"
    }

    static func rateParts(_ bytesPerSecond: Double) -> (value: String, unit: String) {
        let megabytes = bytesPerSecond / mebibyte
        if megabytes >= 1024 { return ((megabytes / 1024).formatted(oneDecimal), "GB/s") }
        if megabytes >= 0.1 { return (megabytes.formatted(oneDecimal), "MB/s") }
        return ((bytesPerSecond / kibibyte).formatted(integer), "KB/s")
    }

    static func uptime(_ seconds: TimeInterval) -> String {
        let days = Int(seconds / 86_400)
        if days >= 1 { return "\(days) d" }
        let hours = Int(seconds / 3_600)
        if hours >= 1 { return "\(hours) h" }
        return "\(max(0, Int(seconds / 60))) min"
    }

    static func loadAverage(_ load: LoadAverage) -> String {
        [load.one, load.five, load.fifteen].map { $0.formatted(twoDecimals) }.joined(separator: " · ")
    }

    static func diskUsage(_ disk: DiskUsage) -> String {
        let used = (Double(disk.usedBytes) / gibibyte).formatted(integer)
        let total = (Double(disk.totalBytes) / gibibyte).formatted(integer)
        return "\(used) / \(total) GB"
    }

    static func elapsed(since date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "\(seconds) s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h"
    }

    static func seconds(_ interval: Duration) -> String {
        "\(interval.timeInterval.formatted(integer)) s"
    }

    private static func byteParts(_ bytes: Double) -> (value: String, unit: String) {
        let (amount, unit): (Double, String) = switch bytes {
        case tebibyte...: (bytes / tebibyte, "TB")
        case gibibyte...: (bytes / gibibyte, "GB")
        case mebibyte...: (bytes / mebibyte, "MB")
        case 1..<mebibyte: (bytes / kibibyte, "KB")
        default: (0, "MB")
        }
        let isWhole = (amount * 10).rounded() == amount.rounded() * 10
        return (amount.formatted(amount < 10 && !isWhole ? oneDecimal : integer), unit)
    }
}
