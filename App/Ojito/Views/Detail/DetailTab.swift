import SwiftUI
import OjitoCore

enum DetailTab: Int, CaseIterable, Identifiable {
    case summary, containers, servicesAndDisks, processes, traffic, log

    var id: Self { self }

    var title: String {
        switch self {
        case .summary: "Resumen"
        case .containers: "Contenedores"
        case .servicesAndDisks: "Servicios y discos"
        case .processes: "Procesos"
        case .traffic: "Tráfico"
        case .log: "Registro"
        }
    }

    var symbol: String {
        switch self {
        case .summary: "square.grid.2x2"
        case .containers: "shippingbox"
        case .servicesAndDisks: "gearshape.2"
        case .processes: "cpu"
        case .traffic: "arrow.left.arrow.right"
        case .log: "list.bullet.rectangle"
        }
    }

    var visibleSections: Set<MetricSection> {
        switch self {
        case .summary: [.nginx, .processes]
        case .traffic: [.nginx]
        case .processes: [.processes]
        case .containers, .servicesAndDisks, .log: []
        }
    }

    var shortcutNumber: Int { rawValue + 1 }

    var shortcut: KeyEquivalent { KeyEquivalent(Character(String(shortcutNumber))) }
}

struct DetailTabBar: View {
    @Binding var selection: DetailTab
    let problems: [DetailTab: IssueSeverity]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            strip(.titleAndIcon)
            strip(.title)
            strip(.icon)
        }
        .accessibilityLabel("Secciones del servidor")
    }

    private func strip(_ style: GlassSegmentStyle) -> some View {
        GlassSegments(options: DetailTab.allCases, selection: $selection, style: style) { tab in
            GlassSegmentLabel(title: tab.title, symbol: tab.symbol, badge: problems[tab]?.color)
        }
        .keyboardShortcuts { $0.shortcut }
        .help { "\($0.title) (⌘\($0.shortcutNumber))" }
    }
}

struct ChartRangePicker: View {
    @Binding var selection: HistoryRange

    var body: some View {
        GlassSegments(options: HistoryRange.chartRanges, selection: $selection, style: .title, compact: true) { range in
            GlassSegmentLabel(title: range.label, symbol: nil, badge: nil)
        }
        .accessibilityLabel("Rango de tiempo")
    }
}

enum GlassSegmentStyle {
    case titleAndIcon, title, icon
}

struct GlassSegmentLabel {
    let title: String
    let symbol: String?
    let badge: Color?
}

struct GlassSegments<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let style: GlassSegmentStyle
    var compact = false
    let label: (Option) -> GlassSegmentLabel
    var shortcut: ((Option) -> KeyEquivalent)?
    var helpText: ((Option) -> String)?

    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(options: [Option], selection: Binding<Option>, style: GlassSegmentStyle, compact: Bool = false, label: @escaping (Option) -> GlassSegmentLabel) {
        self.options = options
        self._selection = selection
        self.style = style
        self.compact = compact
        self.label = label
    }

    func keyboardShortcuts(_ shortcut: @escaping (Option) -> KeyEquivalent) -> Self {
        var copy = self
        copy.shortcut = shortcut
        return copy
    }

    func help(_ text: @escaping (Option) -> String) -> Self {
        var copy = self
        copy.helpText = text
        return copy
    }

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(options, id: \.self) { option in
                    segment(option)
                }
            }
        }
        .padding(3)
        .background(Theme.Colors.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.Colors.hairline, lineWidth: 1) }
        .fixedSize()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func segment(_ option: Option) -> some View {
        let isSelected = option == selection
        let content = label(option)
        let button = Button {
            withAnimation(reduceMotion ? nil : Theme.Motion.emphasis) { selection = option }
        } label: {
            labelView(content)
                .font(.system(size: compact ? 11.5 : 12, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Theme.Colors.textPrimary : Theme.Colors.textMuted)
                .padding(.horizontal, style == .icon ? 12 : (compact ? 12 : 14))
                .frame(height: compact ? 26 : 28)
                .modifier(SelectionGlass(isSelected: isSelected, namespace: namespace, reduceTransparency: reduceTransparency))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(helpText?(option) ?? content.title)
        .accessibilityLabel(content.badge == nil ? content.title : "\(content.title), con problemas")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        if let shortcut {
            button.keyboardShortcut(shortcut(option), modifiers: .command)
        } else {
            button
        }
    }

    @ViewBuilder
    private func labelView(_ content: GlassSegmentLabel) -> some View {
        HStack(spacing: 6) {
            switch style {
            case .titleAndIcon:
                if let symbol = content.symbol { Image(systemName: symbol) }
                Text(content.title)
            case .title:
                Text(content.title)
            case .icon:
                Image(systemName: content.symbol ?? "circle")
            }
            if let badge = content.badge {
                Circle()
                    .fill(badge)
                    .frame(width: 6, height: 6)
                    .shadow(color: badge.opacity(0.8), radius: 3)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.state, value: content.badge == nil)
    }
}

private struct SelectionGlass: ViewModifier {
    let isSelected: Bool
    let namespace: Namespace.ID
    let reduceTransparency: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if !isSelected {
            content
        } else if reduceTransparency {
            content.background {
                Capsule()
                    .fill(Theme.Colors.controlRaised)
                    .matchedGeometryEffect(id: "selection", in: namespace)
            }
        } else {
            content
                .glassEffect(Glass.regular.tint(Theme.Colors.accent.opacity(0.35)).interactive(), in: Capsule())
                .glassEffectID("selection", in: namespace)
        }
    }
}

#Preview {
    @Previewable @State var tab = DetailTab.summary
    @Previewable @State var range = HistoryRange.fifteenMinutes
    VStack(alignment: .leading, spacing: 16) {
        DetailTabBar(selection: $tab, problems: [.containers: .critical, .servicesAndDisks: .warning])
        ChartRangePicker(selection: $range)
    }
    .padding(24)
    .background(AmbientBackground(mood: .calm))
}
