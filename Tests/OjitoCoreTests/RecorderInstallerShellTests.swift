import CryptoKit
import Foundation
import Testing
@testable import OjitoCore

@Suite("Grabador: comandos de instalación en un shell real")
struct RecorderInstallerShellTests {
    static let cronLine = #"*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1"#
    static let foreign = [
        "0 3 * * * echo .local/share/ojito/recorder.sh >> /tmp/fixture-log",
        "# .local/share/ojito/recorder.sh nota propia",
    ]

    @Test func instalarConservaLasLineasAjenasYNoDuplicaLaPropia() throws {
        let sandbox = try Sandbox(crontab: Self.foreign)
        defer { sandbox.remove() }

        #expect(try sandbox.run(.install).status == 0)
        #expect(try sandbox.run(.install).status == 0)

        #expect(try sandbox.crontab() == Self.foreign + [Self.cronLine])
        #expect(FileManager.default.fileExists(atPath: sandbox.script.path))
    }

    @Test func instalarSinPoderLeerElCrontabNoTocaNada() throws {
        let sandbox = try Sandbox(crontab: Self.foreign)
        defer { sandbox.remove() }

        let result = try sandbox.run(.install, environment: ["CRONTAB_LIST_FAIL": "1"])

        #expect(result.status == 4)
        #expect(try sandbox.crontab() == Self.foreign)
        #expect(!FileManager.default.fileExists(atPath: sandbox.script.path))
    }

    @Test func instalarConUnaMuestraInvalidaNoPrendeElCronNiDejaElScript() throws {
        let sandbox = try Sandbox(crontab: Self.foreign)
        defer { sandbox.remove() }

        let result = try sandbox.run(.install, stdin: Sandbox.recorder(check: "esto no es una muestra"))

        #expect(result.status != 0)
        #expect(try sandbox.crontab() == Self.foreign)
        #expect(!FileManager.default.fileExists(atPath: sandbox.script.path))
        #expect(!FileManager.default.fileExists(atPath: sandbox.script.path + ".new"))
    }

    @Test func instalarUnScriptCortadoNoLoActivaNiPrendeElCron() throws {
        let sandbox = try Sandbox(crontab: Self.foreign)
        defer { sandbox.remove() }
        let script = Sandbox.recorder()

        let result = try sandbox.run(.install, stdin: String(script.prefix(20)), expecting: script)

        #expect(result.status == 6)
        #expect(try sandbox.crontab() == Self.foreign)
        #expect(!FileManager.default.fileExists(atPath: sandbox.script.path))
        #expect(!FileManager.default.fileExists(atPath: sandbox.script.path + ".new"))
    }

    @Test func actualizarConUnScriptCortadoConservaElAnterior() throws {
        let sandbox = try Sandbox(crontab: Self.foreign)
        defer { sandbox.remove() }
        #expect(try sandbox.run(.install).status == 0)
        let installed = try String(contentsOf: sandbox.script, encoding: .utf8)
        let update = Sandbox.recorder(check: "1 20 5 2 c 1 2 3 4 5 6 7 8 m 1 2 3 4 n 1 2 l 0.1 0.2 0.3 p - - - - - -")

        let result = try sandbox.run(.update, stdin: String(update.dropLast("exit 0\n".count)), expecting: update)

        #expect(result.status == 6)
        #expect(try String(contentsOf: sandbox.script, encoding: .utf8) == installed)
        #expect(try sandbox.crontab() == Self.foreign + [Self.cronLine])
        #expect(!FileManager.default.fileExists(atPath: sandbox.script.path + ".new"))
    }

    @Test(arguments: ["", "abc", String(repeating: "A", count: 64), String(repeating: "a", count: 63) + "'",
                      String(repeating: "a", count: 64) + "\n"])
    func noArmaElComandoConUnHashQueNoSeaHexadecimalDe64(_ hash: String) {
        #expect(throws: RecorderInstaller.ValidationError.invalidHash) {
            try RecorderInstaller.command(for: .install, expectedHash: hash)
        }
    }

    @Test func desinstalarQuitaSoloLaLineaPropiaYBorraLaCarpeta() throws {
        let sandbox = try Sandbox(crontab: Self.foreign)
        defer { sandbox.remove() }
        #expect(try sandbox.run(.install).status == 0)

        #expect(try sandbox.run(.uninstall).status == 0)

        #expect(try sandbox.crontab() == Self.foreign)
        #expect(!FileManager.default.fileExists(atPath: sandbox.folder.path))
    }

    @Test func desinstalarSinPoderEscribirElCrontabConservaLosDatos() throws {
        let sandbox = try Sandbox(crontab: Self.foreign)
        defer { sandbox.remove() }
        #expect(try sandbox.run(.install).status == 0)

        let result = try sandbox.run(.uninstall, environment: ["CRONTAB_WRITE_FAIL": "1"])

        #expect(result.status != 0)
        #expect(try sandbox.crontab() == Self.foreign + [Self.cronLine])
        #expect(FileManager.default.fileExists(atPath: sandbox.script.path))
    }
}

private struct Sandbox {
    let root: URL
    var home: URL { root.appending(path: "home") }
    var folder: URL { home.appending(path: ".local/share/ojito") }
    var script: URL { folder.appending(path: "recorder.sh") }
    var cronFile: URL { root.appending(path: "crontab") }

    init(crontab lines: [String]) throws {
        root = FileManager.default.temporaryDirectory.appending(path: "ojito-tests-\(UUID().uuidString)")
        let bin = root.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: cronFile, atomically: true, encoding: .utf8)
        try Self.tool("crontab", in: bin, body: """
            if [ "$1" = "-l" ]; then
                [ -z "$CRONTAB_LIST_FAIL" ] || { echo "crontab: permission denied" >&2; exit 1; }
                [ -f "$CRONTAB_FILE" ] || { echo "no crontab for fixture" >&2; exit 1; }
                cat "$CRONTAB_FILE"
                exit 0
            fi
            [ "$1" = "-" ] || exit 2
            if [ -n "$CRONTAB_WRITE_FAIL" ]; then cat >/dev/null; exit 7; fi
            cat > "$CRONTAB_FILE"
            """)
        try Self.tool("sha256sum", in: bin, body: #"exec shasum -a 256 "$@""#)
    }

    static func recorder(check: String = "1 10 5 2 c 1 2 3 4 5 6 7 8 m 1 2 3 4 n 1 2 l 0.1 0.2 0.3 p - - - - - -") -> String {
        "#!/bin/sh\n[ \"$1\" = check ] && echo '\(check)'\nexit 0\n"
    }

    func run(_ action: RecorderInstaller.Action, stdin: String = Self.recorder(), expecting expected: String? = nil,
             environment extra: [String: String] = [:]) throws -> (status: Int32, stdout: String) {
        let hash = SHA256.hash(data: Data((expected ?? stdin).utf8)).map { String(format: "%02x", $0) }.joined()
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", try RecorderInstaller.command(for: action, expectedHash: hash)]
        process.environment = ["HOME": home.path, "PATH": root.appending(path: "bin").path + ":/usr/bin:/bin",
                               "CRONTAB_FILE": cronFile.path].merging(extra) { $1 }
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        input.fileHandleForWriting.write(Data((action == .uninstall ? "" : stdin).utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    func crontab() throws -> [String] {
        try String(contentsOf: cronFile, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    private static func tool(_ name: String, in bin: URL, body: String) throws {
        let url = bin.appending(path: name)
        try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}
