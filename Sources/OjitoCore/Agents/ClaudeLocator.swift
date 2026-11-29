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
        if let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            paths.append(custom.hasPrefix("~/") ? home.appending(path: String(custom.dropFirst(2))) : URL(filePath: custom))
        }
        paths.append(home.appending(path: ".local/bin/claude"))
        paths.append(contentsOf: systemCandidates.map { URL(filePath: $0) })
        paths.append(home.appending(path: ".claude/local/claude"))
        return paths
    }

    public func locate(custom: String?) -> URL? {
        candidates(custom: custom)
            .lazy
            .map { $0.resolvingSymlinksInPath() }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) && !Self.isDirectory($0) }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
