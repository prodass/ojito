import SwiftUI
import OjitoCore

struct ServiceLogsSheet: View {
    let service: ServiceInfo
    let server: ServerConfig
    let logs: any LogStreaming

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "gearshape.2.fill")
                    .foregroundStyle(Theme.Colors.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Logs de \(service.name)")
                        .font(Theme.Fonts.cardTitle)
                    Text("journalctl · \(server.name)")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer()
                Button("Cerrar") { dismiss() }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
            }
            LiveLogsView(source: .service(service.name), server: server, logs: logs)
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 480)
    }
}

#Preview {
    ServiceLogsSheet(service: ServiceInfo(name: "orders", state: .active), server: PreviewData.server, logs: MockLogStream())
        .background(AmbientBackground(mood: .calm))
}
