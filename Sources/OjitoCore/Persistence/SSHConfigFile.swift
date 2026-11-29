import Foundation

public struct SSHConfigHost: Hashable, Sendable, Identifiable {
    public var alias: String
    public var hostName: String
    public var user: String?
    public var port: Int?
    public var identityFile: String?
    public var usesJump: Bool

    public var id: String { alias }

    public init(alias: String, hostName: String, user: String?, port: Int?, identityFile: String?, usesJump: Bool) {
        self.alias = alias
        self.hostName = hostName
        self.user = user
        self.port = port
        self.identityFile = identityFile
        self.usesJump = usesJump
    }
}

public enum SSHConfigFile {
    public static let defaultIdentityFiles = ["~/.ssh/id_ed25519", "~/.ssh/id_ecdsa", "~/.ssh/id_rsa"]

    static let maxIncludeDepth = 16

    private static var homeSSHDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ssh", directoryHint: .isDirectory)
    }

    public static func load() -> [SSHConfigHost] {
        load(from: homeSSHDirectory.appending(path: "config"), sshDirectory: homeSSHDirectory)
    }

    public static func load(from url: URL, sshDirectory: URL) -> [SSHConfigHost] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return hosts(parsing: text) { pattern in
            paths(matching: pattern, in: sshDirectory).compactMap { try? String(contentsOfFile: $0, encoding: .utf8) }
        }
    }

    public static func hosts(parsing text: String, include: (String) -> [String] = { _ in [] }) -> [SSHConfigHost] {
        var blocks: [Block] = []
        collect(text, scope: .all, depth: 0, include: include, into: &blocks)
        var seen: Set<String> = []
        let aliases = blocks.flatMap(\.concreteAliases).filter { seen.insert($0).inserted }
        return aliases.map { resolve($0, in: blocks) }
    }

    private struct Block {
        enum Scope {
            case all
            case hosts([String])
            case never
        }

        var scope: Scope
        var options: [(key: String, value: String)] = []

        var concreteAliases: [String] {
            guard case let .hosts(patterns) = scope else { return [] }
            return patterns.filter { !$0.contains(where: { "*?!".contains($0) }) }
        }

        func applies(to alias: String) -> Bool {
            switch scope {
            case .all: return true
            case .never: return false
            case let .hosts(patterns):
                let negated = patterns.filter { $0.hasPrefix("!") }.map { String($0.dropFirst()) }
                if negated.contains(where: { matches($0, alias) }) { return false }
                return patterns.contains { !$0.hasPrefix("!") && matches($0, alias) }
            }
        }

        func value(for key: String) -> String? {
            options.first { $0.key == key }?.value
        }

        private func matches(_ pattern: String, _ alias: String) -> Bool {
            fnmatch(pattern.lowercased(), alias.lowercased(), 0) == 0
        }
    }

    private static func collect(_ text: String, scope: Block.Scope, depth: Int, include: (String) -> [String], into blocks: inout [Block]) {
        var current = Block(scope: scope)
        for line in text.split(whereSeparator: \.isNewline) {
            guard let (keyword, arguments) = parse(line) else { continue }
            switch keyword {
            case "host":
                blocks.append(current)
                current = Block(scope: .hosts(arguments))
            case "match":
                blocks.append(current)
                current = Block(scope: .never)
            case "include":
                guard depth < maxIncludeDepth else { continue }
                blocks.append(current)
                for pattern in arguments {
                    for included in include(pattern) {
                        collect(included, scope: current.scope, depth: depth + 1, include: include, into: &blocks)
                    }
                }
                current = Block(scope: current.scope)
            default:
                if let first = arguments.first { current.options.append((keyword, first)) }
            }
        }
        blocks.append(current)
    }

    private static func resolve(_ alias: String, in blocks: [Block]) -> SSHConfigHost {
        let applicable = blocks.filter { $0.applies(to: alias) }
        func value(_ key: String) -> String? {
            applicable.lazy.compactMap { $0.value(for: key) }.first
        }
        let user = value("user")
        let hostName = expand(value("hostname") ?? alias, ["h": alias]) ?? alias
        let identityFile = value("identityfile").flatMap {
            expand($0, ["d": "~", "h": hostName, "n": alias, "r": user ?? NSUserName()])
        }
        let port = value("port").flatMap(Int.init).flatMap { (1...65_535).contains($0) ? $0 : nil }
        let usesJump = ["proxyjump", "proxycommand"].contains { value($0).map { $0.lowercased() != "none" } ?? false }
        return SSHConfigHost(alias: alias, hostName: hostName, user: user, port: port, identityFile: identityFile, usesJump: usesJump)
    }

    private static func expand(_ value: String, _ tokens: [Character: String]) -> String? {
        var result = ""
        var characters = value.makeIterator()
        while let character = characters.next() {
            guard character == "%" else {
                result.append(character)
                continue
            }
            guard let token = characters.next() else { return nil }
            if token == "%" {
                result.append("%")
            } else if let replacement = tokens[token] {
                result += replacement
            } else {
                return nil
            }
        }
        return result
    }

    private static func parse(_ line: Substring) -> (String, [String])? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        guard let end = trimmed.firstIndex(where: { $0.isWhitespace || $0 == "=" }) else { return (trimmed.lowercased(), []) }
        var rest = trimmed[end...].drop(while: \.isWhitespace)
        if rest.first == "=" { rest = rest.dropFirst().drop(while: \.isWhitespace) }
        return (trimmed[..<end].lowercased(), arguments(rest))
    }

    private static func arguments(_ text: Substring) -> [String] {
        var arguments: [String] = []
        var current = ""
        var isQuoted = false
        var hasArgument = false
        for character in text {
            if character == "\"" {
                isQuoted.toggle()
                hasArgument = true
            } else if character.isWhitespace && !isQuoted {
                if hasArgument { arguments.append(current) }
                current = ""
                hasArgument = false
            } else {
                current.append(character)
                hasArgument = true
            }
        }
        if hasArgument { arguments.append(current) }
        return arguments
    }

    private static func paths(matching pattern: String, in sshDirectory: URL) -> [String] {
        let expanded = (pattern as NSString).expandingTildeInPath
        let absolute = expanded.hasPrefix("/") ? expanded : sshDirectory.appending(path: expanded).path(percentEncoded: false)
        var matches = glob_t()
        defer { globfree(&matches) }
        guard glob(absolute, 0, nil, &matches) == 0 else { return [] }
        return (0..<Int(matches.gl_pathc)).compactMap { matches.gl_pathv[$0].map { String(cString: $0) } }
    }
}
