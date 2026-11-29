import Foundation
import Synchronization

public struct AgentLaunch: Equatable, Sendable {
    public var executable: URL
    public var arguments: [String]
    public var environment: [String: String]
    public var workingDirectory: URL
    public var input: Data
}

public struct AgentExit: Equatable, Sendable {
    public var status: Int32
    public var stderr: String

    public init(status: Int32, stderr: String) {
        self.status = status
        self.stderr = stderr
    }
}

public protocol AgentProcess: Sendable {
    var output: AsyncStream<Data> { get }
    func terminate()
    func exit() async -> AgentExit
}

public protocol AgentLauncher: Sendable {
    func launch(_ launch: AgentLaunch) throws -> any AgentProcess
}

public struct SystemAgentLauncher: AgentLauncher {
    public init() {}

    public func launch(_ launch: AgentLaunch) throws -> any AgentProcess {
        try SystemAgentProcess(launch)
    }
}

final class SystemAgentProcess: AgentProcess, @unchecked Sendable {
    static let stderrLimit = 4096
    static let killGrace: DispatchTimeInterval = .seconds(2)

    let output: AsyncStream<Data>
    private let process = Process()
    private let exitStatus: AsyncStream<Int32>
    private let stderrBuffer = StderrBuffer()
    private let input: FileHandle

    init(_ launch: AgentLaunch) throws {
        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        let (output, outputContinuation) = AsyncStream.makeStream(of: Data.self)
        let (exitStatus, exitContinuation) = AsyncStream.makeStream(of: Int32.self, bufferingPolicy: .bufferingNewest(1))
        self.output = output
        self.exitStatus = exitStatus

        process.executableURL = launch.executable
        process.arguments = launch.arguments
        process.environment = launch.environment
        process.currentDirectoryURL = launch.workingDirectory
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                outputContinuation.finish()
            } else {
                outputContinuation.yield(data)
            }
        }
        let buffer = stderrBuffer
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            buffer.append(data, limit: Self.stderrLimit)
        }
        process.terminationHandler = { finished in
            exitContinuation.yield(finished.terminationStatus)
            exitContinuation.finish()
        }

        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        input = stdin.fileHandleForWriting
        try process.run()
        send(launch.input)
    }

    func send(_ data: Data) {
        try? input.write(contentsOf: data)
        try? input.close()
    }

    func terminate() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        let process = process
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.killGrace) {
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    func exit() async -> AgentExit {
        var status: Int32 = -1
        for await value in exitStatus { status = value }
        let stderr = stderrBuffer.text
        return AgentExit(status: status, stderr: stderr)
    }
}

private final class StderrBuffer: Sendable {
    private let data = Mutex(Data())

    func append(_ chunk: Data, limit: Int) {
        data.withLock { stored in
            stored.append(chunk.prefix(max(0, limit - stored.count)))
        }
    }

    var text: String {
        data.withLock { String(decoding: $0, as: UTF8.self) }
    }
}
