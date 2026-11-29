import Foundation
import OjitoCore

extension ServerStatus {
    var isDown: Bool {
        if case .down = self { true } else { false }
    }

    var isReachable: Bool {
        switch self {
        case .online, .attention: true
        case .down, .unknown: false
        }
    }

    var isAlert: Bool {
        switch self {
        case .attention, .down: true
        case .online, .unknown: false
        }
    }
}

extension Duration {
    var timeInterval: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
