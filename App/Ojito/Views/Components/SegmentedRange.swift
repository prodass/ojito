import SwiftUI

struct SegmentedRange: View {
    @Binding var selection: HistoryRange

    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(HistoryRange.allCases) { range in
                segment(range)
            }
        }
        .padding(2)
        .background(Theme.Colors.bgCard, in: RoundedRectangle(cornerRadius: Theme.Metrics.buttonRadius))
        .animation(reduceMotion ? nil : Theme.Motion.tap, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rango de tiempo")
    }

    private func segment(_ range: HistoryRange) -> some View {
        let isSelected = range == selection
        return Button {
            selection = range
        } label: {
            Text(range.label)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Theme.Colors.textPrimary : Theme.Colors.textMuted)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: Theme.Metrics.badgeRadius)
                            .fill(Theme.Colors.controlRaised)
                            .matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!range.isAvailable)
        .opacity(range.isAvailable ? 1 : 0.4)
        .help(range.isAvailable ? Text(range.label) : Text("Próximamente: requiere historial persistente"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var range = HistoryRange.fifteenMinutes
    SegmentedRange(selection: $range)
        .padding(24)
        .background(Theme.Colors.bgWindow)
}
