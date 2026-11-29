import SwiftUI
import OjitoCore

struct ServersSettings: View {
    @Environment(MonitorStore.self) private var store
    @State private var editing: ServerFormTarget?
    @State private var pendingRemoval: ServerConfig?
    @State private var failure: String?
    @State private var recorderRequest: RecorderRequest?
    @State private var recorderFailure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let error = store.persistenceError {
                PersistenceWarning(message: error)
                    .stateTransition()
            }
            if store.isDemoForced {
                PersistenceWarning(message: "Ojito se abrió con --mock: se ven los datos de demo y tus servidores no se conectan. Abrilo sin --mock para monitorearlos.")
            }
            if store.configured.isEmpty {
                EmptyState(
                    title: "Todavía no hay servidores",
                    systemImage: "server.rack",
                    message: "Agregá uno con su host y su llave SSH. Mientras tanto, Ojito muestra datos de ejemplo.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(store.configured) { server in
                            ServerSettingsRow(
                                server: server,
                                status: store.status(of: server.id),
                                recorderStatus: store.recorderStatus(of: server.id),
                                canManageRecorder: store.canManageRecorder,
                                isRecorderRunning: store.recorderRuns.contains(server.id),
                                onEdit: { editing = .edit(server) },
                                onRemove: { pendingRemoval = server },
                                onRecorder: { request($0, on: server) })
                        }
                    }
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
            }
            HStack {
                Spacer()
                Button {
                    editing = .new
                } label: {
                    Label("Agregar servidor", systemImage: "plus")
                }
                .buttonStyle(.glassProminent)
                .disabled(!store.canSave)
            }
        }
        .padding(24)
        .animation(Theme.Motion.layout, value: store.configured)
        .sheet(item: $editing) { target in
            ServerFormSheet(target: target)
        }
        .confirmationDialog(
            pendingRemoval.map { "¿Quitar \($0.name)?" } ?? "",
            isPresented: isConfirmingRemoval,
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { server in
            Button("Quitar", role: .destructive) { remove(server) }
            if offersRecorderUninstall(server) {
                Button("Desinstalar el grabador y quitar", role: .destructive) {
                    request(.uninstall, on: server, removingServer: true)
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { server in
            Text(offersRecorderUninstall(server)
                ? "Se borran su configuración y sus credenciales del Llavero. El grabador sigue en el servidor salvo que lo desinstales."
                : "Se borran su configuración y sus credenciales del Llavero.")
        }
        .sheet(item: $recorderRequest) { request in
            RecorderConfirmationSheet(request: request) { run(request) }
        }
        .alert("No se pudo completar la acción del grabador", isPresented: isShowingRecorderFailure, presenting: recorderFailure) { _ in
            Button("Aceptar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .alert("No se pudo quitar el servidor", isPresented: isShowingFailure, presenting: failure) { _ in
            Button("Aceptar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private var isConfirmingRemoval: Binding<Bool> {
        Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })
    }

    private var isShowingFailure: Binding<Bool> {
        Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    }

    private var isShowingRecorderFailure: Binding<Bool> {
        Binding(get: { recorderFailure != nil }, set: { if !$0 { recorderFailure = nil } })
    }

    private func offersRecorderUninstall(_ server: ServerConfig) -> Bool {
        store.canManageRecorder && ServerSettingsRow.isConnected(store.status(of: server.id))
            && store.recorderStatus(of: server.id)?.isInstalled == true && !store.recorderRuns.contains(server.id)
    }

    private func request(_ command: RecorderCommand, on server: ServerConfig, removingServer: Bool = false) {
        do {
            let plan = try store.recorderPlan(command.action)
            recorderRequest = RecorderRequest(server: server, command: command, plan: plan, removesServer: removingServer)
        } catch {
            recorderFailure = RecorderFailure.message(for: error)
        }
    }

    private func run(_ request: RecorderRequest) {
        Task {
            do {
                try await store.runRecorder(request.plan, on: request.server)
                if request.removesServer { remove(request.server) }
            } catch {
                recorderFailure = RecorderFailure.message(for: error)
            }
        }
    }

    private func remove(_ server: ServerConfig) {
        do {
            try store.remove(server.id)
        } catch {
            failure = ActionFailure.message(for: error)
        }
    }
}

enum ServerFormTarget: Identifiable {
    case new
    case edit(ServerConfig)

    var id: String {
        switch self {
        case .new: "new"
        case let .edit(server): server.id.uuidString
        }
    }
}

private struct ServerSettingsRow: View {
    let server: ServerConfig
    let status: ServerStatus
    let recorderStatus: RecorderStatus?
    let canManageRecorder: Bool
    let isRecorderRunning: Bool
    let onEdit: () -> Void
    let onRemove: () -> Void
    let onRecorder: (RecorderCommand) -> Void

    @State private var isHovered = false

    static func isConnected(_ status: ServerStatus) -> Bool {
        switch status {
        case .online: true
        case .attention: status.connectionRejection == nil
        case .unknown, .down: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            serverLine
            RecorderSettingsRow(
                status: recorderStatus,
                isConnected: canManageRecorder && Self.isConnected(status),
                isRunning: isRecorderRunning,
                onCommand: onRecorder)
                .padding(.leading, 22)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .surface(radius: Theme.Metrics.buttonRadius + 4, isHighlighted: isHovered)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(Theme.Motion.tap, value: isHovered)
        .onTapGesture(count: 2, perform: onEdit)
    }

    private var serverLine: some View {
        HStack(spacing: 12) {
            StatusDot(status: status)
            VStack(alignment: .leading, spacing: 2) {
                Text(server.name)
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("\(server.username)@\(server.host):\(String(server.port))")
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if let provider = server.provider {
                Text(provider.kind.displayName)
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Button("Editar", systemImage: "pencil", action: onEdit)
                .buttonStyle(RowActionButtonStyle())
            Button("Quitar", systemImage: "trash", action: onRemove)
                .buttonStyle(RowActionButtonStyle())
                .disabled(isRecorderRunning)
        }
    }
}

private struct PersistenceWarning: View {
    let message: String

    var body: some View {
        Label {
            Text(message)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.warnText)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.Colors.warn)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(radius: Theme.Metrics.buttonRadius + 4, tint: Theme.Colors.warn)
    }
}

#Preview {
    ServersSettings()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
        .frame(width: 600, height: 480)
}
