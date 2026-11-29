import SwiftUI

private struct NumericTransition: ViewModifier {
    let value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .numericText(value: value))
            .animation(Theme.Motion.state, value: value)
    }
}

private struct StateTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
    }
}

private struct StaggeredAppearance: ViewModifier {
    let delay: Double
    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(hasAppeared ? 1 : 0)
            .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.97)
            .offset(y: hasAppeared || reduceMotion ? 0 : 8)
            .onAppear {
                guard !hasAppeared else { return }
                withAnimation(Theme.Motion.layout.delay(delay)) { hasAppeared = true }
            }
    }
}

private struct Shimmer: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive && !reduceMotion {
            content.phaseAnimator([-1.0, 2.0]) { view, phase in
                view.overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: phase - 0.3),
                            .init(color: .white.opacity(0.08), location: phase),
                            .init(color: .clear, location: phase + 0.3),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing)
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
                }
            } animation: { phase in
                phase > 0 ? Theme.Motion.shimmer : nil
            }
        } else {
            content
        }
    }
}

private struct HoverLift: ViewModifier {
    let isHovered: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isHovered && !reduceMotion ? 1.012 : 1)
            .shadow(color: .black.opacity(isHovered ? 0.4 : 0), radius: isHovered ? 18 : 0, y: isHovered ? 8 : 0)
            .animation(Theme.Motion.tap, value: isHovered)
    }
}

extension View {
    func numericTransition(_ value: Double) -> some View {
        modifier(NumericTransition(value: value))
    }

    func stateTransition() -> some View {
        modifier(StateTransition())
    }

    func staggeredAppearance(index: Int) -> some View {
        modifier(StaggeredAppearance(delay: Double(min(index, 12)) * Theme.Motion.stagger))
    }

    func shimmer(isActive: Bool) -> some View {
        modifier(Shimmer(isActive: isActive))
    }

    func hoverLift(_ isHovered: Bool) -> some View {
        modifier(HoverLift(isHovered: isHovered))
    }
}

extension EnvironmentValues {
    @Entry var heroNamespace: Namespace.ID?
}

extension View {
    func heroSource(_ id: UUID, isSource: Bool = true) -> some View {
        modifier(HeroGeometry(id: id, isSource: isSource))
    }
}

private struct HeroGeometry: ViewModifier {
    let id: UUID
    let isSource: Bool
    @Environment(\.heroNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: id, in: namespace, isSource: isSource)
        } else {
            content
        }
    }
}
