import Foundation
import NIOCore
import Testing
@testable import OjitoCore

@Suite("ConnectFailure")
struct ConnectFailureTests {
    @Test func reconoceElPuertoCerrado() {
        #expect(ConnectFailure(IOError(errnoCode: ECONNREFUSED, reason: "connect")) == .refused)
    }

    @Test func reconoceLaRedInalcanzable() {
        #expect(ConnectFailure(IOError(errnoCode: EHOSTUNREACH, reason: "connect")) == .unreachable)
        #expect(ConnectFailure(IOError(errnoCode: ENETUNREACH, reason: "connect")) == .unreachable)
        #expect(ConnectFailure(ChannelError.connectTimeout(.seconds(5))) == .unreachable)
    }

    @Test func reconoceElCorteDelServidor() {
        #expect(ConnectFailure(ChannelError.eof) == .closedByServer)
        #expect(ConnectFailure(ChannelError.ioOnClosedChannel) == .closedByServer)
        #expect(ConnectFailure(IOError(errnoCode: ECONNRESET, reason: "read")) == .closedByServer)
    }

    @Test func loDemasQuedaComoDesconocido() {
        #expect(ConnectFailure(CancellationError()) == .unknown("CancellationError"))
    }

    @Test func cadaFallaTieneUnMensajeQueNombraElPuerto() {
        let server = ServerConfig(name: "smx", host: "203.0.113.20", port: 22432, auth: .password)
        #expect(ConnectFailure.refused.message(for: server).contains("22432"))
        #expect(ConnectFailure.unreachable.message(for: server).contains("22432"))
    }
}
