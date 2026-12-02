import SwiftUI

/// Draws a small SVG path ("M14 10h32c0 20-6 30-16 30S14 30 14 10z"), for the line drawings of glasses.
/// Handles M L H V C S Z, absolute and relative, with repeated arguments.
struct SVGShape: Shape {
    let d: String
    /// The drawing's own coordinate box; the path is scaled to fit the frame.
    let box: CGSize

    func path(in rect: CGRect) -> Path {
        let raw = SVGShape.parse(d)
        let sx = rect.width / box.width, sy = rect.height / box.height
        let s = min(sx, sy)
        let dx = rect.minX + (rect.width - box.width * s) / 2, dy = rect.minY + (rect.height - box.height * s) / 2
        return raw.applying(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: dx, ty: dy))
    }

    static func parse(_ d: String) -> Path {
        var tokens: [String] = []
        var number = ""
        func flush() { if !number.isEmpty { tokens.append(number); number = "" } }
        for ch in d {
            if ch.isLetter && ch != "e" {
                flush(); tokens.append(String(ch))
            } else if ch == "-" && !number.isEmpty && !number.hasSuffix("e") {
                flush(); number = "-"
            } else if ch == "." && number.contains(".") {
                flush(); number = "."
            } else if ch == " " || ch == "," || ch == "\n" {
                flush()
            } else {
                number.append(ch)
            }
        }
        flush()

        var path = Path()
        var i = 0
        var cmd: Character = "M"
        var cur = CGPoint.zero, start = CGPoint.zero, lastControl: CGPoint?
        func num() -> CGFloat? {
            guard i < tokens.count, let v = Double(tokens[i]) else { return nil }
            i += 1
            return CGFloat(v)
        }
        while i < tokens.count {
            if let c = tokens[i].first, c.isLetter {
                cmd = c
                i += 1
                if c == "z" || c == "Z" {
                    path.closeSubpath()
                    cur = start
                    lastControl = nil
                    continue
                }
            }
            let rel = cmd.isLowercase
            let base = rel ? cur : .zero
            switch cmd.uppercased() {
            case "M":
                guard let x = num(), let y = num() else { return path }
                cur = CGPoint(x: base.x + x, y: base.y + y)
                path.move(to: cur)
                start = cur
                lastControl = nil
                cmd = rel ? "l" : "L"  // further pairs are lines
            case "L":
                guard let x = num(), let y = num() else { return path }
                cur = CGPoint(x: base.x + x, y: base.y + y)
                path.addLine(to: cur)
                lastControl = nil
            case "H":
                guard let x = num() else { return path }
                cur = CGPoint(x: (rel ? cur.x : 0) + x, y: cur.y)
                path.addLine(to: cur)
                lastControl = nil
            case "V":
                guard let y = num() else { return path }
                cur = CGPoint(x: cur.x, y: (rel ? cur.y : 0) + y)
                path.addLine(to: cur)
                lastControl = nil
            case "C":
                guard let x1 = num(), let y1 = num(), let x2 = num(), let y2 = num(), let x = num(), let y = num() else { return path }
                let c1 = CGPoint(x: base.x + x1, y: base.y + y1), c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                path.addCurve(to: cur, control1: c1, control2: c2)
                lastControl = c2
            case "S":
                guard let x2 = num(), let y2 = num(), let x = num(), let y = num() else { return path }
                let c1 = lastControl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                path.addCurve(to: cur, control1: c1, control2: c2)
                lastControl = c2
            default:
                return path
            }
        }
        return path
    }
}

/// A line drawing of a glass: a grey fill for the drink, and the glass in ink.
struct GlassDrawing: View {
    let fill: String
    let stroke: String

    var body: some View {
        ZStack {
            SVGShape(d: fill, box: CGSize(width: 60, height: 76)).fill(Theme.line)
            SVGShape(d: stroke, box: CGSize(width: 60, height: 76))
                .stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 60, height: 76)
        .accessibilityHidden(true)
    }
}
