import SwiftUI

struct DetailCard<Accessory: View, Content: View>: View {
    let title: String
    var tint: Color?
    let accessory: Accessory
    let content: Content

    init(
        title: String,
        tint: Color? = nil,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.tint = tint
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            HStack(alignment: .center, spacing: Theme.Spacing.tight) {
                Text(title)
                    .overlineStyle()
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.tight)
                accessory
            }
            .frame(minHeight: DetailCardMetrics.headerHeight)
            content
        }
        .padding(Theme.Spacing.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surface(tint: tint)
        .animation(Theme.Motion.state, value: tint == nil)
    }
}

extension DetailCard where Accessory == EmptyView {
    init(title: String, tint: Color? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, tint: tint, accessory: { EmptyView() }, content: content)
    }
}

enum DetailCardMetrics {
    static let headerHeight: CGFloat = 24
}

#Preview {
    HStack(alignment: .top, spacing: Theme.Spacing.group) {
        DetailCard(title: "Contenedores") {
            Button("Ver todo") {}
                .buttonStyle(.plain)
        } content: {
            Text("3 de 4 corriendo")
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        DetailCard(title: "Servicios", tint: Theme.Colors.danger) {
            Text("Falló backup.timer")
                .foregroundStyle(Theme.Colors.dangerText)
        }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(Theme.Spacing.column)
    .frame(width: 900)
    .background(AmbientBackground(mood: .attention))
}
