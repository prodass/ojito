import SwiftUI
import OjitoCore

struct AlertsSettings: View {
    @Environment(MonitorStore.self) private var store

    private static let sustainedOptions = [30, 60, 120, 300, 600]

    var body: some View {
        Form {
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
                Button("Restablecer valores") {
                    store.thresholds = .default
                }
                .disabled(store.thresholds == .default)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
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
