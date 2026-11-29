import Foundation

public enum SensitiveCommand {
    public enum Reason: Int, CaseIterable, Comparable, Sendable {
        case destroys, privileges, power, network, docker, database, packages, writesFiles, readsSecrets, opaque

        public static func < (lhs: Reason, rhs: Reason) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public var summary: String {
            switch self {
            case .destroys: "borra archivos"
            case .privileges: "usa o cambia privilegios y permisos"
            case .power: "reinicia, apaga o detiene procesos o servicios"
            case .network: "cambia el firewall o la red y te puede dejar sin acceso al servidor"
            case .docker: "crea, pausa, detiene, reinicia o borra contenedores de Docker"
            case .database: "ejecuta órdenes en una base de datos que pueden cambiar o borrar datos"
            case .packages: "instala, actualiza o quita paquetes"
            case .writesFiles: "escribe, mueve o copia archivos o monta discos"
            case .readsSecrets: "puede leer secretos como llaves, credenciales o un .env"
            case .opaque: "no se puede saber de antemano qué va a ejecutar"
            }
        }

        public var explanation: String {
            "Pide confirmación porque \(summary)."
        }
    }

    struct Context {
        let pipedIn: Bool
        let pipedOut: Bool
        let readsInput: Bool

        var piped: Bool { pipedIn || pipedOut }
        var fedInput: Bool { pipedIn || readsInput }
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
        if expandsOpaquely(segment, program: invocation.program) { reasons.insert(.opaque) }
        reasons.formUnion(invocation.reasons)
        if let program = invocation.program {
            let context = Context(pipedIn: segment.pipedIn, pipedOut: segment.pipedOut,
                                  readsInput: segment.redirects.contains(where: \.readsInput))
            reasons.formUnion(rules(program: program, arguments: invocation.arguments, context: context))
        }
        return reasons
    }

    private static func expandsOpaquely(_ segment: ShellSegment, program: String?) -> Bool {
        let echoes = program.map { basename($0) == "echo" } ?? false
        return segment.redirects.contains { $0.target.expands }
            || segment.words.contains { $0.expands && !(echoes && $0.soleParameter.map(benignParameters.contains) == true) }
    }

    private static func rules(program: String, arguments: [String], context: Context) -> Set<Reason> {
        if program.contains(where: { "$*?[]{}".contains($0) }), program != "[", program != "[[" { return [.opaque] }
        let name = basename(program)
        if containerTools.contains(name), let exec = arguments.firstIndex(of: "exec") {
            return containerExec(arguments, at: exec, context: context)
        }
        if program.hasPrefix("/etc/init.d/"), !Set(arguments).isDisjoint(with: serviceVerbs) { return [.power] }
        return reason(name: name, arguments: arguments, context: context).map { [$0] } ?? []
    }

    private static func containerExec(_ arguments: [String], at exec: Int, context: Context) -> Set<Reason> {
        guard arguments[..<exec].allSatisfy(["compose", "container"].contains),
              let inner = containerCommand(Array(arguments[(exec + 1)...]))
        else { return [.opaque] }
        let invocation = Invocation(inner)
        guard let program = invocation.program else { return invocation.reasons.union([.opaque]) }
        return invocation.reasons.union(rules(program: program, arguments: invocation.arguments, context: context))
    }

    private static func reason(name: String, arguments: [String], context: Context) -> Reason? {
        let options = Set(arguments)
        if destroyers.contains(name) || name.hasPrefix("mkfs") { return .destroys }
        if name == "find", !options.isDisjoint(with: findActions) { return .destroys }
        if name == "journalctl", arguments.contains(where: { $0.hasPrefix("--vacuum") }) { return .destroys }
        if name == "rsync", arguments.contains(where: { $0.hasPrefix("--del") }) { return .destroys }
        if name == "git", options.contains("clean") || options.isSuperset(of: ["reset", "--hard"]) { return .destroys }
        if privileged.contains(name) { return .privileges }
        if power.contains(name) || (name == "init" && !arguments.isEmpty) { return .power }
        if name == "systemctl", !options.isDisjoint(with: systemctlVerbs) { return .power }
        if name == "service", !options.isDisjoint(with: serviceVerbs) { return .power }
        if name == "fuser", arguments.contains(where: { $0 == "--kill" || isShortCluster($0, containing: "k") }) { return .power }
        if cutsAccess(name, arguments: arguments) { return .network }
        if containerTools.contains(name), options.contains("inspect"), !inspectsSafely(arguments) { return .readsSecrets }
        if containerTools.contains(name), !options.isDisjoint(with: dockerVerbs) { return .docker }
        if touchesDatabase(name, arguments: arguments, context: context) { return .database }
        if let verbs = packageVerbs[name], !options.isDisjoint(with: verbs) { return .packages }
        if name == "snap", !snapReads.contains(operands(arguments).first ?? "") { return .packages }
        if writers.contains(name) || (name == "mount" && !arguments.isEmpty) { return .writesFiles }
        if name == "sed", arguments.contains(where: editsInPlace) { return .writesFiles }
        if name == "crontab", arguments != ["-l"] { return .writesFiles }
        if compressors.contains(name), compressesInPlace(arguments) { return .writesFiles }
        if name == "wget", !downloadsToStandardOutput(arguments) { return .writesFiles }
        if name == "curl", savesDownload(arguments) { return .writesFiles }
        if name == "tar", !listsArchive(arguments) { return .writesFiles }
        if readsEnvironment(name, arguments: arguments) || searchesSecrets(name, arguments: arguments) { return .readsSecrets }
        if shellRunners.contains(name) || runsArbitraryCode(name, arguments: arguments) { return .opaque }
        if awks.contains(name), arguments.contains(where: { $0.contains("system") }) { return .opaque }
        if name == "base64", context.piped, arguments.contains(where: { $0 == "--decode" || isShortCluster($0, containing: "dD") }) {
            return .opaque
        }
        if name == "xxd", context.piped, arguments.contains(where: { $0 == "-revert" || isShortCluster($0, containing: "r") }) {
            return .opaque
        }
        return nil
    }

    private static func runsArbitraryCode(_ name: String, arguments: [String]) -> Bool {
        if ["eval", "source", ".", "let"].contains(name) { return true }
        if name == "[[", !Set(arguments).isDisjoint(with: ["-eq", "-ne", "-lt", "-le", "-gt", "-ge"]) { return true }
        if ["declare", "typeset", "local"].contains(name), arguments.contains(where: { isShortCluster($0, containing: "i") }) { return true }
        guard shells.contains(name) || interpreters.contains(name) || name.hasPrefix("python") else { return false }
        return arguments.isEmpty || !arguments.allSatisfy { ["--version", "-V"].contains($0) }
    }

    private static func editsInPlace(_ argument: String) -> Bool {
        argument.hasPrefix("--in-place") || isShortCluster(argument, containing: "i")
    }

    static func isShortCluster(_ argument: String, containing letters: String) -> Bool {
        argument.hasPrefix("-") && !argument.hasPrefix("--") && argument.contains { letters.contains($0) }
    }

    static func operands(_ arguments: [String]) -> [String] {
        arguments.filter { !$0.hasPrefix("-") }
    }

    static func longName(_ argument: String) -> String {
        argument.split(separator: "=", maxSplits: 1).first.map(String.init) ?? argument
    }

    static func basename(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? path
    }

    private static func mentionsSecret(_ text: String) -> Bool {
        if secretFragments.contains(where: { text.contains($0) }) || secretSuffixes.contains(where: { text.hasSuffix($0) }) { return true }
        let name = basename(text)
        if name.hasPrefix("ssh_host_"), name.hasSuffix("_key") { return true }
        guard name.contains(where: { !"*?[]".contains($0) }) else { return false }
        return secretNames.contains { fnmatch(name, $0, FNM_PERIOD) == 0 }
    }

    static let benignParameters: Set = ["HOME", "PATH", "USER", "LOGNAME", "SHELL", "PWD", "OLDPWD", "HOSTNAME", "LANG",
                                        "LC_ALL", "TERM", "TZ", "SHLVL", "UID", "EUID", "PPID", "?", "#", "$", "!"]
    private static let destroyers: Set = ["rm", "rmdir", "unlink", "shred", "dd", "truncate", "wipefs", "parted", "fdisk", "sfdisk"]
    private static let findActions: Set = ["-delete", "-exec", "-execdir", "-ok", "-okdir"]
    private static let privileged: Set = ["sudo", "su", "doas", "chmod", "chown", "chgrp", "passwd", "useradd", "userdel", "usermod",
                                          "runuser", "pkexec", "sudoedit", "visudo", "chattr"]
    private static let power: Set = ["reboot", "shutdown", "halt", "poweroff", "kill", "killall", "pkill", "killall5", "telinit"]
    private static let systemctlVerbs: Set = ["stop", "restart", "disable", "mask", "kill", "reboot", "poweroff", "halt",
                                              "try-restart", "reload-or-restart", "isolate", "suspend", "hibernate",
                                              "hybrid-sleep", "suspend-then-hibernate", "soft-reboot", "kexec", "rescue",
                                              "emergency", "default", "exit", "switch-root"]
    private static let serviceVerbs: Set = ["stop", "restart", "force-stop", "force-reload"]
    private static let containerTools: Set = ["docker", "docker-compose", "podman"]
    private static let dockerVerbs: Set = ["rm", "rmi", "stop", "kill", "restart", "prune", "down", "pause", "scale",
                                           "--force-recreate", "run", "create", "cp"]
    private static let packageChanges: Set = ["install", "reinstall", "remove", "purge", "upgrade", "uninstall", "autoremove",
                                              "dist-upgrade", "full-upgrade", "erase"]
    private static let packageVerbs: [String: Set<String>] = [
        "apt": packageChanges, "apt-get": packageChanges, "pip": packageChanges, "pip3": packageChanges,
        "yum": packageChanges.union(["update"]), "dnf": packageChanges.union(["update"]),
        "apk": packageChanges.union(["add", "del"]), "npm": packageChanges.union(["i", "update", "un", "rm"]),
        "gem": packageChanges.union(["update"]),
    ]
    private static let snapReads: Set = ["list", "info", "find", "version", "services", "changes", "logs", "connections"]
    private static let writers: Set = ["tee", "mv", "cp", "ln", "install", "rsync", "scp", "umount"]
    private static let shells: Set = ["sh", "bash", "zsh", "dash", "ksh", "ash", "fish", "csh", "tcsh"]
    private static let interpreters: Set = ["perl", "ruby", "node", "php", "lua"]
    private static let shellRunners: Set = ["watch", "script", "flock", "systemd-run", "setsid", "chroot", "nsenter", "toybox", "ssh"]
    private static let awks: Set = ["awk", "gawk", "mawk", "nawk"]
    private static let secretFragments = [".env", "id_rsa", "id_ed25519", "id_ecdsa", "id_dsa", "/etc/shadow", "/etc/gshadow",
                                          ".ssh/", "credentials", ".aws/", ".docker/config.json", "/etc/ssl/private", ".netrc", ".pgpass",
                                          ".kube/", "debian.cnf", "wp-config.php"]
    private static let secretSuffixes = [".pem", ".key", ".ssh", ".aws", ".kube", "/environ"]
    private static let secretNames = [".env", "id_rsa", "id_ed25519", "id_ecdsa", "id_dsa", "secret.pem", "secret.key", "shadow",
                                      "gshadow", "credentials", ".ssh", ".aws", ".netrc", ".pgpass", ".kube", "environ",
                                      "ssh_host_rsa_key", "ssh_host_ecdsa_key", "ssh_host_ed25519_key", "ssh_host_dsa_key"]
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
        "builtin": [],
        "exec": ["-a"],
        "busybox": [],
        "xargs": ["-a", "-d", "-E", "-I", "-L", "-n", "-P", "-s", "--arg-file", "--delimiter", "--max-args", "--max-procs",
                  "--max-chars", "--max-lines", "--replace", "--eof"],
    ]

    init(_ words: [String]) {
        var index = 0
        var lastWrapper: String?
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
            lastWrapper = name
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
        if lastWrapper == "env" { reasons.insert(.readsSecrets) }
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        let name = word[..<equals]
        return name.first.map { $0.isLetter || $0 == "_" } == true
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }
}
