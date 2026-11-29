extension SensitiveCommand {
    static let compressors: Set = ["gzip", "gunzip", "xz", "unxz", "bzip2", "bunzip2"]

    static func containerCommand(_ arguments: [String]) -> [String]? {
        var index = 0
        while index < arguments.count, arguments[index].hasPrefix("-") {
            index += consumesValue(arguments[index]) ? 2 : 1
        }
        guard index + 1 < arguments.count else { return nil }
        return Array(arguments[(index + 1)...])
    }

    private static func consumesValue(_ option: String) -> Bool {
        if option.hasPrefix("--") {
            return !option.contains("=") && ["--env", "--env-file", "--user", "--workdir", "--detach-keys", "--index"].contains(option)
        }
        guard let valued = option.dropFirst().firstIndex(where: { "euw".contains($0) }) else { return false }
        return option.index(after: valued) == option.endIndex
    }

    static func cutsAccess(_ name: String, arguments: [String]) -> Bool {
        switch name {
        case "iptables", "ip6tables", "iptables-legacy", "ip6tables-legacy", "iptables-nft", "ip6tables-nft":
            arguments.contains { isShortCluster($0, containing: "ADIRFZNXPE") || firewallChanges.contains(longName($0)) }
        case "iptables-restore", "ip6tables-restore", "ifdown":
            true
        case "nft":
            arguments.contains(where: ["-f", "--file", "-i", "--interactive"].contains)
                || !["list", "describe"].contains(operands(arguments).first ?? "")
        case "ufw":
            !["status", "show", "version"].contains(operands(arguments).first ?? "")
        case "ip":
            !ipReadsOnly(arguments)
        case "ifconfig":
            operands(arguments).count > 1
        case "route":
            !Set(arguments).isDisjoint(with: ["add", "del", "delete", "flush"])
        default:
            false
        }
    }

    private static let firewallChanges: Set = ["--append", "--delete", "--insert", "--replace", "--flush", "--zero", "--new-chain",
                                               "--delete-chain", "--policy", "--rename-chain"]

    private static func ipReadsOnly(_ arguments: [String]) -> Bool {
        var operands: [String] = []
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if argument.hasPrefix("-") {
                if ["-b", "-batch", "-force"].contains(argument) { return false }
                index += ["-n", "-netns", "-f", "-family", "-l", "-loops", "-rc", "-rcvbuf"].contains(argument) ? 2 : 1
            } else {
                operands.append(argument)
                index += 1
            }
        }
        guard operands.count > 1 else { return true }
        let verb = operands[1]
        return "show".hasPrefix(verb) || "list".hasPrefix(verb) || ["ls", "lst", "get", "help"].contains(verb)
    }

    static func inspectsSafely(_ arguments: [String]) -> Bool {
        guard let format = formatValue(arguments) else { return false }
        let compact = Array(format.filter { !$0.isWhitespace }.lowercased())
        if compact.contains("config") || compact.contains("env") { return false }
        return !compact.indices.contains { index in
            compact[index] == "." && !(index + 1 < compact.count && (compact[index + 1].isLetter || compact[index + 1] == "_"))
        }
    }

    private static func formatValue(_ arguments: [String]) -> String? {
        var format: String?
        for (index, argument) in arguments.enumerated() {
            let next = index + 1 < arguments.count ? arguments[index + 1] : nil
            if argument == "-f" || argument == "--format" {
                format = next
            } else if argument.hasPrefix("--format=") {
                format = String(argument.dropFirst("--format=".count))
            } else if argument.hasPrefix("-f"), !argument.hasPrefix("--") {
                format = String(argument.dropFirst(2))
            }
        }
        return format
    }

    static func touchesDatabase(_ name: String, arguments: [String], context: Context) -> Bool {
        if ["mysql", "mariadb", "psql", "mysqladmin"].contains(name) {
            return !(arguments == ["--version"] || arguments == ["-V"])
        }
        guard name == "redis-cli" else { return false }
        return context.fedInput || arguments.contains { redisChanges.contains($0.uppercased()) || ["-x", "--pipe", "--eval"].contains($0) }
    }

    private static let redisChanges: Set = ["FLUSHALL", "FLUSHDB", "DEL", "UNLINK", "CONFIG", "SHUTDOWN", "EVAL", "EVALSHA", "SCRIPT",
                                            "DEBUG", "MODULE", "MIGRATE", "RESTORE", "REPLICAOF", "SLAVEOF", "ACL", "FUNCTION"]

    static func compressesInPlace(_ arguments: [String]) -> Bool {
        let keepsFiles = arguments.contains { argument in
            ["--stdout", "--to-stdout", "--list", "--test"].contains(argument) || isShortCluster(argument, containing: "clt")
        }
        return !keepsFiles && operands(arguments).contains { $0 != "-" }
    }

    static func downloadsToStandardOutput(_ arguments: [String]) -> Bool {
        var toStandardOutput = false
        for (index, argument) in arguments.enumerated() {
            let next = index + 1 < arguments.count ? arguments[index + 1] : nil
            if argument.hasPrefix("--") {
                if argument == "--output-document" { toStandardOutput = next == "-" }
                if argument.hasPrefix("--output-document=") { toStandardOutput = argument == "--output-document=-" }
                if ["--output-file", "--append-output", "--directory-prefix"].contains(longName(argument)) { return false }
            } else if argument.hasPrefix("-"), argument.count > 1 {
                let letters = argument.dropFirst()
                if letters.contains(where: { "oaP".contains($0) }) { return false }
                if let output = letters.firstIndex(of: "O") {
                    let attached = letters[letters.index(after: output)...]
                    toStandardOutput = attached.isEmpty ? next == "-" : attached == "-"
                }
            }
        }
        return toStandardOutput
    }

    static func savesDownload(_ arguments: [String]) -> Bool {
        for (index, argument) in arguments.enumerated() {
            let next = index + 1 < arguments.count ? arguments[index + 1] : nil
            if argument.hasPrefix("--") {
                let option = longName(argument)
                if option == "--output" {
                    let target = argument.contains("=") ? String(argument.dropFirst("--output=".count)) : next
                    if !discards(target) { return true }
                } else if curlWrites.contains(option) {
                    return true
                }
            } else if argument.hasPrefix("-"), argument.count > 1 {
                let letters = argument.dropFirst()
                if letters.contains(where: { "ODc".contains($0) }) { return true }
                if let output = letters.firstIndex(of: "o") {
                    let attached = String(letters[letters.index(after: output)...])
                    if !discards(attached.isEmpty ? next : attached) { return true }
                }
            }
        }
        return false
    }

    private static func discards(_ target: String?) -> Bool {
        target == "/dev/null" || target == "-"
    }

    private static let curlWrites: Set = ["--remote-name", "--remote-name-all", "--output-dir", "--dump-header", "--cookie-jar",
                                          "--trace", "--trace-ascii", "--libcurl", "--stderr", "--create-dirs"]

    static func listsArchive(_ arguments: [String]) -> Bool {
        var modes = Set<Character>()
        for (index, argument) in arguments.enumerated() {
            if argument.hasPrefix("--") {
                let option = longName(argument)
                if tarChanges.contains(option) { return false }
                if option == "--list" { modes.insert("t") }
            } else if argument.hasPrefix("-") || index == 0 {
                modes.formUnion(argument.filter(\.isLetter))
            }
        }
        return modes.contains("t") && modes.isDisjoint(with: "xcruAC")
    }

    private static let tarChanges: Set = ["--extract", "--get", "--create", "--append", "--update", "--delete", "--concatenate",
                                          "--catenate", "--directory", "--to-command"]

    static func readsEnvironment(_ name: String, arguments: [String]) -> Bool {
        switch name {
        case "printenv":
            let names = operands(arguments)
            return names.isEmpty || !names.allSatisfy(benignParameters.contains)
        case "export", "declare", "typeset":
            return operands(arguments).isEmpty
        case "set":
            return arguments.isEmpty
        default:
            return false
        }
    }

    static func searchesSecrets(_ name: String, arguments: [String]) -> Bool {
        let recursive: Bool
        switch name {
        case "rg", "ag":
            recursive = true
        case "grep", "egrep", "fgrep":
            recursive = arguments.contains { ["--recursive", "--dereference-recursive"].contains($0) || isShortCluster($0, containing: "rR") }
        default:
            return false
        }
        return recursive && arguments.contains { argument in
            let lowered = argument.lowercased()
            return ["pass", "secret", "token", "key"].contains { lowered.contains($0) }
        }
    }
}
