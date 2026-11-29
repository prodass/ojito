import SwiftUI

struct MascotPart: Shape {
    enum Kind {
        case body, rackSlots
        case calmaSclera, calmaPupil, calmaGlint
        case atencionSclera, atencionPupil, atencionLid, atencionBrow
        case caidoEye, caidoSnore
        case conectandoSclera, conectandoPupil
        case ledHalo, ledCore
    }

    static let viewBox: CGFloat = 100

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    func path(in rect: CGRect) -> Path {
        let scale = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / Self.viewBox, y: rect.height / Self.viewBox)
        return unitPath.applying(scale)
    }

    private var unitPath: Path {
        Path { path in
            switch kind {
            case .body:
                path.addRoundedRect(in: CGRect(x: 20, y: 14, width: 60, height: 72), cornerSize: CGSize(width: 18, height: 18))
            case .rackSlots:
                path.move(to: CGPoint(x: 30, y: 25))
                path.addLine(to: CGPoint(x: 46, y: 25))
                path.move(to: CGPoint(x: 30, y: 31))
                path.addLine(to: CGPoint(x: 40, y: 31))
            case .calmaSclera:
                path.addRoundedRect(in: CGRect(x: 39, y: 38, width: 22, height: 30), cornerSize: CGSize(width: 11, height: 11))
            case .calmaPupil:
                path.addRoundedRect(in: CGRect(x: 48, y: 44, width: 11, height: 17), cornerSize: CGSize(width: 5.5, height: 5.5))
            case .calmaGlint:
                path.addEllipse(in: CGRect(x: 53, y: 46.5, width: 4, height: 4))
            case .atencionSclera:
                path.move(to: CGPoint(x: 39, y: 49))
                path.addLine(to: CGPoint(x: 61, y: 49))
                path.addLine(to: CGPoint(x: 61, y: 57))
                path.addRelativeArc(center: CGPoint(x: 50, y: 57), radius: 11, startAngle: .zero, delta: .degrees(180))
                path.closeSubpath()
            case .atencionPupil:
                path.addRoundedRect(in: CGRect(x: 40.5, y: 50, width: 11, height: 14), cornerSize: CGSize(width: 5.5, height: 5.5))
            case .atencionLid:
                path.move(to: CGPoint(x: 36.5, y: 49))
                path.addLine(to: CGPoint(x: 63.5, y: 49))
            case .atencionBrow:
                path.move(to: CGPoint(x: 40, y: 42))
                path.addLine(to: CGPoint(x: 60, y: 38.5))
            case .caidoEye:
                path.move(to: CGPoint(x: 39, y: 54))
                path.addQuadCurve(to: CGPoint(x: 61, y: 54), control: CGPoint(x: 50, y: 63))
            case .caidoSnore:
                path.move(to: CGPoint(x: 63, y: 37))
                path.addLine(to: CGPoint(x: 69, y: 37))
                path.addLine(to: CGPoint(x: 63, y: 44))
                path.addLine(to: CGPoint(x: 69, y: 44))
            case .conectandoSclera:
                path.addRoundedRect(in: CGRect(x: 39, y: 48, width: 22, height: 10), cornerSize: CGSize(width: 5, height: 5))
            case .conectandoPupil:
                path.addRoundedRect(in: CGRect(x: 44.5, y: 50.5, width: 11, height: 5), cornerSize: CGSize(width: 2.5, height: 2.5))
            case .ledHalo:
                path.addEllipse(in: CGRect(x: 62, y: 70, width: 12, height: 12))
            case .ledCore:
                path.addEllipse(in: CGRect(x: 65, y: 73, width: 6, height: 6))
            }
        }
    }
}
