import SwiftUI
import OjitoCore

enum AmbientMood: Hashable {
    case calm, attention, down, neutral

    init(_ status: ServerStatus) {
        switch status {
        case .online: self = .calm
        case .attention: self = .attention
        case .down: self = .down
        case .unknown: self = .neutral
        }
    }

    var base: Color {
        switch self {
        case .calm: Theme.Ambient.calm
        case .attention: Theme.Ambient.attention
        case .down: Theme.Ambient.down
        case .neutral: Theme.Ambient.neutral
        }
    }

    var glow: Color {
        switch self {
        case .calm: Theme.Ambient.calmGlow
        case .attention: Theme.Ambient.attentionGlow
        case .down: Theme.Ambient.downGlow
        case .neutral: Theme.Ambient.neutralGlow
        }
    }
}

struct AmbientBackground: View {
    let mood: AmbientMood

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive
    @State private var isVisible = false

    var body: some View {
        TimelineView(.animation(minimumInterval: Theme.Ambient.frameInterval, paused: !isAnimating)) { context in
            MeshGradient(width: 3, height: 3, points: Self.points(at: context.date), colors: colors, background: Theme.Colors.canvas)
        }
        .overlay {
            LinearGradient(colors: [.clear, Theme.Colors.canvas.opacity(0.55)], startPoint: .top, endPoint: .bottom)
        }
        .animation(Theme.Motion.mood, value: mood)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }

    private var isAnimating: Bool {
        isVisible && appearsActive && !reduceMotion
    }

    private var colors: [Color] {
        let canvas = Theme.Colors.canvas
        let base = mood.base
        let glow = mood.glow
        return [
            base, canvas, glow,
            base.mix(with: canvas, by: 0.55), canvas, canvas,
            canvas, glow.mix(with: canvas, by: 0.4), canvas,
        ]
    }

    private static func points(at date: Date) -> [SIMD2<Float>] {
        let period = Theme.Ambient.period
        let phase = Float(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period) * 2 * .pi
        let drift = Theme.Ambient.drift
        let sine = drift * sin(phase)
        let cosine = drift * cos(phase)
        return [
            [0, 0], [0.5 + sine, 0], [1, 0],
            [0, 0.5 + cosine], [0.5 + cosine * 1.5, 0.5 + sine * 1.5], [1, 0.5 - sine],
            [0, 1], [0.5 - cosine, 1], [1, 1],
        ]
    }
}

struct StoreAmbientBackground: View {
    @Environment(MonitorStore.self) private var store

    var body: some View {
        AmbientBackground(mood: AmbientMood(store.worstStatus))
    }
}

#Preview {
    HStack(spacing: 0) {
        AmbientBackground(mood: .calm)
        AmbientBackground(mood: .attention)
        AmbientBackground(mood: .down)
        AmbientBackground(mood: .neutral)
    }
    .frame(width: 1200, height: 400)
}
