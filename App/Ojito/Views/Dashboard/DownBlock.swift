import SwiftUI
import OjitoCore

struct DownBlock: View {
    let server: ServerConfig
    let since: Date

    @Environment(MonitorStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "bolt.horizontal.circle")
                    .font(.system(size: 30, weight: .light))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Theme.Colors.danger)
                    .symbolEffect(.breathe, isActive: isVisible && !reduceMotion)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sin respuesta")
                        .font(Theme.Fonts.bodyMedium)
                        .foregroundStyle(Theme.Colors.downText)
                    Text("Desde \(Text(.currentDate, format: .reference(to: since, allowedFields: [.minute, .hour, .day], maxFieldCount: 1))).")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if let provider = server.provider {
                        ConfirmedActionButton(
                            title: "Encender",
                            systemImage: "power",
                            confirmation: "¿Encender \(server.name) desde \(provider.kind.displayName)?",
                            confirmLabel: "Encender",
                            isDestructive: true,
                            appearance: .prominentGlass
                        ) {
                            try await store.powerOn(server.id)
                        }
                        .disabled(!store.live(server.id).canPowerOn)
                        .help(store.live(server.id).canPowerOn ? "Encender la máquina desde el proveedor" : "El proveedor no la reporta apagada")
                    }
                    Button {
                        store.retry(server.id)
                    } label: {
                        Label("Reintentar conexión", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }
}

#Preview {
    DownBlock(server: PreviewData.downServer, since: .now.addingTimeInterval(-360))
        .environment(MonitorStore.bootstrap())
        .environment(\.locale, Format.locale)
        .padding(20)
        .frame(width: 380)
        .surface(tint: Theme.Colors.danger)
        .padding(24)
        .background(AmbientBackground(mood: .down))
}
