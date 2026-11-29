import SwiftUI

struct SummaryTile: View {
    let title: String
    let value: String
    let numericValue: Double
    var suffix: String?
    var suffixFont: Font = .system(size: 24, weight: .medium)
    var tint: Color = Theme.Colors.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(value)
                    .font(Theme.Fonts.metricBig)
                    .foregroundStyle(tint)
                    .numericTransition(numericValue)
                if let suffix {
                    Text(suffix)
                        .font(suffixFont)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .lineLimit(1)
        }
        .padding(Theme.Metrics.tilePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.bgCard, in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, suffix].compactMap(\.self).joined())
    }
}

#Preview {
    HStack(spacing: 12) {
        SummaryTile(title: "En línea", value: "3", numericValue: 3, suffix: " / 4")
        SummaryTile(title: "CPU promedio", value: "38%", numericValue: 38)
        SummaryTile(title: "Alertas activas", value: "2", numericValue: 2, tint: Theme.Colors.warn)
        SummaryTile(title: "Tráfico total", value: "↓ 6,1", numericValue: 6.1, suffix: " MB/s", suffixFont: .system(size: 14, weight: .medium))
    }
    .padding(24)
    .frame(width: 900)
    .background(Theme.Colors.bgWindow)
}
