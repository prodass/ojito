import SwiftUI
import OjitoCore

struct Wordmark: View {
    var size: CGFloat = 44
    var color: Color = Theme.Colors.textPrimary

    private static let tracking: CGFloat = -0.02
    private static let eyeGap: CGFloat = 0.03
    private static let ledDiameter: CGFloat = 0.17
    private static let ledCenterAboveBaseline: CGFloat = 0.67
    private static let ledGlowRadius: CGFloat = 0.06
    private static let ledGlowOpacity = 0.8

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            WordmarkEye(size: size, looksRight: true)
                .padding(.trailing, Self.eyeGap * size)
            letter("j")
            letter("ı")
                .overlay(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) { led }
            letter("t")
            WordmarkEye(size: size, looksRight: false)
                .padding(.leading, Self.eyeGap * size)
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppIdentity.name)
    }

    private func letter(_ character: String) -> some View {
        Text(character)
            .font(.system(size: size, weight: .black, design: .rounded))
            .kerning(Self.tracking * size)
    }

    private var led: some View {
        let bottomAboveBaseline = (Self.ledCenterAboveBaseline - Self.ledDiameter / 2) * size
        return Circle()
            .fill(Theme.Colors.ok)
            .frame(width: Self.ledDiameter * size, height: Self.ledDiameter * size)
            .shadow(color: Theme.Colors.ok.opacity(Self.ledGlowOpacity), radius: Self.ledGlowRadius * size)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + bottomAboveBaseline }
    }
}

private struct WordmarkEye: View {
    let size: CGFloat
    let looksRight: Bool

    private static let diameter: CGFloat = 0.54
    private static let ring: CGFloat = 0.105
    private static let pupil: CGFloat = 0.15
    private static let pupilInset: CGFloat = 0.03

    var body: some View {
        Circle()
            .strokeBorder(lineWidth: Self.ring * size)
            .overlay(alignment: looksRight ? .topTrailing : .topLeading) {
                Circle()
                    .frame(width: Self.pupil * size, height: Self.pupil * size)
                    .padding((Self.ring + Self.pupilInset) * size)
            }
            .frame(width: Self.diameter * size, height: Self.diameter * size)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 24) {
        Wordmark(size: 128)
        Wordmark(size: 60)
        Wordmark(size: 28, color: Theme.Colors.textSecondary)
    }
    .padding(40)
    .background(Theme.Colors.canvas)
}
