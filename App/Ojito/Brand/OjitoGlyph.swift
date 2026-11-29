import AppKit

enum OjitoGlyph {
    private static let viewBox: CGFloat = 24

    static func draw(_ expression: MascotExpression, in rect: NSRect, ink: NSColor, led: NSColor) {
        let canvas = GlyphCanvas(origin: rect.origin, scale: rect.width / viewBox)
        ink.set()
        canvas.stroke(NSBezierPath(roundedRect: canvas.rect(5.25, 2.75, 13.5, 18.5), xRadius: canvas.length(4.75), yRadius: canvas.length(4.75)), width: 1.75)
        canvas.stroke(canvas.line(from: (8.5, 6.5), to: (11.5, 6.5)), width: 1.75)
        drawEye(expression, on: canvas)
        led.setFill()
        NSBezierPath(ovalIn: canvas.rect(15 - 1.1, 17.5 - 1.1, 2.2, 2.2)).fill()
    }

    private static func drawEye(_ expression: MascotExpression, on canvas: GlyphCanvas) {
        switch expression {
        case .calma:
            NSBezierPath(roundedRect: canvas.rect(9.5, 8.75, 5, 7.5), xRadius: canvas.length(2.5), yRadius: canvas.length(2.5)).fill()
        case .conectando:
            NSBezierPath(roundedRect: canvas.rect(9.5, 11, 5, 2.5), xRadius: canvas.length(1.25), yRadius: canvas.length(1.25)).fill()
        case .atencion:
            let lid = NSBezierPath()
            lid.move(to: canvas.point(9.5, 12))
            lid.line(to: canvas.point(14.5, 12))
            lid.line(to: canvas.point(14.5, 13.75))
            lid.appendArc(withCenter: canvas.point(12, 13.75), radius: canvas.length(2.5), startAngle: 0, endAngle: 180, clockwise: false)
            lid.close()
            lid.fill()
            canvas.stroke(canvas.line(from: (9.25, 10.25), to: (14.75, 9.25)), width: 1.5)
        case .caido:
            let closed = NSBezierPath()
            closed.move(to: canvas.point(9.25, 12.5))
            closed.curve(to: canvas.point(14.75, 12.5), controlPoint: canvas.point(12, 15))
            canvas.stroke(closed, width: 1.75)
        }
    }
}

private struct GlyphCanvas {
    let origin: NSPoint
    let scale: CGFloat

    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }

    func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
        NSRect(origin: point(x, y), size: NSSize(width: width * scale, height: height * scale))
    }

    func length(_ value: CGFloat) -> CGFloat {
        value * scale
    }

    func line(from start: (CGFloat, CGFloat), to end: (CGFloat, CGFloat)) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: point(start.0, start.1))
        path.line(to: point(end.0, end.1))
        return path
    }

    func stroke(_ path: NSBezierPath, width: CGFloat) {
        path.lineWidth = length(width)
        path.lineCapStyle = .round
        path.stroke()
    }
}
