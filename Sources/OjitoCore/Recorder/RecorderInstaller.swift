public struct RecorderInstaller: Sendable {
    public enum Action: Sendable {
        case install, update, uninstall
    }

    public enum ValidationError: Error, Equatable, Sendable {
        case hashMismatch, invalidCheck, invalidHash
    }

    public struct Plan: Sendable {
        public let command: String
        public let stdin: String?
        public let summary: String
        public let rollback: String
        public let timeout: Duration
        fileprivate let expectedHash: String?
    }

    private let pool: SSHConnectionPool

    public init(pool: SSHConnectionPool) { self.pool = pool }

    public func plan(for action: Action) throws -> Plan {
        let timeout: Duration = .seconds(20)
        switch action {
        case .install:
            let script = try RecorderScript.load()
            return Plan(command: try Self.command(for: action, expectedHash: script.hash), stdin: script.text,
                        summary: "Instala el grabador y lo programa en cron cada dos minutos.",
                        rollback: "Desinstalá el grabador para quitarlo del cron y borrar sus datos.",
                        timeout: timeout, expectedHash: script.hash)
        case .update:
            let script = try RecorderScript.load()
            return Plan(command: try Self.command(for: action, expectedHash: script.hash), stdin: script.text,
                        summary: "Reemplaza el script y actualiza su entrada de cron sin borrar los datos.",
                        rollback: "Si conservaste el script anterior, reinstalalo para volver a esa versión.",
                        timeout: timeout, expectedHash: script.hash)
        case .uninstall:
            return Plan(command: try Self.command(for: action, expectedHash: nil), stdin: nil,
                        summary: "Quita la entrada de cron del grabador y borra su carpeta y sus datos del servidor.",
                        rollback: "Podés instalarlo de nuevo; solo se pueden recuperar los datos borrados si tenés una copia.",
                        timeout: timeout, expectedHash: nil)
        }
    }

    public func execute(_ plan: Plan, on server: ServerConfig) async throws {
        let result = try await pool.run(plan.command, stdin: plan.stdin, on: server, timeout: plan.timeout)
        guard result.exitCode == 0 else { throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr) }
        guard let expectedHash = plan.expectedHash else { return }
        let output = result.stdout.split(whereSeparator: \.isNewline)
        let reported = output.first?.split(whereSeparator: \.isWhitespace).first
        guard reported == expectedHash[...] || reported == ("\\" + expectedHash)[...] else {
            throw ValidationError.hashMismatch
        }
        guard output.count == 2, RecorderLine.parse(String(output[1])) != nil else { throw ValidationError.invalidCheck }
    }

    static func command(for action: Action, expectedHash: String?) throws -> String {
        guard action != .uninstall else { return uninstallCommand }
        guard let expectedHash, expectedHash.utf8.count == 64,
              expectedHash.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0) })
        else { throw ValidationError.invalidHash }
        return installCommand.replacingOccurrences(of: hashPlaceholder, with: ShellQuote.quote(expectedHash))
    }

    private static let hashPlaceholder = "<expected-hash>"

    private static let installCommand = #"""
        set -e
        dir="$HOME/.local/share/ojito"
        line='*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1'
        if [ -L "$dir" ] || [ -L "$dir/data" ]; then exit 3; fi
        current=$(LC_ALL=C crontab -l 2>&1) || case $current in *"no crontab"*) current= ;; *) exit 4 ;; esac
        mkdir -p "$dir/data"
        chmod 700 "$dir" "$dir/data"
        rm -f "$dir/recorder.sh.new"
        cat > "$dir/recorder.sh.new"
        chmod 700 "$dir/recorder.sh.new"
        actual=$(sha256sum < "$dir/recorder.sh.new") || actual=
        [ "${actual%% *}" = <expected-hash> ] || { rm -f "$dir/recorder.sh.new"; exit 6; }
        check=$(sh "$dir/recorder.sh.new" check) || { rm -f "$dir/recorder.sh.new"; exit 5; }
        case $check in "1 "*" c "*) ;; *) rm -f "$dir/recorder.sh.new"; exit 5 ;; esac
        mv -f "$dir/recorder.sh.new" "$dir/recorder.sh"
        sha256sum "$dir/recorder.sh"
        printf '%s\n' "$check"
        if ! printf '%s\n' "$current" | grep -qxF "$line"; then
            { [ -z "$current" ] || printf '%s\n' "$current"; printf '%s\n' "$line"; } | crontab -
        fi
        """#

    private static let uninstallCommand = #"""
        set -e
        line='*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1'
        current=$(LC_ALL=C crontab -l 2>&1) || case $current in *"no crontab"*) current= ;; *) exit 4 ;; esac
        if printf '%s\n' "$current" | grep -qxF "$line"; then
            printf '%s\n' "$current" | grep -vxF "$line" | crontab -
        fi
        dir="$HOME/.local/share/ojito"
        if [ -n "$HOME" ] && [ -d "$dir" ] && [ ! -L "$dir" ]; then rm -rf "$dir"; fi
        """#
}
