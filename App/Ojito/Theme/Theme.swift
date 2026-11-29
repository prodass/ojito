import SwiftUI
import OjitoCore

enum Theme {
    enum Colors {
        static let bgWindow = Color(hex: 0x1C1C1E)
        static let bgToolbar = Color(hex: 0x232325)
        static let bgSidebar = Color(hex: 0x202022)
        static let bgCard = Color(hex: 0x2C2C2E)
        static let bgControl = Color(hex: 0x3A3A3C)
        static let controlRaised = Color(hex: 0x48484A)
        static let border = Color(hex: 0x38383A)
        static let textPrimary = Color(hex: 0xF5F5F7)
        static let textSecondary = Color(hex: 0xA1A1A6)
        static let textTertiary = Color(hex: 0x98989D)
        static let textMuted = Color(hex: 0xC7C7CC)
        static let accent = Color(hex: 0x0A84FF)
        static let ok = Color(hex: 0x30D158)
        static let warn = Color(hex: 0xFF9F0A)
        static let danger = Color(hex: 0xFF453A)
        static let memory = Color(hex: 0xBF5AF2)
        static let disk = Color(hex: 0x64D2FF)
        static let netIn = Color(hex: 0x64A8FF)
        static let netOut = Color(hex: 0xFF9F0A)
        static let warnText = Color(hex: 0xFFB340)
        static let dangerText = Color(hex: 0xFF6961)
        static let downText = Color(hex: 0xFFB4AE)

        static let canvas = Color(hex: 0x0B0C10)
        static let surface = Color.white.opacity(0.045)
        static let surfaceHover = Color.white.opacity(0.07)
        static let surfaceSolid = Color(hex: 0x1F2024)
        static let hairline = Color.white.opacity(0.07)
        static let track = Color.white.opacity(0.08)
    }

    enum Ambient {
        static let calm = Color(hex: 0x0F3550)
        static let calmGlow = Color(hex: 0x1A5C5A)
        static let attention = Color(hex: 0x4D3410)
        static let attentionGlow = Color(hex: 0x5C2E12)
        static let down = Color(hex: 0x4A1418)
        static let downGlow = Color(hex: 0x5A1A2E)
        static let neutral = Color(hex: 0x23252E)
        static let neutralGlow = Color(hex: 0x2A2438)
        static let drift: Float = 0.06
        static let period: Double = 28
        static let frameInterval: Double = 1.0 / 15
    }

    enum Fonts {
        static let display = Font.system(size: 44, weight: .bold, design: .rounded).monospacedDigit()
        static let title = Font.system(size: 28, weight: .bold)
        static let headline = Font.system(size: 20, weight: .semibold)
        static let cardTitle = Font.system(size: 15, weight: .semibold)
        static let body = Font.system(size: 13)
        static let bodyMedium = Font.system(size: 13, weight: .medium)
        static let caption = Font.system(size: 12)
        static let small = Font.system(size: 11)
        static let overline = Font.system(size: 10.5, weight: .semibold)
        static let metricHero = Font.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit()
        static let metricBig = Font.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit()
        static let metricSmall = Font.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()
        static let metricUnit = Font.system(size: 13, weight: .medium, design: .rounded)
        static let badge = Font.system(size: 11, weight: .semibold)
        static let rowAction = Font.system(size: 12, weight: .medium)
        static let mono = Font.system(size: 12, design: .monospaced)
        static let overlineTracking: CGFloat = 0.8
    }

    enum Metrics {
        static let windowPadding: CGFloat = 28
        static let sectionGap: CGFloat = 28
        static let cardGap: CGFloat = 16
        static let cardPadding: CGFloat = 20
        static let cardRadius: CGFloat = 20
        static let panelRadius: CGFloat = 28
        static let buttonRadius: CGFloat = 10
        static let badgeRadius: CGFloat = 6
        static let barHeight: CGFloat = 5
        static let ringLine: CGFloat = 5
        static let ringSmall: CGFloat = 34
        static let ringLarge: CGFloat = 76
        static let gridMinimum: CGFloat = 320
        static let sparklineHeight: CGFloat = 52
        static let chartHeight: CGFloat = 120
    }

    enum Spacing {
        static let hairline: CGFloat = 4
        static let tight: CGFloat = 8
        static let inner: CGFloat = 12
        static let group: CGFloat = 16
        static let card: CGFloat = 20
        static let column: CGFloat = 24
        static let section: CGFloat = 32
        static let contentMaxWidth: CGFloat = 1120
        static let rowHeight: CGFloat = 32
    }

    enum Motion {
        static let tap = Animation.snappy(duration: 0.2)
        static let state = Animation.smooth(duration: 0.35)
        static let layout = Animation.smooth(duration: 0.3)
        static let emphasis = Animation.bouncy(duration: 0.4, extraBounce: 0.1)
        static let hero = Animation.spring(duration: 0.5, bounce: 0.18)
        static let mood = Animation.smooth(duration: 1.6)
        static let shimmer = Animation.linear(duration: 1.4)
        static let stagger: Double = 0.035
    }

    static let badgeFillOpacity = 0.16
    static let alertGlowOpacity = 0.22
    static let alertStrokeOpacity = 0.35

    static func usageColor(_ percent: Double) -> Color {
        percent >= 90 ? Colors.danger : percent >= 75 ? Colors.warn : Colors.ok
    }

    static func usageTextColor(_ percent: Double?) -> Color {
        guard let percent else { return Colors.textPrimary }
        return percent >= 90 ? Colors.dangerText : percent >= 75 ? Colors.warnText : Colors.textPrimary
    }

    static func statusColor(_ status: ServerStatus) -> Color {
        if case .hostKeyChanged = status.connectionRejection { return Colors.danger }
        return switch status {
        case .online: Colors.ok
        case .attention: Colors.warn
        case .down: Colors.danger
        case .unknown: Colors.textTertiary
        }
    }

    static func statusLabel(_ status: ServerStatus) -> String {
        switch status.connectionRejection {
        case .hostKeyChanged: return "Llave cambiada"
        case .permissionDenied: return "Acceso denegado"
        case .localCredential: return "Credencial local"
        case .unsupported: return "No soportado"
        case nil: break
        }
        return switch status {
        case .online: "En línea"
        case .attention: "Atención"
        case .down: "Caído"
        case .unknown: "Conectando…"
        }
    }

    static func statusSymbol(_ status: ServerStatus) -> String {
        if status.connectionRejection != nil { return "lock.trianglebadge.exclamationmark.fill" }
        return switch status {
        case .online: "checkmark.circle.fill"
        case .attention: "exclamationmark.triangle.fill"
        case .down: "bolt.horizontal.circle.fill"
        case .unknown: "circle.dotted"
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
