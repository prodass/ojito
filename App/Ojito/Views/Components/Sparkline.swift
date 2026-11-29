import SwiftUI

struct Sparkline: View {
    let values: [Double]
    var maxValue: Double = 100
    var color = Theme.Colors.accent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SparklineShape(values: values, head: values.last ?? 0, maxValue: maxValue)
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .frame(height: 44)
            .animation(reduceMotion ? nil : Theme.Motion.state, value: values.last)
    }
}

private struct SparklineShape: Shape {
    var values: [Double]
    var head: Double
    var maxValue: Double

    var animatableData: Double {
        get { head }
        set { head = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard values.count > 1, maxValue > 0 else { return Path() }
        let inset: CGFloat = 2
        let step = rect.width / CGFloat(values.count - 1)
        func y(_ value: Double) -> CGFloat {
            let ratio = CGFloat(min(max(value, 0), maxValue) / maxValue)
            return rect.maxY - inset - ratio * (rect.height - inset * 2)
        }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: y(values[0])))
        for index in values.indices.dropFirst().dropLast() {
            path.addLine(to: CGPoint(x: rect.minX + step * CGFloat(index), y: y(values[index])))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: y(head)))
        return path
    }
}

#Preview {
    Sparkline(values: PreviewData.cpuValues)
        .padding(18)
        .frame(width: 320)
        .background(Theme.Colors.bgCard)
}
