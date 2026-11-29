import Foundation

public enum AgentWorkspace {
    public static func directory(fileManager: FileManager = .default) throws -> URL {
        try AppIdentity.applicationSupportDirectory(fileManager: fileManager).appending(path: "agent", directoryHint: .isDirectory)
    }

    static func prepare(_ url: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }
}
