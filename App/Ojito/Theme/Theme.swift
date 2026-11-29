import SwiftUI
import OjitoCore

/// Tokens de diseño. Fuente: docs/DESIGN.md. No uses hex sueltos en las vistas.
enum Theme {
    enum Colors {
        static let bgWindow = Color(hex: 0x1C1C1E)
        static let bgToolbar = Color(hex: 0x232325)
        static let bgSidebar = Color(hex: 0x202022)
        static let bgCard = Color(hex: 0x2C2C2E)
        static let bgControl = Color(hex: 0x3A3A3C)
        static let border = Color(hex: 0x38383A)
        static let textPrimary = Color(hex: 0xF5F5F7)
        static let textSecondary = Color(hex: 0xA1A1A6)
        static let textTertiary = Color(hex: 0x98989D)
        static let accent = Color(hex: 0x0A84FF)
        static let ok = Color(hex: 0x30D158)
        static let warn = Color(hex: 0xFF9F0A)
        static let danger = Color(hex: 0xFF453A)
        static let memory = Color(hex: 0xBF5AF2)
        static let netIn = Color(hex: 0x64A8FF)
        static let netOut = Color(hex: 0xFF9F0A)
    }

    enum Fonts {
        static let title = Font.system(size: 24, weight: .bold)
        static let headline = Font.system(size: 18, weight: .semibold)
        static let cardTitle = Font.system(size: 15, weight: .semibold)
        static let body = Font.system(size: 13)
        static let bodyMedium = Font.system(size: 13, weight: .medium)
        static let caption = Font.system(size: 12)
        static let overline = Font.system(size: 11, weight: .semibold)
        static let metricBig = Font.system(size: 24, weight: .bold).monospacedDigit()
        static let mono = Font.system(size: 12, design: .monospaced)
    }

    enum Metrics {
        static let windowPadding: CGFloat = 24
        static let sectionGap: CGFloat = 24
        static let cardGap: CGFloat = 16
        static let cardPadding: CGFloat = 18
        static let cardRadius: CGFloat = 12
        static let buttonRadius: CGFloat = 8
        static let badgeRadius: CGFloat = 6
        static let barHeight: CGFloat = 6
    }

    enum Motion {
        static let tap = Animation.snappy(duration: 0.2)
        static let state = Animation.smooth(duration: 0.35)
        static let layout = Animation.smooth(duration: 0.3)
        static let emphasis = Animation.bouncy(duration: 0.4, extraBounce: 0.1)
        static let stagger: Double = 0.03
    }

    /// Color de una barra de uso según los umbrales visuales (< 75 ok, 75–89 warn, ≥ 90 danger).
    static func usageColor(_ percent: Double) -> Color {
        percent >= 90 ? Colors.danger : percent >= 75 ? Colors.warn : Colors.ok
    }

    static func statusColor(_ status: ServerStatus) -> Color {
        switch status {
        case .online: Colors.ok
        case .attention: Colors.warn
        case .down: Colors.danger
        case .unknown: Colors.textTertiary
        }
    }

    static func statusLabel(_ status: ServerStatus) -> String {
        switch status {
        case .online: "En línea"
        case .attention: "Atención"
        case .down: "Caído"
        case .unknown: "Conectando…"
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
