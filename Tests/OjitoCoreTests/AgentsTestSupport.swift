import Foundation
import Synchronization
import Testing
@testable import OjitoCore

enum AgentFixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "jsonl", subdirectory: "Fixtures/agent"))
        return try Data(contentsOf: url)
    }

    static func lines(_ name: String) throws -> [Data] {
        try data(name).split(separator: 0x0A).map { Data($0) }
    }
}

final class FakeAgentProcess: AgentProcess {
    let output: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let status: Int32
    private let stderr: String
    private let terminations = Mutex(0)

    init(chunks: [Data], finishes: Bool = true, status: Int32 = 0, stderr: String = "") {
        (output, continuation) = AsyncStream.makeStream(of: Data.self)
        self.status = status
        self.stderr = stderr
        for chunk in chunks { continuation.yield(chunk) }
        if finishes { continuation.finish() }
    }

    var terminateCount: Int { terminations.withLock { $0 } }

    func terminate() {
        terminations.withLock { $0 += 1 }
        continuation.finish()
    }

    func exit() async -> AgentExit {
        AgentExit(status: status, stderr: stderr)
    }
}

final class FakeAgentLauncher: AgentLauncher {
    private let process: FakeAgentProcess
    private let recorded = Mutex<[AgentLaunch]>([])

    init(process: FakeAgentProcess) {
        self.process = process
    }

    var launches: [AgentLaunch] { recorded.withLock { $0 } }
    var terminateCount: Int { process.terminateCount }

    func launch(_ launch: AgentLaunch) throws -> any AgentProcess {
        recorded.withLock { $0.append(launch) }
        return process
    }
}

struct TemporaryDirectory: ~Copyable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "ojito-agent-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    @discardableResult
    func executable(_ relativePath: String) throws -> URL {
        let file = url.appending(path: relativePath)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    func symlink(_ relativePath: String, to destination: URL) throws {
        let link = url.appending(path: relativePath)
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: destination)
    }
}
