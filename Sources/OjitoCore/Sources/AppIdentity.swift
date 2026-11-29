import Foundation

public enum AppIdentity {
    public static let name = "Ojito"
    public static let bundleIdentifier = "com.simix.ojito"
    public static let keychainService = bundleIdentifier

    public static func applicationSupportDirectory(fileManager: FileManager = .default) throws -> URL {
        try fileManager
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appending(path: name, directoryHint: .isDirectory)
    }
}
