import Testing
@testable import OjitoCore

@Suite("Scrollback de la terminal")
struct TransportScrollbackTests {
    private func bytes(_ texto: String) -> [UInt8] { Array(texto.utf8) }

    @Test func sinDatosElReplayEstaVacio() {
        #expect(ScrollbackBuffer(capacity: 8).replay.isEmpty)
    }

    @Test func porDebajoDelLimiteConservaTodoEnOrden() {
        var buffer = ScrollbackBuffer(capacity: 16)

        buffer.append(bytes("hola "))
        buffer.append(bytes("mundo"))

        #expect(buffer.replay == bytes("hola mundo"))
    }

    @Test func alPasarElLimiteDescartaLoMasViejo() {
        var buffer = ScrollbackBuffer(capacity: 8)

        buffer.append(bytes("abcdef"))
        buffer.append(bytes("ghij"))

        #expect(buffer.replay == bytes("cdefghij"))
    }

    @Test func daVariasVueltasSinPerderElOrden() {
        var buffer = ScrollbackBuffer(capacity: 5)

        for letra in "abcdefghijklm" { buffer.append(bytes(String(letra))) }

        #expect(buffer.replay == bytes("ijklm"))
    }

    @Test func unBloqueMasGrandeQueElLimiteConservaSuFinal() {
        var buffer = ScrollbackBuffer(capacity: 4)
        buffer.append(bytes("xy"))

        buffer.append(bytes("0123456789"))

        #expect(buffer.replay == bytes("6789"))
    }

    @Test func elReplayNoEmpiezaEnMedioDeUnCaracterUTF8() {
        var buffer = ScrollbackBuffer(capacity: 5)

        buffer.append(bytes("añ€z"))

        #expect(buffer.replay == bytes("€z"))
    }

    @Test func sinRecortarElPrincipioQuedaIntacto() {
        var buffer = ScrollbackBuffer(capacity: 32)

        buffer.append(bytes("ñandú"))

        #expect(buffer.replay == bytes("ñandú"))
    }

    @Test func elLimitePorDefectoEsDeMedioMegabyte() {
        var buffer = ScrollbackBuffer()

        buffer.append([UInt8](repeating: 0x61, count: 600 * 1024))

        #expect(buffer.replay.count == 512 * 1024)
    }
}
