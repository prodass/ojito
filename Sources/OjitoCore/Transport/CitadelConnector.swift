import Citadel
import NIOCore
import NIOSSH
import os
import SSHCompat
import Synchronization

struct CitadelConnector: Sendable {
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "ssh")

    let credentials: any CredentialStore
    let knownHosts: KnownHostsStore
    let timeout: Duration

    func connect(_ server: ServerConfig) async throws -> any SSHSession {
        let credential = try SSHCredentialResolver.resolve(server, store: credentials)
        nonisolated(unsafe) let method = try SSHKeyParser.authenticationMethod(username: server.username, credential: credential)
        let validator = TrustOnFirstUseValidator(host: server.host, port: server.port, store: knownHosts)
        var settings = SSHClientSettings(
            host: server.host,
            port: server.port,
            authenticationMethod: { method },
            hostKeyValidator: .custom(validator)
        )
        settings.connectTimeout = .seconds(timeout.components.seconds)
        settings.algorithms = SSHCompat.algorithms
        let finalSettings = settings
        do {
            return try await openSession(timeout: timeout) {
                CitadelSession(client: try await SSHClient.connect(to: finalSettings))
            }
        } catch {
            if let mismatch = validator.mismatch { throw mismatch }
            switch error {
            case let error as ActionError:
                throw error
            case SSHClientError.allAuthenticationOptionsFailed, CitadelError.unauthorized:
                throw ActionError.permissionDenied(SSHKeyParser.rejectionMessage(for: credential))
            default:
                let failure = ConnectFailure(error)
                Self.logger.error("No se pudo conectar: \(failure.label, privacy: .public)")
                throw ActionError.unreachable(failure.message(for: server))
            }
        }
    }
}

final class TrustOnFirstUseValidator: NIOSSHClientServerAuthenticationDelegate, Sendable {
    private let host: String
    private let port: Int
    private let store: KnownHostsStore
    private let recordedMismatch = Mutex<HostKeyMismatchError?>(nil)

    init(host: String, port: Int, store: KnownHostsStore) {
        self.host = host
        self.port = port
        self.store = store
    }

    var mismatch: HostKeyMismatchError? { recordedMismatch.withLock { $0 } }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        do {
            _ = try store.verify(host: host, port: port, openSSHKey: String(openSSHPublicKey: hostKey))
            validationCompletePromise.succeed()
        } catch {
            if let mismatch = error as? HostKeyMismatchError {
                recordedMismatch.withLock { $0 = mismatch }
            }
            validationCompletePromise.fail(error)
        }
    }
}

final class CitadelSession: SSHSession, @unchecked Sendable {
    let client: SSHClient

    init(client: SSHClient) {
        self.client = client
    }

    var isConnected: Bool { client.isConnected }

    func run(_ command: String, stdin: String?, remoteLimit: Duration?) async throws -> CommandResult {
        var stdout = ByteBuffer()
        var stderr = ByteBuffer()
        var exitCode = 0
        var completed = false
        do {
            try await client.withExec(RemoteCommand.line(for: command, stdin: stdin, remoteLimit: remoteLimit)) { inbound, outbound in
                if let stdin, !stdin.isEmpty {
                    try await outbound.write(ByteBuffer(string: stdin))
                }
                do {
                    for try await chunk in inbound {
                        switch chunk {
                        case .stdout(var buffer): stdout.writeBuffer(&buffer)
                        case .stderr(var buffer): stderr.writeBuffer(&buffer)
                        }
                    }
                } catch let failure as SSHClient.CommandFailed {
                    exitCode = failure.exitCode
                }
                completed = true
            }
        } catch {
            guard completed else { throw error }
        }
        return CommandResult(stdout: String(buffer: stdout), stderr: String(buffer: stderr), exitCode: exitCode)
    }

    func close() async {
        try? await client.close()
    }
}
