struct ShellWord: Equatable {
    enum Quoting: Equatable {
        case bare, single, double
    }

    var text = ""
    var quoting: [Quoting] = []
    var escaped = false

    var isObfuscated: Bool {
        escaped || quoting.count >= 3 || (quoting.count == 2 && !quoting.contains(.bare))
    }

    var isDescriptor: Bool {
        quoting == [.bare] && !escaped && !text.isEmpty && text.allSatisfy(\.isASCII) && text.allSatisfy(\.isNumber)
    }
}

struct ShellRedirect: Equatable {
    let operation: String
    let target: ShellWord

    var writesFile: Bool {
        guard operation.contains(">") else { return false }
        let duplicatesDescriptor = operation.hasSuffix("&") && !operation.hasPrefix("&")
        if duplicatesDescriptor, target.text == "-" || target.isDescriptor { return false }
        return target.text != "/dev/null"
    }
}

struct ShellSegment: Equatable {
    var words: [ShellWord] = []
    var redirects: [ShellRedirect] = []
    var pipedIn = false
    var pipedOut = false

    var isEmpty: Bool { words.isEmpty && redirects.isEmpty }
}

struct ShellScan: Equatable {
    let segments: [ShellSegment]
    let opaque: Bool
}

struct ShellScanner {
    private let scalars: [Unicode.Scalar]
    private var index = 0
    private var segments: [ShellSegment] = []
    private var current = ShellSegment()
    private var word: ShellWord?
    private var pendingRedirect: String?
    private var opaque = false

    static func scan(_ command: String) -> ShellScan {
        var scanner = ShellScanner(scalars: Array(command.unicodeScalars))
        return scanner.run()
    }

    private init(scalars: [Unicode.Scalar]) {
        self.scalars = scalars
    }

    private mutating func run() -> ShellScan {
        while let scalar = peek() {
            switch scalar {
            case " ", "\t":
                finishWord()
                index += 1
            case "\n", "\r", ";", "(", ")":
                endSegment(piped: false)
                index += 1
            case "&":
                if peek(1) == ">" {
                    finishWord()
                    index += 1
                    readRedirect(prefix: "&")
                } else {
                    endSegment(piped: false)
                    index += peek(1) == "&" ? 2 : 1
                }
            case "|":
                if peek(1) == "|" {
                    endSegment(piped: false)
                    index += 2
                } else {
                    endSegment(piped: true)
                    index += peek(1) == "&" ? 2 : 1
                }
            case ">", "<":
                if let descriptor = word, descriptor.isDescriptor {
                    word = nil
                    readRedirect(prefix: descriptor.text)
                } else {
                    finishWord()
                    readRedirect(prefix: "")
                }
            case "'":
                readSingleQuoted()
            case "\"":
                readDoubleQuoted()
            case "\\":
                readEscape()
            case "`":
                opaque = true
                append(scalar, as: .bare)
                index += 1
            case "$":
                if let next = peek(1), next == "(" || next == "'" || next == "\"" { opaque = true }
                append(scalar, as: .bare)
                index += 1
            default:
                append(scalar, as: .bare)
                index += 1
            }
        }
        endSegment(piped: false)
        return ShellScan(segments: segments, opaque: opaque)
    }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        let position = index + offset
        return position < scalars.count ? scalars[position] : nil
    }

    private mutating func append(_ scalar: Unicode.Scalar, as quoting: ShellWord.Quoting) {
        var updated = word ?? ShellWord()
        if quoting == .bare, updated.quoting.last != .bare { updated.quoting.append(.bare) }
        updated.text.unicodeScalars.append(scalar)
        word = updated
    }

    private mutating func openQuote(_ quoting: ShellWord.Quoting) {
        var updated = word ?? ShellWord()
        updated.quoting.append(quoting)
        word = updated
    }

    private mutating func readEscape() {
        guard let next = peek(1) else {
            opaque = true
            index += 1
            return
        }
        index += 2
        guard next != "\n" else { return }
        append(next, as: .bare)
        word?.escaped = true
    }

    private mutating func readSingleQuoted() {
        openQuote(.single)
        index += 1
        while let scalar = peek() {
            index += 1
            if scalar == "'" { return }
            append(scalar, as: .single)
        }
        opaque = true
    }

    private mutating func readDoubleQuoted() {
        openQuote(.double)
        index += 1
        while let scalar = peek() {
            index += 1
            switch scalar {
            case "\"":
                return
            case "\\":
                guard let next = peek() else { continue }
                if next == "\n" {
                    index += 1
                } else if "$`\"\\".unicodeScalars.contains(next) {
                    append(next, as: .double)
                    index += 1
                } else {
                    append(scalar, as: .double)
                }
            case "`":
                opaque = true
                append(scalar, as: .double)
            case "$":
                if peek() == "(" { opaque = true }
                append(scalar, as: .double)
            default:
                append(scalar, as: .double)
            }
        }
        opaque = true
    }

    private mutating func readRedirect(prefix: String) {
        var operation = prefix
        while let scalar = peek(), ">&<|".unicodeScalars.contains(scalar), operation.count < prefix.count + 3 {
            operation.unicodeScalars.append(scalar)
            index += 1
        }
        if peek() == "(" { opaque = true }
        pendingRedirect = operation
    }

    private mutating func finishWord() {
        guard let finished = word else { return }
        word = nil
        if let operation = pendingRedirect {
            current.redirects.append(ShellRedirect(operation: operation, target: finished))
            pendingRedirect = nil
        } else {
            current.words.append(finished)
        }
    }

    private mutating func endSegment(piped: Bool) {
        finishWord()
        if pendingRedirect != nil {
            opaque = true
            pendingRedirect = nil
        }
        current.pipedOut = piped
        if !current.isEmpty { segments.append(current) }
        current = ShellSegment(pipedIn: piped)
    }
}
