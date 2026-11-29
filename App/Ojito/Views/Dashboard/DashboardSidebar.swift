import SwiftUI
import OjitoCore

struct DashboardSidebar: View {
    @Binding var selection: ServerFilter?
    @Environment(MonitorStore.self) private var store

    var body: some View {
        List(selection: $selection) {
            Section("Proveedores") {
                Label("Todos", systemImage: "square.grid.2x2")
                    .badge(store.servers.count)
                    .tag(ServerFilter.all)
                ForEach(ProviderKind.allCases, id: \.self) { kind in
                    Label(kind.displayName, systemImage: "cloud")
                        .badge(store.servers.count { $0.provider?.kind == kind })
                        .tag(ServerFilter.provider(kind))
                }
            }
            Section("Monitoreo") {
                AlertsRow()
                    .tag(ServerFilter.alerts)
                Label("Contenedores", systemImage: "shippingbox")
                    .tag(ServerFilter.containers)
                Label("Llaves SSH", systemImage: "key")
                    .tag(ServerFilter.sshKeys)
            }
        }
        .listStyle(.sidebar)
    }
}

private struct AlertsRow: View {
    @Environment(MonitorStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = store.servers.count { store.status(of: $0.id).isAlert }
        HStack {
            Label {
                Text("Alertas")
            } icon: {
                Image(systemName: count > 0 ? "bell.badge" : "bell")
                    .symbolRenderingMode(count > 0 ? .multicolor : .monochrome)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.wiggle, options: .nonRepeating, value: reduceMotion ? 0 : count)
            }
            Spacer(minLength: 8)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.canvas)
                    .numericTransition(Double(count))
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Theme.Colors.warn, in: Capsule())
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("\(count) alertas")
            }
        }
        .animation(Theme.Motion.emphasis, value: count > 0)
    }
}

#Preview {
    @Previewable @State var selection: ServerFilter? = .all
    DashboardSidebar(selection: $selection)
        .environment(MonitorStore.bootstrap())
        .frame(width: 220, height: 420)
}
