import SwiftUI

struct UsageBar: View {
    let label: String
    let percent: Double?

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 36, alignment: .leading)
            UsageTrack(percent: percent ?? 0)
            Text(Format.percent(percent))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(Theme.usageTextColor(percent))
                .numericTransition(percent ?? 0)
                .frame(width: 36, alignment: .trailing)
        }
        .font(Theme.Fonts.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Format.percent(percent))
    }
}

struct UsageTrack: View {
    let percent: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Metrics.barHeight / 2)
            .fill(Theme.Colors.bgControl)
            .overlay(alignment: .leading) {
                BarFill(fraction: percent / 100)
                    .fill(Theme.usageColor(percent))
            }
            .frame(height: Theme.Metrics.barHeight)
            .animation(reduceMotion ? nil : Theme.Motion.state, value: percent)
    }
}

private struct BarFill: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let width = rect.width * min(max(fraction, 0), 1)
        let bar = CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
        return Path(roundedRect: bar, cornerRadius: min(rect.height / 2, width / 2))
    }
}

#Preview {
    VStack(spacing: 8) {
        UsageBar(label: "CPU", percent: 34)
        UsageBar(label: "RAM", percent: 81)
        UsageBar(label: "Disco", percent: 91)
        UsageBar(label: "CPU", percent: nil)
    }
    .padding(18)
    .frame(width: 320)
    .background(Theme.Colors.bgCard)
}
