import Citadel
import NIOCore
import NIOSSH

public enum SSHCompat {
    public static let algorithms: SSHAlgorithms = {
        var algorithms = SSHAlgorithms()
        algorithms.transportProtectionSchemes = .add([EtmTolerantAES256GCM.self])
        return algorithms
    }()
}

public final class EtmTolerantAES256GCM: NIOSSHTransportProtection {
    private static let base: NIOSSHTransportProtection.Type = {
        let configuration = SSHClientConfiguration(userAuthDelegate: NoAuthentication(), serverAuthDelegate: NoAuthentication())
        guard let scheme = configuration.transportProtectionSchemes.first(where: { $0.cipherName == "aes256-gcm@openssh.com" }) else {
            preconditionFailure("NIOSSH dejó de incluir aes256-gcm@openssh.com")
        }
        return scheme
    }()

    public static var cipherName: String { base.cipherName }

    public static let macNames = [
        "hmac-sha2-256-etm@openssh.com",
        "hmac-sha2-512-etm@openssh.com",
        "hmac-sha2-256",
        "hmac-sha2-512",
    ]

    public static var cipherBlockSize: Int { base.cipherBlockSize }

    public static func keySizes(forMac mac: String?) throws -> ExpectedKeySizes {
        try base.keySizes(forMac: nil)
    }

    private let inner: NIOSSHTransportProtection

    public var macBytes: Int { inner.macBytes }

    public init(initialKeys: NIOSSHSessionKeys, mac: String?) throws {
        inner = try Self.base.init(initialKeys: initialKeys, mac: nil)
    }

    public func updateKeys(_ newKeys: NIOSSHSessionKeys) throws {
        try inner.updateKeys(newKeys)
    }

    public func decryptFirstBlock(_ source: inout ByteBuffer) throws {
        try inner.decryptFirstBlock(&source)
    }

    public func decryptAndVerifyRemainingPacket(_ source: inout ByteBuffer, sequenceNumber: UInt32) throws -> ByteBuffer {
        try inner.decryptAndVerifyRemainingPacket(&source, sequenceNumber: sequenceNumber)
    }

    public func encryptPacket(_ packet: NIOSSHEncryptablePayload, to outboundBuffer: inout ByteBuffer, sequenceNumber: UInt32) throws {
        try inner.encryptPacket(packet, to: &outboundBuffer, sequenceNumber: sequenceNumber)
    }
}

private struct NoAuthentication: NIOSSHClientUserAuthenticationDelegate, NIOSSHClientServerAuthenticationDelegate {
    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods, nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        nextChallengePromise.succeed(nil)
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        validationCompletePromise.fail(ChannelError.ioOnClosedChannel)
    }
}
