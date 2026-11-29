import SwiftUI

struct HistoryStatsRow: View {
    let series: [HistorySeries]
    let scale: HistoryScale
    var latestTitle = "Ahora"

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.inner) {
            ForEach(series) { item in
                if let stats = item.stats {
                    HStack(alignment: .top, spacing: Theme.Spacing.inner) {
                        if series.count > 1 {
                            HStack(spacing: Theme.Spacing.tight) {
                                Circle().fill(item.color).frame(width: 8, height: 8)
                                Text(item.name)
                                    .font(Theme.Fonts.bodyMedium)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                            }
                            .frame(width: 110, alignment: .leading)
                        }
                        stat(latestTitle, stats.now, emphasized: true)
                        stat("Mínimo", stats.minimum)
                        stat("Promedio", stats.average)
                        stat("Máximo", stats.maximum)
                        stat("P95", stats.p95)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func stat(_ title: String, _ value: Double, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            Text(title)
                .overlineStyle()
            Text(scale.exact(value))
                .font(emphasized ? Theme.Fonts.metricBig : Theme.Fonts.metricSmall)
                .foregroundStyle(emphasized ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .numericTransition(value)
        }
        .padding(Theme.Spacing.inner)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
