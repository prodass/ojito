import SwiftUI

struct OjitoMascot: View {
    let expression: MascotExpression
    var size: CGFloat = 96

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive
    @State private var isVisible = false
    @State private var isBlinking = false
    @State private var gaze = CGSize.zero

    private static let gazeReach = CGSize(width: 9, height: 5)
    private static let blinkSquash: CGFloat = 0.1

    var body: some View {
        ZStack {
            MascotPart(.body)
                .fill(LinearGradient(colors: [Brand.Colors.glassTop, Brand.Colors.glassBottom], startPoint: .top, endPoint: .bottom))
            MascotPart(.body)
                .stroke(Brand.Colors.glassEdge, lineWidth: units(1.4))
            MascotPart(.rackSlots)
                .stroke(Brand.Colors.rackSlot, style: roundStroke(2.6))
            face
            led
        }
        .frame(width: size, height: size)
        .animation(Theme.Motion.state, value: expression)
        .onContinuousHover(perform: followPointer)
        .task(id: blinks) {
            guard blinks else { return }
            await blinkUntilCancelled()
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var face: some View {
        switch expression {
        case .calma:
            ZStack {
                MascotPart(.calmaSclera).fill(Brand.Colors.sclera)
                ZStack {
                    MascotPart(.calmaPupil).fill(Brand.Colors.pupil)
                    MascotPart(.calmaGlint).fill(.white)
                }
                .offset(x: units(gaze.width), y: units(gaze.height))
                .animation(Theme.Motion.tap, value: gaze)
            }
            .eyelid(closed: isBlinking, centerY: 53, squash: Self.blinkSquash)
            .transition(faceTransition)
        case .atencion:
            ZStack {
                ZStack {
                    MascotPart(.atencionSclera).fill(Brand.Colors.sclera)
                    MascotPart(.atencionPupil).fill(Brand.Colors.pupil)
                    MascotPart(.atencionLid).stroke(Brand.Colors.sclera, style: roundStroke(3))
                }
                .eyelid(closed: isBlinking, centerY: 58, squash: Self.blinkSquash)
                MascotPart(.atencionBrow).stroke(Brand.Colors.brow, style: roundStroke(2.6))
            }
            .transition(faceTransition)
        case .caido:
            ZStack {
                MascotPart(.caidoEye).stroke(Brand.Colors.sclera, style: roundStroke(3.4))
                MascotPart(.caidoSnore).stroke(Brand.Colors.snore, style: roundStroke(2))
            }
            .transition(faceTransition)
        case .conectando:
            ZStack {
                MascotPart(.conectandoSclera).fill(Brand.Colors.sclera)
                MascotPart(.conectandoPupil).fill(Brand.Colors.pupil)
            }
            .eyelid(closed: isBlinking, centerY: 53, squash: Self.blinkSquash)
            .transition(faceTransition)
        }
    }

    private var led: some View {
        ZStack {
            MascotPart(.ledHalo).fill(ledColor.opacity(Brand.Colors.ledHaloOpacity))
            MascotPart(.ledCore).fill(ledColor)
        }
    }

    private var ledColor: Color {
        switch expression {
        case .calma: Theme.Colors.ok
        case .atencion: Theme.Colors.warn
        case .caido: Theme.Colors.danger
        case .conectando: Theme.Colors.textTertiary
        }
    }

    private var faceTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85, anchor: UnitPoint(x: 0.5, y: 0.55)))
    }

    private var blinks: Bool {
        isVisible && appearsActive && !reduceMotion && expression != .caido
    }

    private func units(_ value: CGFloat) -> CGFloat {
        value * size / MascotPart.viewBox
    }

    private func roundStroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: units(width), lineCap: .round, lineJoin: .round)
    }

    private func followPointer(_ phase: HoverPhase) {
        guard expression == .calma, !reduceMotion else { return }
        switch phase {
        case .active(let point):
            let x = min(max(point.x / size * 2 - 1, -1), 1)
            let y = min(max(point.y / size * 2 - 1, -1), 1)
            gaze = CGSize(width: (x - 1) / 2 * Self.gazeReach.width, height: y * Self.gazeReach.height)
        case .ended:
            gaze = .zero
        }
    }

    private func blinkUntilCancelled() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(Double.random(in: Brand.Motion.blinkInterval)))
                withAnimation(Theme.Motion.tap) { isBlinking = true }
                try await Task.sleep(for: Brand.Motion.blinkHold)
            } catch {}
            if isBlinking {
                withAnimation(Theme.Motion.tap) { isBlinking = false }
            }
        }
    }
}

private extension View {
    func eyelid(closed: Bool, centerY: CGFloat, squash: CGFloat) -> some View {
        scaleEffect(x: 1, y: closed ? squash : 1, anchor: UnitPoint(x: 0.5, y: centerY / MascotPart.viewBox))
    }
}

#Preview("Expresiones") {
    HStack(spacing: 24) {
        ForEach(MascotExpression.allCases, id: \.self) { expression in
            OjitoMascot(expression: expression, size: 120)
        }
    }
    .padding(32)
    .background(Theme.Colors.canvas)
}

#Preview("Transición") {
    @Previewable @State var expression = MascotExpression.calma
    VStack(spacing: 20) {
        OjitoMascot(expression: expression, size: 160)
        Picker("Expresión", selection: $expression) {
            ForEach(MascotExpression.allCases, id: \.self) { Text(String(describing: $0)).tag($0) }
        }
        .pickerStyle(.segmented)
    }
    .padding(32)
    .background(Theme.Colors.canvas)
}
