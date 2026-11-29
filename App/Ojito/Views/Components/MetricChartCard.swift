import Charts
import SwiftUI

struct MetricChartCard: View {
    let title: String
    let value: String
    let numericValue: Double
    let footnote: String
    let points: [ChartPoint]
    let color: Color
    var fillOpacity = 0.3
    var secondaryPoints: [ChartPoint] = []
    var secondaryColor = Theme.Colors.netOut
    let domain: ClosedRange<Double>
    let window: ClosedRange<Date>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                    .shadow(color: color.opacity(0.8), radius: 3)
                    .accessibilityHidden(true)
                Text(title)
                    .overlineStyle()
                Spacer(minLength: 8)
            }
            Text(value)
                .font(Theme.Fonts.metricBig)
                .foregroundStyle(Theme.Colors.textPrimary)
                .numericTransition(numericValue)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            chart
                .frame(height: Theme.Metrics.chartHeight)
                .accessibilityLabel("Gráfico de \(title)")
                .accessibilityValue("Valor actual \(value)")
            Text(footnote)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
        }
        .padding(Theme.Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private var guides: [Double] {
        let span = domain.upperBound - domain.lowerBound
        return [0.25, 0.5, 0.75].map { domain.lowerBound + span * $0 }
    }

    private var chart: some View {
        Chart {
            ForEach(guides, id: \.self) { guide in
                RuleMark(y: .value("Guía", guide))
                    .foregroundStyle(Theme.Colors.hairline)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }
            ForEach(points) { point in
                AreaMark(x: .value("Hora", point.date), y: .value(title, point.value))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(fillOpacity), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Hora", point.date), y: .value(title, point.value), series: .value("Serie", "principal"))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(secondaryPoints) { point in
                LineMark(x: .value("Hora", point.date), y: .value(title, point.value), series: .value("Serie", "secundaria"))
                    .foregroundStyle(secondaryColor)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: window)
        .chartYScale(domain: domain)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame, let head = points.last,
                   let position = proxy.position(for: (x: head.date, y: head.value)) {
                    let origin = geometry[plotFrame].origin
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                        .background(Circle().fill(color.opacity(0.25)).padding(-5))
                        .shadow(color: color.opacity(0.9), radius: 6)
                        .position(x: origin.x + position.x, y: origin.y + position.y)
                        .animation(reduceMotion ? nil : Theme.Motion.state, value: head.value)
                }
            }
        }
    }
}

#Preview {
    let points = PreviewData.series([28, 31, 30, 36, 42, 38, 33, 35, 40, 52, 47, 37, 32, 34, 30, 33, 36, 34])
    MetricChartCard(
        title: "CPU",
        value: "34%",
        numericValue: 34,
        footnote: "Load average 1,12 · 0,98 · 0,87",
        points: points,
        color: Theme.Colors.accent,
        domain: 0...100,
        window: points.first!.date...points.last!.date)
        .padding(24)
        .frame(width: 380)
        .background(AmbientBackground(mood: .calm))
}
