import Citadel
import NIOSSH
import SSHCompat
import Testing
@testable import OjitoCore

@Suite("EtmTolerantAES256GCM")
struct EtmTolerantGCMTests {
    @Test func usaElMismoCifradoQueNIOSSH() throws {
        #expect(EtmTolerantAES256GCM.cipherName == "aes256-gcm@openssh.com")
        #expect(EtmTolerantAES256GCM.cipherBlockSize == 16)
        let sizes = try EtmTolerantAES256GCM.keySizes(forMac: "hmac-sha2-512-etm@openssh.com")
        #expect(sizes.encryptionKeySize == 32)
        #expect(sizes.ivSize == 12)
    }

    @Test func ofreceLosMACsDeLosServidoresEndurecidosYElDeSiempre() {
        #expect(EtmTolerantAES256GCM.macNames == [
            "hmac-sha2-256-etm@openssh.com",
            "hmac-sha2-512-etm@openssh.com",
            "hmac-sha2-256",
            "hmac-sha2-512",
        ])
    }

    @Test func seSumaALosCifradosDeNIOSSHSinReemplazarlos() {
        guard case let .add(schemes) = SSHCompat.algorithms.transportProtectionSchemes else {
            Issue.record("Se esperaba agregar esquemas, no reemplazarlos")
            return
        }
        #expect(schemes.map(ObjectIdentifier.init) == [ObjectIdentifier(EtmTolerantAES256GCM.self)])
    }
}
