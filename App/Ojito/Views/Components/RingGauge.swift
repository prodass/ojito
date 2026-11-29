import SwiftUI

struct RingGauge: View {
    let percent: Double?
    var color: Color?
    var diameter: CGFloat = Theme.Metrics.ringSmall
    var lineWidth: CGFloat = Theme.Metrics.ringLine

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let value = percent ?? 0
        let tint = color ?? Theme.usageColor(value)
        ZStack {
            Circle()
                .stroke(Theme.Colors.track, lineWidth: lineWidth)
            RingArc(fraction: value / 100)
                .stroke(
                    AngularGradient(colors: [tint.opacity(0.55), tint], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(value, 1) / 100)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(percent == nil ? 0 : 0.45), radius: lineWidth)
        }
        .frame(width: diameter, height: diameter)
        .padding(lineWidth / 2)
        .animation(reduceMotion ? nil : Theme.Motion.state, value: value)
        .accessibilityHidden(true)
    }
}

private struct RingArc: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let clamped = min(max(fraction, 0), 1)
        guard clamped > 0 else { return path }
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: min(rect.width, rect.height) / 2,
            startAngle: .zero,
            endAngle: .degrees(360 * clamped),
            clockwise: false)
        return path
    }
}

struct RingMetric: View {
    let label: String
    let percent: Double?
    var color: Color?
    var detail: String?

    var body: some View {
        HStack(spacing: 10) {
            RingGauge(percent: percent, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(Format.percent(percent))
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.usageTextColor(percent))
                    .numericTransition(percent?.rounded() ?? 0)
                Text(detail ?? label)
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Format.percent(percent))
    }
}

struct HeroRing: View {
    let label: String
    let percent: Double?
    var color: Color?
    var caption: String?

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RingGauge(percent: percent, color: color, diameter: Theme.Metrics.ringLarge, lineWidth: 7)
                Text(Format.percent(percent))
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.usageTextColor(percent))
                    .numericTransition(percent?.rounded() ?? 0)
            }
            VStack(spacing: 2) {
                Text(label)
                    .overlineStyle()
                if let caption {
                    Text(caption)
                        .font(Theme.Fonts.small)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([Format.percent(percent), caption].compactMap(\.self).joined(separator: ", "))
    }
}

#Preview {
    HStack(spacing: 28) {
        RingMetric(label: "RAM", percent: 61)
        RingMetric(label: "Disco", percent: 91)
        RingMetric(label: "CPU", percent: nil)
        HeroRing(label: "CPU", percent: 34, color: Theme.Colors.accent, caption: "1,12 · 0,98 · 0,87")
        HeroRing(label: "Memoria", percent: 78, color: Theme.Colors.memory, caption: "6,2 / 8 GB")
    }
    .padding(32)
    .background(Theme.Colors.canvas)
}
