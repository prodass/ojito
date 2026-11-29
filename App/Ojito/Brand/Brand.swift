import SwiftUI

enum Brand {
    enum Colors {
        static let sclera = Color(hex: 0xF5F5F7)
        static let pupil = Color(hex: 0x06171D)
        static let glassTop = Color.white.opacity(0.26)
        static let glassBottom = Color.white.opacity(0.06)
        static let glassEdge = Color.white.opacity(0.42)
        static let rackSlot = Color.white.opacity(0.5)
        static let brow = Color.white.opacity(0.75)
        static let snore = Color.white.opacity(0.6)
        static let ledHaloOpacity = 0.28
    }

    enum Motion {
        static let blinkInterval: ClosedRange<Double> = 4...7
        static let blinkHold: Duration = .milliseconds(120)
    }
}
