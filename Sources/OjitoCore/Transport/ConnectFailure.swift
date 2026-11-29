import Foundation
import NIOCore
import NIOPosix
import NIOSSH

enum ConnectFailure: Equatable, Sendable {
    case refused
    case unreachable
    case hostNotFound
    case negotiationFailed
    case closedByServer
    case unknown(String)

    init(_ error: any Error) {
        switch error {
        case let error as NIOConnectionError:
            if let first = error.connectionErrors.first {
                self.init(first.error)
            } else if error.dnsAError != nil || error.dnsAAAAError != nil {
                self = .hostNotFound
            } else {
                self = .unreachable
            }
        case let error as IOError:
            switch error.errnoCode {
            case ECONNREFUSED: self = .refused
            case EHOSTUNREACH, ENETUNREACH, EHOSTDOWN, ETIMEDOUT: self = .unreachable
            case ECONNRESET, EPIPE: self = .closedByServer
            default: self = .unknown("IOError(\(error.errnoCode))")
            }
        case ChannelError.connectTimeout:
            self = .unreachable
        case ChannelError.eof, ChannelError.ioOnClosedChannel, ChannelError.alreadyClosed:
            self = .closedByServer
        case let error as NIOSSHError where error.type == .keyExchangeNegotiationFailure:
            self = .negotiationFailed
        case let error as NIOSSHError where error.type == .tcpShutdown:
            self = .closedByServer
        case let error as NIOSSHError:
            self = .unknown("NIOSSHError(\(error.type))")
        default:
            self = .unknown(String(describing: type(of: error)))
        }
    }

    var label: String {
        switch self {
        case .refused: "refused"
        case .unreachable: "unreachable"
        case .hostNotFound: "hostNotFound"
        case .negotiationFailed: "negotiationFailed"
        case .closedByServer: "closedByServer"
        case let .unknown(type): "unknown:\(type)"
        }
    }

    func message(for server: ServerConfig) -> String {
        switch self {
        case .refused:
            "El servidor rechazó la conexión en el puerto \(server.port). Revisá que sshd escuche en ese puerto."
        case .unreachable:
            "No se llegó al puerto \(server.port) de \(server.host). Puede ser un firewall, una VPN o la dirección equivocada."
        case .hostNotFound:
            "No se encontró el host \(server.host)."
        case .negotiationFailed:
            "El servidor no ofrece algoritmos de cifrado compatibles con Ojito."
        case .closedByServer:
            "El servidor cortó la conexión antes de autenticar. Puede ser fail2ban, un firewall o un límite de sshd."
        case .unknown:
            "No se pudo abrir la conexión SSH."
        }
    }
}
