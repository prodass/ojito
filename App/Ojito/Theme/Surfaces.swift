import SwiftUI

struct SurfaceBackground: View {
    var radius: CGFloat = Theme.Metrics.cardRadius
    var tint: Color?
    var isHighlighted = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(fill)
            if let tint {
                shape.fill(
                    RadialGradient(
                        colors: [tint.opacity(Theme.alertGlowOpacity), .clear],
                        center: .topLeading,
                        startRadius: 0,
                        endRadius: 320))
            }
            shape.strokeBorder(tint.map { $0.opacity(Theme.alertStrokeOpacity) } ?? Theme.Colors.hairline, lineWidth: 1)
        }
    }

    private var fill: Color {
        if reduceTransparency { return Theme.Colors.surfaceSolid }
        return isHighlighted ? Theme.Colors.surfaceHover : Theme.Colors.surface
    }
}

private struct GlassPanel: ViewModifier {
    let radius: CGFloat
    let tint: Color?
    let isInteractive: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency {
            content
                .background(Theme.Colors.surfaceSolid, in: shape)
                .overlay { shape.strokeBorder(Theme.Colors.hairline, lineWidth: 1) }
        } else {
            content.glassEffect(Glass.regular.tint(tint).interactive(isInteractive), in: shape)
        }
    }
}

private struct OverlineStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(Theme.Fonts.overline)
            .tracking(Theme.Fonts.overlineTracking)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Colors.textTertiary)
    }
}

extension View {
    func surface(radius: CGFloat = Theme.Metrics.cardRadius, tint: Color? = nil, isHighlighted: Bool = false) -> some View {
        background(SurfaceBackground(radius: radius, tint: tint, isHighlighted: isHighlighted))
    }

    func glassPanel(radius: CGFloat = Theme.Metrics.panelRadius, tint: Color? = nil, isInteractive: Bool = false) -> some View {
        modifier(GlassPanel(radius: radius, tint: tint, isInteractive: isInteractive))
    }

    func overlineStyle() -> some View {
        modifier(OverlineStyle())
    }
}
