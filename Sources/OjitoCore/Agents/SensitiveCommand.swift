import Foundation

public enum SensitiveCommand {
    public enum Reason: Int, CaseIterable, Comparable, Sendable {
        case destroys, privileges, power, docker, packages, writesFiles, readsSecrets, opaque

        public static func < (lhs: Reason, rhs: Reason) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public var summary: String {
            switch self {
            case .destroys: "borra archivos"
            case .privileges: "usa o cambia privilegios y permisos"
            case .power: "reinicia, apaga o detiene procesos o servicios"
            case .docker: "detiene, reinicia o borra contenedores o recursos de Docker"
            case .packages: "instala, actualiza o quita paquetes"
            case .writesFiles: "escribe, mueve o copia archivos"
            case .readsSecrets: "puede leer secretos como llaves, credenciales o un .env"
            case .opaque: "no se puede saber de antemano qué va a ejecutar"
            }
        }

        public var explanation: String {
            "Pide confirmación porque \(summary)."
        }
    }

    public static func reason(for command: String) -> Reason? {
        let scan = ShellScanner.scan(command)
        var reasons: Set<Reason> = scan.opaque ? [.opaque] : []
        for segment in scan.segments {
            reasons.formUnion(classify(segment))
        }
        return reasons.min()
    }

    private static func classify(_ segment: ShellSegment) -> Set<Reason> {
        var reasons = Set<Reason>()
        let words = segment.words + segment.redirects.map(\.target)
        if words.contains(where: \.isObfuscated) { reasons.insert(.opaque) }
        if words.contains(where: { mentionsSecret($0.text) }) { reasons.insert(.readsSecrets) }
        if segment.redirects.contains(where: \.writesFile) { reasons.insert(.writesFiles) }
        let invocation = Invocation(segment.words.map(\.text))
        reasons.formUnion(invocation.reasons)
        if let program = invocation.program {
            reasons.formUnion(rules(program: program, arguments: invocation.arguments, piped: segment.pipedIn || segment.pipedOut))
        }
        return reasons
    }

    private static func rules(program: String, arguments: [String], piped: Bool) -> Set<Reason> {
        if program.contains(where: { "$*?[]{}".contains($0) }), program != "[", program != "[[" { return [.opaque] }
        let name = basename(program)
        let options = Set(arguments)
        if destroyers.contains(name) || name.hasPrefix("mkfs") { return [.destroys] }
        if name == "find", !options.isDisjoint(with: findActions) { return [.destroys] }
        if privileged.contains(name) { return [.privileges] }
        if power.contains(name) { return [.power] }
        if name == "systemctl", !options.isDisjoint(with: systemctlVerbs) { return [.power] }
        if name == "service", !options.isDisjoint(with: ["stop", "restart"]) { return [.power] }
        if containerTools.contains(name), !options.isDisjoint(with: dockerVerbs) { return [.docker] }
        if let verbs = packageVerbs[name], !options.isDisjoint(with: verbs) { return [.packages] }
        if writers.contains(name) { return [.writesFiles] }
        if name == "sed", arguments.contains(where: editsInPlace) { return [.writesFiles] }
        if name == "crontab", arguments != ["-l"] { return [.writesFiles] }
        if runsArbitraryCode(name, arguments: arguments) { return [.opaque] }
        if awks.contains(name), arguments.contains(where: { $0.contains("system") }) { return [.opaque] }
        if name == "base64", piped, arguments.contains(where: { $0 == "--decode" || isShortCluster($0, containing: "dD") }) { return [.opaque] }
        if name == "xxd", piped, arguments.contains(where: { $0 == "-revert" || isShortCluster($0, containing: "r") }) { return [.opaque] }
        return []
    }

    private static func runsArbitraryCode(_ name: String, arguments: [String]) -> Bool {
        if ["eval", "source", "."].contains(name) { return true }
        guard shells.contains(name) || interpreters.contains(name) || name.hasPrefix("python") else { return false }
        return arguments.isEmpty || !arguments.allSatisfy { ["--version", "-V"].contains($0) }
    }

    private static func editsInPlace(_ argument: String) -> Bool {
        argument.hasPrefix("--in-place") || isShortCluster(argument, containing: "i")
    }

    private static func isShortCluster(_ argument: String, containing letters: String) -> Bool {
        argument.hasPrefix("-") && !argument.hasPrefix("--") && argument.contains { letters.contains($0) }
    }

    static func basename(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? path
    }

    private static func mentionsSecret(_ text: String) -> Bool {
        if secretFragments.contains(where: { text.contains($0) }) || secretSuffixes.contains(where: { text.hasSuffix($0) }) { return true }
        let name = basename(text)
        guard name.contains(where: { !"*?[]".contains($0) }) else { return false }
        return secretNames.contains { fnmatch(name, $0, FNM_PERIOD) == 0 }
    }

    private static let destroyers: Set = ["rm", "rmdir", "unlink", "shred", "dd", "truncate"]
    private static let findActions: Set = ["-delete", "-exec", "-execdir", "-ok", "-okdir"]
    private static let privileged: Set = ["sudo", "su", "doas", "chmod", "chown", "chgrp", "passwd", "useradd", "userdel", "usermod"]
    private static let power: Set = ["reboot", "shutdown", "halt", "poweroff", "kill", "killall", "pkill"]
    private static let systemctlVerbs: Set = ["stop", "restart", "disable", "mask", "kill", "reboot", "poweroff", "halt",
                                              "try-restart", "reload-or-restart"]
    private static let containerTools: Set = ["docker", "docker-compose", "podman"]
    private static let dockerVerbs: Set = ["rm", "rmi", "stop", "kill", "restart", "prune", "down"]
    private static let packageChanges: Set = ["install", "reinstall", "remove", "purge", "upgrade", "uninstall", "autoremove",
                                              "dist-upgrade", "full-upgrade", "erase"]
    private static let packageVerbs: [String: Set<String>] = [
        "apt": packageChanges, "apt-get": packageChanges, "pip": packageChanges, "pip3": packageChanges,
        "yum": packageChanges.union(["update"]), "dnf": packageChanges.union(["update"]),
        "apk": packageChanges.union(["add", "del"]), "npm": packageChanges.union(["i", "update", "un", "rm"]),
    ]
    private static let writers: Set = ["tee", "mv", "cp"]
    private static let shells: Set = ["sh", "bash", "zsh", "dash", "ksh", "ash", "fish", "csh", "tcsh"]
    private static let interpreters: Set = ["perl", "ruby", "node", "php", "lua"]
    private static let awks: Set = ["awk", "gawk", "mawk", "nawk"]
    private static let secretFragments = [".env", "id_rsa", "id_ed25519", "id_ecdsa", "id_dsa", "/etc/shadow", "/etc/gshadow",
                                          ".ssh/", "credentials", ".aws/", ".docker/config.json", "/etc/ssl/private", ".netrc", ".pgpass"]
    private static let secretSuffixes = [".pem", ".key", ".ssh", ".aws"]
    private static let secretNames = [".env", "id_rsa", "id_ed25519", "id_ecdsa", "id_dsa", "secret.pem", "secret.key", "shadow",
                                      "gshadow", "credentials", ".ssh", ".aws", ".netrc", ".pgpass"]
}

private struct Invocation {
    private(set) var reasons = Set<SensitiveCommand.Reason>()
    private(set) var program: String?
    private(set) var arguments: [String] = []

    private static let reserved: Set = ["{", "}", "!", "if", "then", "else", "elif", "do", "while", "until"]
    private static let wrappers: [String: Set<String>] = [
        "sudo": ["-u", "-g", "-C", "-D", "-h", "-p", "-r", "-t", "-U", "--user", "--group"],
        "doas": ["-u", "-C"],
        "env": ["-u", "--unset", "-C", "--chdir"],
        "nohup": [],
        "timeout": ["-s", "--signal", "-k", "--kill-after"],
        "nice": ["-n", "--adjustment"],
        "ionice": ["-c", "-n", "-p", "-t"],
        "stdbuf": ["-i", "-o", "-e"],
        "time": ["-f", "-o", "--format", "--output"],
        "command": [],
        "exec": ["-a"],
        "busybox": [],
        "watch": ["-n", "--interval"],
        "xargs": ["-a", "-d", "-E", "-I", "-L", "-n", "-P", "-s", "--arg-file", "--delimiter", "--max-args", "--max-procs",
                  "--max-chars", "--max-lines", "--replace", "--eof"],
    ]

    init(_ words: [String]) {
        var index = 0
        while index < words.count {
            let word = words[index]
            if Self.reserved.contains(word) || Self.isAssignment(word) {
                index += 1
                continue
            }
            let name = SensitiveCommand.basename(word)
            guard let optionsWithValue = Self.wrappers[name] else {
                program = word
                arguments = Array(words[(index + 1)...])
                return
            }
            if name == "sudo" || name == "doas" { reasons.insert(.privileges) }
            index += 1
            var expectsDuration = name == "timeout"
            while index < words.count {
                let option = words[index]
                if option == "--" {
                    index += 1
                    break
                }
                if name == "env", option == "-S" || option.hasPrefix("--split-string") { reasons.insert(.opaque) }
                if option.hasPrefix("-") {
                    index += optionsWithValue.contains(option) ? 2 : 1
                } else if expectsDuration {
                    expectsDuration = false
                    index += 1
                } else {
                    break
                }
            }
        }
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        let name = word[..<equals]
        return name.first.map { $0.isLetter || $0 == "_" } == true
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }
}
