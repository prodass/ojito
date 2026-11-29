import SwiftUI
import OjitoCore

extension Theme.Colors {
    static let controlRaised = Color(hex: 0x48484A)
    static let textMuted = Color(hex: 0xC7C7CC)
    static let warnText = Color(hex: 0xFFB340)
    static let dangerText = Color(hex: 0xFF6961)
    static let downFill = Color(hex: 0x3A2224)
    static let downText = Color(hex: 0xFFB4AE)
    static let downStroke = Color(hex: 0x5A3A3C)
}

extension Theme.Fonts {
    static let metricChart = Font.system(size: 22, weight: .bold).monospacedDigit()
    static let sectionTitle = Font.system(size: 13, weight: .medium)
    static let badge = Font.system(size: 11, weight: .semibold)
    static let small = Font.system(size: 11)
    static let rowAction = Font.system(size: 12, weight: .medium)
}

extension Theme.Metrics {
    static let tileRadius: CGFloat = 10
    static let tilePadding = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
    static let chartPadding: CGFloat = 16
    static let gridMinimum: CGFloat = 320
    static let haloWidth: CGFloat = 4
}

extension Theme {
    static let badgeFillOpacity = 0.16
    static let alertBorderOpacity = 0.45

    static func usageTextColor(_ percent: Double?) -> Color {
        guard let percent else { return Colors.textPrimary }
        return percent >= 90 ? Colors.dangerText : percent >= 75 ? Colors.warnText : Colors.textPrimary
    }

    static func cardBorder(_ status: ServerStatus) -> Color {
        switch status {
        case .attention, .down: statusColor(status).opacity(alertBorderOpacity)
        case .online, .unknown: Colors.bgControl
        }
    }
}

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
