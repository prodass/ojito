import SwiftUI

struct SegmentedRange: View {
    @Binding var selection: HistoryRange

    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(HistoryRange.allCases) { range in
                    segment(range)
                }
            }
        }
        .padding(3)
        .background(Theme.Colors.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.Colors.hairline, lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rango de tiempo")
    }

    private func segment(_ range: HistoryRange) -> some View {
        let isSelected = range == selection
        return Button {
            withAnimation(reduceMotion ? nil : Theme.Motion.emphasis) { selection = range }
        } label: {
            Text(range.label)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Theme.Colors.textPrimary : Theme.Colors.textMuted)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background {
                    if isSelected { thumb }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!range.isAvailable)
        .opacity(range.isAvailable ? 1 : 0.4)
        .help(range.isAvailable ? Text(range.label) : Text("Próximamente: requiere historial persistente"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var thumb: some View {
        if reduceTransparency {
            Capsule()
                .fill(Theme.Colors.controlRaised)
                .matchedGeometryEffect(id: "selection", in: namespace)
        } else {
            Color.clear
                .glassEffect(Glass.regular.tint(Theme.Colors.accent.opacity(0.35)).interactive(), in: Capsule())
                .glassEffectID("selection", in: namespace)
        }
    }
}

#Preview {
    @Previewable @State var range = HistoryRange.fifteenMinutes
    SegmentedRange(selection: $range)
        .padding(24)
        .background(AmbientBackground(mood: .calm))
}
