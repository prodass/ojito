import SwiftUI

struct Sparkline: View {
    let values: [Double]
    var maxValue: Double = 100
    var color = Theme.Colors.accent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let head = values.last ?? 0
        ZStack {
            SparklineShape(values: values, head: head, maxValue: maxValue, isClosed: true)
                .fill(LinearGradient(colors: [color.opacity(0.32), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            SparklineShape(values: values, head: head, maxValue: maxValue, isClosed: false)
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .shadow(color: color.opacity(0.5), radius: 4, y: 1)
        }
        .frame(height: Theme.Metrics.sparklineHeight)
        .animation(reduceMotion ? nil : Theme.Motion.state, value: head)
    }
}

private struct SparklineShape: Shape {
    var values: [Double]
    var head: Double
    var maxValue: Double
    var isClosed: Bool

    var animatableData: Double {
        get { head }
        set { head = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard values.count > 1, maxValue > 0 else { return Path() }
        let inset: CGFloat = 3
        let step = rect.width / CGFloat(values.count - 1)
        func y(_ value: Double) -> CGFloat {
            let ratio = CGFloat(min(max(value, 0), maxValue) / maxValue)
            return rect.maxY - inset - ratio * (rect.height - inset * 2)
        }
        let points = values.indices.map { index in
            CGPoint(x: rect.minX + step * CGFloat(index), y: y(index == values.count - 1 ? head : values[index]))
        }
        var path = Path()
        path.move(to: points[0])
        for (previous, point) in zip(points, points.dropFirst()) {
            let midX = (previous.x + point.x) / 2
            path.addCurve(to: point, control1: CGPoint(x: midX, y: previous.y), control2: CGPoint(x: midX, y: point.y))
        }
        if isClosed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

#Preview {
    Sparkline(values: PreviewData.cpuValues)
        .padding(18)
        .frame(width: 320)
        .background(Theme.Colors.canvas)
}
