import OjitoCore

extension MascotExpression {
    init(_ status: ServerStatus) {
        self = switch status {
        case .online: .calma
        case .attention: .atencion
        case .down: .caido
        case .unknown: .conectando
        }
    }
}
