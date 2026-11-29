import AppKit
import SwiftUI
import OjitoCore

enum RecorderCommand: Hashable {
    case install, update, reinstall, uninstall

    var title: String {
        switch self {
        case .install: "Instalar"
        case .update: "Actualizar"
        case .reinstall: "Reinstalar"
        case .uninstall: "Desinstalar"
        }
    }

    var systemImage: String {
        switch self {
        case .install: "arrow.down.circle"
        case .update: "arrow.triangle.2.circlepath"
        case .reinstall: "arrow.clockwise"
        case .uninstall: "trash"
        }
    }

    var action: RecorderInstaller.Action {
        switch self {
        case .install, .reinstall: .install
        case .update: .update
        case .uninstall: .uninstall
        }
    }

    static func available(for status: RecorderStatus?) -> [Self] {
        switch status {
        case nil: []
        case .absent: [.install]
        case .outdated: [.update, .uninstall]
        case .modified, .cronMissing: [.reinstall, .uninstall]
        case .installed, .full, .stale: [.uninstall]
        }
    }
}

struct RecorderRequest: Identifiable {
    let id = UUID()
    let server: ServerConfig
    let command: RecorderCommand
    let plan: RecorderInstaller.Plan
    var removesServer = false
}

enum RecorderFailure {
    static func message(for error: Error) -> String {
        switch error {
        case ActionError.commandFailed(exitCode: 3, stderr: _):
            "No se tocó nada: la carpeta es un enlace simbólico."
        case ActionError.commandFailed(exitCode: 4, stderr: _):
            "No se pudo leer el crontab, no se tocó nada."
        case ActionError.commandFailed(exitCode: 5, stderr: _):
            "El script no corre en este servidor; se dejó el anterior y no se tocó el cron."
        case ActionError.commandFailed(exitCode: 6, stderr: _):
            "El script llegó incompleto o alterado; no se activó."
        case is RecorderInstaller.ValidationError:
            "El script no quedó bien instalado."
        default:
            ActionFailure.message(for: error)
        }
    }
}

extension RecorderStatus {
    var isInstalled: Bool { self != .absent }
}

struct RecorderSettingsRow: View {
    let status: RecorderStatus?
    let isConnected: Bool
    let isRunning: Bool
    let onCommand: (RecorderCommand) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Label("Grabador", systemImage: "record.circle")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            if isRunning {
                ProgressView()
                    .controlSize(.small)
                    .transition(.opacity)
            }
            RecorderStatusText(status: isConnected ? status : nil, isConnected: isConnected)
            Spacer(minLength: 8)
            ForEach(RecorderCommand.available(for: status), id: \.self) { command in
                Button(command.title, systemImage: command.systemImage) { onCommand(command) }
                    .buttonStyle(RowActionButtonStyle())
            }
            .disabled(!isConnected || status == nil || isRunning)
        }
        .animation(Theme.Motion.state, value: isRunning)
        .animation(Theme.Motion.state, value: status)
    }
}

private struct RecorderStatusText: View {
    let status: RecorderStatus?
    let isConnected: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            Label {
                Text(text(at: context.date))
                    .lineLimit(1)
                    .truncationMode(.tail)
            } icon: {
                if status == .modified {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(color)
            .contentTransition(.opacity)
        }
    }

    private func text(at date: Date) -> String {
        guard isConnected else { return "Sin conexión" }
        switch status {
        case nil: return "Consultando…"
        case .absent: return "No instalado"
        case let .installed(usedKiB, lastSample):
            let size = (Double(usedKiB) / 1024).formatted(.number.precision(.fractionLength(1)))
            guard let lastSample else { return "Instalado · sin datos todavía · \(size) MB" }
            let minutes = max(1, Int(date.timeIntervalSince(lastSample) / 60))
            return "Instalado · último dato hace \(minutes) min · \(size) MB"
        case .outdated: return "Hay una versión nueva"
        case .modified: return "Modificado por fuera de Ojito"
        case .cronMissing: return "Falta la línea de cron"
        case .full: return "Lleno"
        case .stale: return "Sin datos nuevos hace más de 10 min"
        }
    }

    private var color: Color {
        guard isConnected else { return Theme.Colors.textTertiary }
        return switch status {
        case nil, .absent: Theme.Colors.textSecondary
        case .installed: Theme.Colors.textPrimary
        case .outdated: Theme.Colors.accent
        case .modified: Theme.Colors.dangerText
        case .cronMissing, .full, .stale: Theme.Colors.warnText
        }
    }
}

struct RecorderConfirmationSheet: View {
    let request: RecorderRequest
    let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copies = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            HStack(alignment: .top, spacing: Theme.Spacing.inner) {
                Image(systemName: request.command.systemImage)
                    .font(.title2)
                    .foregroundStyle(request.command == .uninstall ? Theme.Colors.danger : Theme.Colors.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                    Text("¿\(request.command.title) el grabador?")
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text("En «\(request.server.name)». \(request.plan.summary)")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if request.command == .uninstall {
                Label("Borra los datos del grabador guardados en el servidor.", systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.dangerText)
            }
            Text("Ojito va a ejecutar exactamente este comando por SSH:")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            ScrollView([.vertical, .horizontal]) {
                Text(request.plan.command)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(Theme.Spacing.inner)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 200)
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.Colors.hairline, lineWidth: 1)
            }
            HStack(alignment: .firstTextBaseline) {
                if let stdin = request.plan.stdin {
                    Text("y el script del grabador, \(Self.kilobytes(stdin)) KB, por la entrada estándar")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(request.plan.command, forType: .string)
                    copies += 1
                } label: {
                    Label("Copiar", systemImage: "doc.on.doc")
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : copies)
                }
                .buttonStyle(RowActionButtonStyle())
            }
            Text("Para deshacerlo: \(request.plan.rollback)")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                Button(request.command.title, role: request.command == .uninstall ? .destructive : nil) {
                    dismiss()
                    onConfirm()
                }
            }
        }
        .padding(Theme.Spacing.column)
        .frame(width: 600)
        .interactiveDismissDisabled()
        .onExitCommand { dismiss() }
    }

    private static func kilobytes(_ text: String) -> Int {
        Int((Double(text.utf8.count) / 1024).rounded(.up))
    }
}
