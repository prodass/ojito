import Foundation

public struct ClaudeLocator: Sendable {
    public static let systemCandidates = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"]

    public var home: URL
    public var systemCandidates: [String]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, systemCandidates: [String] = ClaudeLocator.systemCandidates) {
        self.home = home
        self.systemCandidates = systemCandidates
    }

    public func candidates(custom: String?) -> [URL] {
        var paths: [URL] = []
        if Self.isSet(custom), let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines) {
            paths.append(custom.hasPrefix("~/") ? home.appending(path: String(custom.dropFirst(2))) : URL(filePath: custom))
        }
        paths.append(home.appending(path: ".local/bin/claude"))
        paths.append(contentsOf: systemCandidates.map { URL(filePath: $0) })
        paths.append(home.appending(path: ".claude/local/claude"))
        return paths
    }

    public func locate(custom: String?) -> URL? {
        let candidates = candidates(custom: custom)
        let searched = Self.isSet(custom) ? Array(candidates.prefix(1)) : candidates
        return searched
            .lazy
            .map { $0.resolvingSymlinksInPath() }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) && !Self.isDirectory($0) }
    }

    public static func isSet(_ custom: String?) -> Bool {
        custom?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
