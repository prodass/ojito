import SwiftUI

struct DetailPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                content
            }
            .contentColumn()
            .padding(.top, DetailLayout.pageTop)
            .padding(.bottom, Theme.Spacing.section)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

struct DetailColumns<Content: View>: View {
    var minimum: CGFloat = DetailLayout.columnMinimum
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Theme.Spacing.column) {
                ForEach(subviews: content) { subview in
                    subview.frame(minWidth: minimum, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: Theme.Spacing.column) {
                content
            }
        }
    }
}

extension View {
    func contentColumn() -> some View {
        frame(maxWidth: Theme.Spacing.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.section)
            .frame(maxWidth: .infinity)
    }
}

struct SeeAllButton: View {
    let tab: DetailTab
    let open: (DetailTab) -> Void
    var title = "Ver todo"

    @State private var isHovered = false

    var body: some View {
        Button {
            open(tab)
        } label: {
            HStack(spacing: Theme.Spacing.hairline) {
                Text(title)
                Image(systemName: "arrow.right")
                    .imageScale(.small)
                    .offset(x: isHovered ? 2 : 0)
            }
            .font(Theme.Fonts.rowAction)
            .foregroundStyle(Theme.Colors.accent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(Theme.Motion.tap, value: isHovered)
        .help("Abrir \(tab.title) (⌘\(tab.shortcutNumber))")
        .accessibilityLabel("\(title) en \(tab.title)")
    }
}

struct MiniSparkline: View {
    let values: [Double]
    let color: Color
    var maxValue: Double?
    var filled = true

    var body: some View {
        let scale = maxValue.map { 0...$0 } ?? Self.fittedScale(values)
        ZStack {
            if filled {
                SparkPath(values: values, scale: scale, isClosed: true)
                    .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            }
            SparkPath(values: values, scale: scale, isClosed: false)
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }

    static func fittedScale(_ values: [Double]) -> ClosedRange<Double> {
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let span = max(high - low, max(abs(high) * 0.1, 0.5))
        return max(0, low - span * 0.6)...(high + span * 0.25)
    }
}

private struct SparkPath: Shape {
    let values: [Double]
    let scale: ClosedRange<Double>
    let isClosed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        let step = rect.width / CGFloat(values.count - 1)
        let points = values.enumerated().map { index, value in
            CGPoint(x: CGFloat(index) * step, y: rect.maxY - CGFloat(min(max((value - scale.lowerBound) / (scale.upperBound - scale.lowerBound), 0), 1)) * rect.height)
        }
        path.move(to: points[0])
        for (previous, point) in zip(points, points.dropFirst()) {
            let middle = (previous.x + point.x) / 2
            path.addCurve(to: point, control1: CGPoint(x: middle, y: previous.y), control2: CGPoint(x: middle, y: point.y))
        }
        if isClosed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

struct CapacityBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(Theme.Colors.track)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(color.gradient)
                    .scaleEffect(x: max(0.02, min(fraction, 1)), anchor: .leading)
            }
            .frame(height: Theme.Metrics.barHeight)
            .animation(Theme.Motion.state, value: fraction)
            .accessibilityHidden(true)
    }
}

extension Array where Element == ChartPoint {
    func sparkValues(_ count: Int = DetailSeries.sparkPoints) -> [Double] {
        guard self.count > count else { return map(\.value) }
        let stride = Double(self.count - 1) / Double(count - 1)
        return (0..<count).map { self[Int((Double($0) * stride).rounded())].value }
    }
}

enum DetailLayout {
    static let columnMinimum: CGFloat = 340
    static let pageTop: CGFloat = Theme.Spacing.tight
}
