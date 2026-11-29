public struct TerminalInsertion: Equatable, Sendable {
    public let text: String
    public let wasAltered: Bool

    public init(command: String) {
        var result = String.UnicodeScalarView()
        var altered = false
        for scalar in command.unicodeScalars {
            switch TerminalInsertion.kind(of: scalar) {
            case .visible:
                result.append(scalar)
            case .lineBreak:
                altered = true
                if result.last != " " { result.append(" ") }
            case .space:
                altered = altered || scalar != " "
                result.append(" ")
            case .invisible:
                altered = true
            }
        }
        text = String(result).trimmingCharacters(in: .whitespaces)
        wasAltered = altered
    }

    public var isEmpty: Bool {
        text.isEmpty
    }

    public var bytes: [UInt8] {
        Array(text.utf8)
    }

    private enum Kind {
        case visible, lineBreak, space, invisible
    }

    private static let lineBreaks: Set<Unicode.Scalar> = ["\n", "\r", "\t", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}"]

    private static func kind(of scalar: Unicode.Scalar) -> Kind {
        if lineBreaks.contains(scalar) { return .lineBreak }
        if invisibleFillers.contains(scalar) { return .invisible }
        switch scalar.properties.generalCategory {
        case .spaceSeparator: return .space
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: return .invisible
        default: return .visible
        }
    }
}

let invisibleFillers: Set<Unicode.Scalar> = ["\u{115F}", "\u{1160}", "\u{2800}", "\u{3164}", "\u{FFA0}"]
