struct ShellWord: Equatable {
    enum Quoting: Equatable {
        case bare, single, double
    }

    var text = ""
    var quoting: [Quoting] = []
    var escaped = false
    var expands = false
    var parameters: [String] = []

    var isObfuscated: Bool {
        escaped || quoting.count >= 3 || (quoting.count == 2 && !quoting.contains(.bare))
    }

    var isDescriptor: Bool {
        quoting == [.bare] && !escaped && !text.isEmpty && text.allSatisfy(\.isASCII) && text.allSatisfy(\.isNumber)
    }

    var soleParameter: String? {
        guard parameters.count == 1, let name = parameters.first, text == "$\(name)" || text == "${\(name)}" else { return nil }
        return name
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

    var readsInput: Bool {
        operation.contains("<")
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
    private var braceDepth = 0
    private var braceHasList = false

    private static let specialParameters = Set("0123456789*@#?$!-".unicodeScalars)
    private static let arithmetic = Set("0123456789 \t+-*/%<>=!&|^~?:,()".unicodeScalars)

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
                if scalar == "(", peek(1) == "(" { opaque = true }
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
                readDollar(as: .bare)
            default:
                append(scalar, as: .bare)
                trackBraceExpansion(scalar)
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

    private mutating func appendExpansion(_ raw: ArraySlice<Unicode.Scalar>, parameter: String?, as quoting: ShellWord.Quoting) {
        for scalar in raw { append(scalar, as: quoting) }
        word?.expands = true
        if let parameter { word?.parameters.append(parameter) }
    }

    private mutating func openQuote(_ quoting: ShellWord.Quoting) {
        var updated = word ?? ShellWord()
        updated.quoting.append(quoting)
        word = updated
    }

    private mutating func trackBraceExpansion(_ scalar: Unicode.Scalar) {
        switch scalar {
        case "{":
            braceDepth += 1
        case "," where braceDepth > 0:
            braceHasList = true
        case "." where braceDepth > 0 && peek(1) == ".":
            braceHasList = true
        case "}" where braceDepth > 0:
            braceDepth -= 1
            if braceHasList { word?.expands = true }
        default:
            break
        }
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
            switch scalar {
            case "\"":
                index += 1
                return
            case "\\":
                guard let next = peek(1) else {
                    index += 1
                    continue
                }
                if next == "\n" {
                    index += 2
                } else if "$`\"\\".unicodeScalars.contains(next) {
                    append(next, as: .double)
                    index += 2
                } else {
                    append(scalar, as: .double)
                    index += 1
                }
            case "`":
                opaque = true
                append(scalar, as: .double)
                index += 1
            case "$":
                readDollar(as: .double)
            default:
                append(scalar, as: .double)
                index += 1
            }
        }
        opaque = true
    }

    private mutating func readDollar(as quoting: ShellWord.Quoting) {
        switch peek(1) {
        case "(" where peek(2) == "(":
            readArithmetic(as: quoting)
        case "(":
            opaque = true
            append("$", as: quoting)
            index += 1
        case "'" where quoting == .bare, "\"" where quoting == .bare:
            opaque = true
            append("$", as: quoting)
            index += 1
        case "{":
            readBracedParameter(as: quoting)
        case "[":
            appendExpansion(scalars[index...index], parameter: nil, as: quoting)
            index += 1
        case let next? where Self.isNameStart(next):
            var end = index + 2
            while end < scalars.count, Self.isNameCharacter(scalars[end]) { end += 1 }
            let name = String(String.UnicodeScalarView(scalars[(index + 1)..<end]))
            appendExpansion(scalars[index..<end], parameter: name, as: quoting)
            index = end
        case let next? where Self.specialParameters.contains(next):
            appendExpansion(scalars[index...(index + 1)], parameter: String(next), as: quoting)
            index += 2
        default:
            append("$", as: quoting)
            index += 1
        }
    }

    private mutating func readBracedParameter(as quoting: ShellWord.Quoting) {
        var end = index + 2
        var depth = 1
        while end < scalars.count {
            if scalars[end] == "{" { depth += 1 }
            if scalars[end] == "}" { depth -= 1 }
            if depth == 0 { break }
            end += 1
        }
        guard end < scalars.count else {
            opaque = true
            appendExpansion(scalars[index...], parameter: nil, as: quoting)
            index = scalars.count
            return
        }
        let inner = String(String.UnicodeScalarView(scalars[(index + 2)..<end]))
        appendExpansion(scalars[index...end], parameter: Self.isParameterName(inner) ? inner : nil, as: quoting)
        index = end + 1
    }

    private mutating func readArithmetic(as quoting: ShellWord.Quoting) {
        var end = index + 1
        var depth = 0
        repeat {
            if scalars[end] == "(" { depth += 1 }
            if scalars[end] == ")" { depth -= 1 }
            end += 1
        } while depth > 0 && end < scalars.count
        guard depth == 0 else {
            opaque = true
            appendExpansion(scalars[index...], parameter: nil, as: quoting)
            index = scalars.count
            return
        }
        let body = scalars[(index + 3)..<max(index + 3, end - 2)]
        for scalar in scalars[index..<end] { append(scalar, as: quoting) }
        if !body.allSatisfy(Self.arithmetic.contains) { word?.expands = true }
        index = end
    }

    private static func isNameStart(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || scalar == "_"
    }

    private static func isNameCharacter(_ scalar: Unicode.Scalar) -> Bool {
        isNameStart(scalar) || ("0"..."9").contains(scalar)
    }

    private static func isParameterName(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard let first = scalars.first else { return false }
        if scalars.count == 1, specialParameters.contains(first) { return true }
        return isNameStart(first) && scalars.allSatisfy(isNameCharacter)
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
        braceDepth = 0
        braceHasList = false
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
