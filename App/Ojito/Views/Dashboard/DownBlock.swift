import SwiftUI
import OjitoCore

struct DownBlock: View {
    let server: ServerConfig
    let since: Date

    @Environment(MonitorStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sin respuesta desde \(Text(.currentDate, format: .reference(to: since, allowedFields: [.minute, .hour, .day], maxFieldCount: 1))).")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.downText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if server.provider != nil {
                    Button("Encender") {}
                        .buttonStyle(DownBlockButtonStyle(isPrimary: true))
                        .disabled(true)
                        .help("Requiere la integración con el proveedor")
                }
                Button("Reintentar conexión") {
                    store.reconnect()
                }
                .buttonStyle(DownBlockButtonStyle())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 176, alignment: .leading)
        .background(Theme.Colors.downFill, in: RoundedRectangle(cornerRadius: Theme.Metrics.buttonRadius))
    }
}

#Preview {
    DownBlock(server: PreviewData.downServer, since: .now.addingTimeInterval(-360))
        .environment(MonitorStore.bootstrap())
        .environment(\.locale, Format.locale)
        .padding(18)
        .frame(width: 360)
        .background(Theme.Colors.bgCard)
}
