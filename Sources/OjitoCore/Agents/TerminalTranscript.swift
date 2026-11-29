public enum TerminalTranscript {
    public static let lineLimit = 200
    public static let byteWindow = 128 * 1024
    static let textLimit = 16_000

    public static func recentText(_ bytes: [UInt8], server: ServerConfig, lines: Int = lineLimit) -> String {
        let truncated = bytes.count > byteWindow
        let window = truncated ? Array(bytes.suffix(byteWindow)) : bytes
        var rows = split(String(decoding: window, as: UTF8.self))
        if truncated, !rows.isEmpty { rows.removeFirst() }
        let visible = rows.map { $0.replacing(#/\s+$/#, with: "") }
        let trimmed = visible.reversed().drop { $0.isEmpty }.reversed().drop { $0.isEmpty }
        let text = AgentContext.redact(trimmed.suffix(lines).joined(separator: "\n"), for: server)
        return tail(text)
    }

    private static func split(_ text: String) -> [String] {
        var lines: [String] = []
        var line = String.UnicodeScalarView()
        var returned = false
        var scalars = text.unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            switch scalar {
            case "\u{1B}":
                skipEscape(&scalars)
            case "\n":
                lines.append(String(line))
                line = String.UnicodeScalarView()
                returned = false
            case "\r":
                returned = true
            case "\u{08}":
                if !line.isEmpty { line.removeLast() }
            default:
                guard isPrintable(scalar) || scalar == "\t" else { continue }
                if returned {
                    line = String.UnicodeScalarView()
                    returned = false
                }
                line.append(scalar == "\t" ? " " : scalar)
            }
        }
        lines.append(String(line))
        return lines
    }

    private static func skipEscape(_ scalars: inout String.UnicodeScalarView.Iterator) {
        guard let kind = scalars.next() else { return }
        switch kind {
        case "[":
            while let scalar = scalars.next(), !(0x40...0x7E).contains(scalar.value) {}
        case "]", "P", "X", "^", "_":
            var previous: Unicode.Scalar?
            while let scalar = scalars.next() {
                if scalar == "\u{07}" || (previous == "\u{1B}" && scalar == "\\") { break }
                previous = scalar
            }
        case "(", ")", "*", "+", "#", "%":
            _ = scalars.next()
        default:
            break
        }
    }

    private static func isPrintable(_ scalar: Unicode.Scalar) -> Bool {
        if invisibleFillers.contains(scalar) { return false }
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: return false
        default: return true
        }
    }

    private static func tail(_ text: String) -> String {
        guard text.utf8.count > textLimit else { return text }
        var start = text.utf8.index(text.utf8.endIndex, offsetBy: -textLimit)
        while start.samePosition(in: text.unicodeScalars) == nil { text.utf8.formIndex(after: &start) }
        let rest = text[start...]
        guard let newline = rest.firstIndex(of: "\n") else { return String(rest) }
        return String(rest[rest.index(after: newline)...])
    }
}
