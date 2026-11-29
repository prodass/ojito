import SwiftUI
import OjitoCore

struct LiveLogsView: View {
    let source: LogSource
    let server: ServerConfig
    let logs: any LogStreaming

    @State private var buffer = LogBuffer()
    @State private var filter = LevelFilter.all
    @State private var query = ""
    @State private var phase = LogFollowPhase.connecting
    @State private var attempt = 0

    private static let settleDelay: Duration = .seconds(12)
    private static let maxRetryDelay = 30

    enum LevelFilter: String, CaseIterable, Identifiable {
        case all = "Todo", info = "INFO", warn = "WARN", error = "ERROR"

        var id: Self { self }

        var minimumLevel: LogLevel? {
            switch self {
            case .all: nil
            case .info: .info
            case .warn: .warn
            case .error: .error
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            toolbar
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.Colors.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.Colors.hairline, lineWidth: 1) }
        }
        .task(id: attempt) { await follow() }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Nivel", selection: $filter) {
                ForEach(LevelFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            TextField("Buscar", text: $query, prompt: Text("Buscar en los logs"))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
            Spacer(minLength: 8)
            if case .failed = phase, !buffer.entries.isEmpty {
                Button("Reintentar", systemImage: "arrow.clockwise") { attempt += 1 }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Reconectar ahora")
            }
            LiveBadge(phase: phase)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .failed(let message) where buffer.entries.isEmpty:
            VStack(spacing: 12) {
                EmptyState(title: "No se pudieron leer los logs", systemImage: "exclamationmark.triangle", message: message, tint: Theme.Colors.warn)
                Button("Reintentar") { attempt += 1 }
                    .buttonStyle(.glass)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .connecting where buffer.entries.isEmpty:
            ProgressView("Conectando…")
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            LogLines(entries: buffer.filtered(minimumLevel: filter.minimumLevel, query: query), isFiltered: filter != .all || !query.isEmpty)
        }
    }

    private func follow() async {
        var failures = 0
        var replacesBuffer = true
        while !Task.isCancelled {
            phase = .connecting
            let settle = Task {
                try await Task.sleep(for: Self.settleDelay)
                if phase == .connecting { phase = .live }
            }
            do {
                for try await lines in logs.follow(source, on: server) {
                    if replacesBuffer {
                        buffer.removeAll()
                        replacesBuffer = false
                    }
                    buffer.append(lines)
                    failures = 0
                    if phase != .live { phase = .live }
                }
            } catch {
                if !Task.isCancelled { phase = .failed(ActionFailure.message(for: error)) }
            }
            settle.cancel()
            failures += 1
            replacesBuffer = true
            do {
                try await Task.sleep(for: .seconds(Self.retryDelay(after: failures)))
            } catch {
                return
            }
        }
    }

    static func retryDelay(after failures: Int) -> Int {
        min(1 << min(failures, 5), maxRetryDelay)
    }
}

private enum LogFollowPhase: Equatable {
    case connecting
    case live
    case failed(String)
}

private struct LiveBadge: View {
    let phase: LogFollowPhase

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: phase == .live && !reduceMotion)
            Text(label)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private extension LiveBadge {
    var symbol: String {
        switch phase {
        case .connecting: "circle.dotted"
        case .live: "dot.radiowaves.left.and.right"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch phase {
        case .connecting: Theme.Colors.textTertiary
        case .live: Theme.Colors.ok
        case .failed: Theme.Colors.warn
        }
    }

    var label: String {
        switch phase {
        case .connecting: "Conectando"
        case .live: "En vivo"
        case .failed: "Cortado · reintentando"
        }
    }
}

private struct LogLines: View {
    let entries: [LogEntry]
    let isFiltered: Bool

    var body: some View {
        if entries.isEmpty {
            Text(isFiltered ? "Ninguna línea coincide con el filtro." : "Sin salida todavía.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(entries) { LogRow(entry: $0) }
                }
                .padding(10)
            }
            .defaultScrollAnchor(.bottom)
        }
    }
}

private struct LogRow: View {
    let entry: LogEntry

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LevelBadge(level: entry.level)
                Text(entry.text)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(textColor)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !entry.details.isEmpty {
                Button {
                    isExpanded.toggle()
                } label: {
                    Label(isExpanded ? "Ocultar stack trace" : "Stack trace · \(entry.details.count) líneas",
                          systemImage: isExpanded ? "chevron.down" : "chevron.right")
                        .font(Theme.Fonts.small)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .buttonStyle(.plain)
                .padding(.leading, LevelBadge.width + 8)
                if isExpanded {
                    Text(entry.details.joined(separator: "\n"))
                        .font(Theme.Fonts.mono)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .textSelection(.enabled)
                        .padding(.leading, LevelBadge.width + 8)
                        .transition(.opacity)
                }
            }
        }
        .padding(.vertical, 2)
        .animation(reduceMotion ? nil : Theme.Motion.layout, value: isExpanded)
    }

    private var textColor: Color {
        switch entry.level {
        case .error: Theme.Colors.dangerText
        case .warn: Theme.Colors.warnText
        case .debug, .trace: Theme.Colors.textTertiary
        case .info, nil: Theme.Colors.textPrimary
        }
    }
}

private struct LevelBadge: View {
    static let width: CGFloat = 44

    let level: LogLevel?

    var body: some View {
        Text(title)
            .font(Theme.Fonts.badge)
            .foregroundStyle(color)
            .frame(width: Self.width)
            .padding(.vertical, 1)
            .background(color.opacity(level == nil ? 0 : Theme.badgeFillOpacity), in: RoundedRectangle(cornerRadius: Theme.Metrics.badgeRadius))
            .accessibilityLabel(level == nil ? "Sin nivel" : title)
    }

    private var title: String {
        switch level {
        case .error: "ERROR"
        case .warn: "WARN"
        case .info: "INFO"
        case .debug: "DEBUG"
        case .trace: "TRACE"
        case nil: "·"
        }
    }

    private var color: Color {
        switch level {
        case .error: Theme.Colors.danger
        case .warn: Theme.Colors.warn
        case .info: Theme.Colors.accent
        case .debug, .trace, nil: Theme.Colors.textTertiary
        }
    }
}

#Preview {
    LiveLogsView(source: .container("app"), server: PreviewData.server, logs: MockLogStream())
        .padding(20)
        .frame(width: 900, height: 520)
        .background(AmbientBackground(mood: .calm))
}
