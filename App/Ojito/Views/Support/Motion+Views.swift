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
            .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.98)
            .onAppear {
                guard !hasAppeared else { return }
                withAnimation(Theme.Motion.layout.delay(delay)) { hasAppeared = true }
            }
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
}
