import SwiftUI
import OjitoCore

struct AlertsSettings: View {
    @Environment(MonitorStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let notifications = NotificationService.shared

    private static let sustainedOptions = [30, 60, 120, 300, 600]

    var body: some View {
        Form {
            if notifications.isBlocked {
                Section {
                    NotificationsBlockedNotice(notifications: notifications)
                }
                .transition(.opacity)
            }

            Section {
                PercentSlider(title: "CPU", color: Theme.Colors.accent, value: threshold(\.cpuPercent))
                Picker("Durante al menos", selection: sustained) {
                    ForEach(Self.sustainedOptions, id: \.self) { Text(Format.interval(seconds: $0)).tag($0) }
                }
                PercentSlider(title: "Memoria", color: Theme.Colors.memory, value: threshold(\.memoryPercent))
                PercentSlider(title: "Disco", color: Theme.Colors.disk, value: threshold(\.diskPercent))
            } header: {
                Text("Avisar cuando el uso supere")
            }

            Section {
                Stepper(value: failures, in: 1...10) {
                    LabeledContent("Consultas fallidas seguidas") {
                        Text("\(store.thresholds.failuresUntilDown)")
                            .font(Theme.Fonts.metricSmall)
                            .contentTransition(.numericText(value: Double(store.thresholds.failuresUntilDown)))
                            .animation(Theme.Motion.state, value: store.thresholds.failuresUntilDown)
                    }
                }
            } header: {
                Text("Considerar caído un servidor")
            } footer: {
                Text("Mientras falla, Ojito reintenta rápido. Menos fallas avisa antes y puede dar falsas alarmas con redes inestables.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            Section {
                NotificationTestRow(notifications: notifications)
            }

            Section {
                Button("Restablecer valores") {
                    store.thresholds = .default
                }
                .disabled(store.thresholds == .default)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .animation(reduceMotion ? nil : Theme.Motion.state, value: notifications.authorization)
        .animation(reduceMotion ? nil : Theme.Motion.state, value: notifications.requestFailure)
        .task { await notifications.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await notifications.refresh() }
        }
    }

    private func threshold(_ keyPath: WritableKeyPath<Thresholds, Double>) -> Binding<Double> {
        Binding(get: { store.thresholds[keyPath: keyPath] }, set: { store.thresholds[keyPath: keyPath] = $0 })
    }

    private var sustained: Binding<Int> {
        Binding(get: { Int(store.thresholds.cpuSustainedSeconds) }, set: { store.thresholds.cpuSustainedSeconds = TimeInterval($0) })
    }

    private var failures: Binding<Int> {
        Binding(get: { store.thresholds.failuresUntilDown }, set: { store.thresholds.failuresUntilDown = $0 })
    }
}

private struct NotificationsBlockedNotice: View {
    let notifications: NotificationService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Las notificaciones de \(AppIdentity.name) están desactivadas en macOS")
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
            } icon: {
                Image(systemName: "bell.slash.fill")
                    .foregroundStyle(Theme.Colors.warnText)
            }
            Text("Sin permiso, las alertas no te van a llegar aunque la app las detecte.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            if let failure = notifications.requestFailure {
                Text(failure)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.dangerText)
            }
            HStack {
                Spacer()
                action
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var action: some View {
        if notifications.authorization == .notDetermined {
            Button("Activar notificaciones") {
                Task { await notifications.requestAuthorization() }
            }
            .buttonStyle(.borderedProminent)
        } else {
            Button("Abrir Ajustes del Sistema") {
                notifications.openSystemSettings()
            }
        }
    }
}

private struct NotificationTestRow: View {
    let notifications: NotificationService
    @State private var outcome: NotificationService.TestOutcome?
    @State private var isSending = false

    var body: some View {
        LabeledContent {
            Button("Enviar prueba") {
                Task {
                    isSending = true
                    outcome = await notifications.postTest()
                    isSending = false
                }
            }
            .disabled(isSending)
        } label: {
            Text("Notificación de prueba")
            if let outcome {
                Text(message(for: outcome))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(color(for: outcome))
                    .contentTransition(.opacity)
            }
        }
        .animation(Theme.Motion.state, value: outcome)
    }

    private func message(for outcome: NotificationService.TestOutcome) -> String {
        switch outcome {
        case .sent: "Enviada. Si no la ves, revisá el modo Concentración."
        case .blocked: "macOS bloquea las notificaciones de \(AppIdentity.name)."
        case let .failed(reason): reason
        }
    }

    private func color(for outcome: NotificationService.TestOutcome) -> Color {
        switch outcome {
        case .sent: Theme.Colors.textSecondary
        case .blocked: Theme.Colors.warnText
        case .failed: Theme.Colors.dangerText
        }
    }
}

private struct PercentSlider: View {
    let title: String
    let color: Color
    @Binding var value: Double

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 12) {
                Slider(value: $value, in: 50...100, step: 5)
                    .tint(color)
                    .frame(minWidth: 180)
                Text(Format.percent(value))
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.usageTextColor(value))
                    .frame(width: 40, alignment: .trailing)
                    .contentTransition(.numericText(value: value))
                    .animation(Theme.Motion.state, value: value)
            }
        }
    }
}

#Preview {
    AlertsSettings()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
        .frame(width: 600, height: 480)
}
