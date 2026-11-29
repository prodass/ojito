import SwiftUI
import OjitoCore

struct DashboardSidebar: View {
    @Binding var selection: ServerFilter?
    @Environment(MonitorStore.self) private var store

    var body: some View {
        List(selection: $selection) {
            Section("Proveedores") {
                Text("Todos")
                    .badge(store.servers.count)
                    .tag(ServerFilter.all)
                ForEach(ProviderKind.allCases, id: \.self) { kind in
                    Text(kind.displayName)
                        .badge(store.servers.count { $0.provider?.kind == kind })
                        .tag(ServerFilter.provider(kind))
                }
            }
            Section("Monitoreo") {
                HStack {
                    Text("Alertas")
                    Spacer(minLength: 8)
                    AlertCountBadge()
                }
                .tag(ServerFilter.alerts)
                Text("Contenedores")
                    .tag(ServerFilter.containers)
                Text("Llaves SSH")
                    .tag(ServerFilter.sshKeys)
            }
        }
        .listStyle(.sidebar)
    }
}

private struct AlertCountBadge: View {
    @Environment(MonitorStore.self) private var store

    var body: some View {
        let count = store.servers.count { store.status(of: $0.id).isAlert }
        if count > 0 {
            Text("\(count)")
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.bgWindow)
                .numericTransition(Double(count))
                .frame(minWidth: 20, minHeight: 20)
                .background(Theme.Colors.warn, in: Capsule())
                .accessibilityLabel("\(count) alertas")
        }
    }
}

#Preview {
    @Previewable @State var selection: ServerFilter? = .all
    DashboardSidebar(selection: $selection)
        .environment(MonitorStore.bootstrap())
        .frame(width: 220, height: 420)
}
