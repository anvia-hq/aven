import SwiftUI

struct MarkTileView: View {
    let projectId: String
    let isBox: Bool
    let working: Bool
    var size: CGFloat = 20

    var body: some View {
        if working {
            TimelineView(.animation) { timeline in
                let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6.0) / 6.0
                canvas(color: 1, turn: turn)
            }
        } else {
            canvas(color: 0, turn: 0)
        }
    }

    private func canvas(color: Double, turn: Double) -> some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height)
            let palette = Self.palette(for: projectId)
            let ink = RGB(161, 161, 170)
            if isBox {
                Self.paintBox(in: &context, size: s, ink: ink, palette: palette, color: color, turn: turn)
            } else {
                Self.paintOrb(in: &context, size: s, ink: ink, palette: palette, color: color, turn: turn)
            }
        }
        .frame(width: size, height: size)
    }

    private struct RGB {
        var r: Double
        var g: Double
        var b: Double

        init(_ r: Double, _ g: Double, _ b: Double) {
            self.r = r
            self.g = g
            self.b = b
        }

        func color(alpha: Double) -> Color {
            Color(red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: alpha)
        }

        func blended(to other: RGB, amount: Double) -> RGB {
            RGB(
                r + (other.r - r) * amount,
                g + (other.g - g) * amount,
                b + (other.b - b) * amount
            )
        }
    }

    private struct Vec3 {
        var x: Double
        var y: Double
        var z: Double
    }

    private struct Mat3 {
        var m00, m01, m02: Double
        var m10, m11, m12: Double
        var m20, m21, m22: Double

        func multiply(_ other: Mat3) -> Mat3 {
            Mat3(
                m00: m00 * other.m00 + m01 * other.m10 + m02 * other.m20,
                m01: m00 * other.m01 + m01 * other.m11 + m02 * other.m21,
                m02: m00 * other.m02 + m01 * other.m12 + m02 * other.m22,
                m10: m10 * other.m00 + m11 * other.m10 + m12 * other.m20,
                m11: m10 * other.m01 + m11 * other.m11 + m12 * other.m21,
                m12: m10 * other.m02 + m11 * other.m12 + m12 * other.m22,
                m20: m20 * other.m00 + m21 * other.m10 + m22 * other.m20,
                m21: m20 * other.m01 + m21 * other.m11 + m22 * other.m21,
                m22: m20 * other.m02 + m21 * other.m12 + m22 * other.m22
            )
        }

        func apply(_ v: Vec3) -> Vec3 {
            Vec3(
                x: m00 * v.x + m01 * v.y + m02 * v.z,
                y: m10 * v.x + m11 * v.y + m12 * v.z,
                z: m20 * v.x + m21 * v.y + m22 * v.z
            )
        }

        static func turnX(_ a: Double) -> Mat3 {
            let c = cos(a), s = sin(a)
            return Mat3(m00: 1, m01: 0, m02: 0, m10: 0, m11: c, m12: -s, m20: 0, m21: s, m22: c)
        }

        static func turnY(_ a: Double) -> Mat3 {
            let c = cos(a), s = sin(a)
            return Mat3(m00: c, m01: 0, m02: s, m10: 0, m11: 1, m12: 0, m20: -s, m21: 0, m22: c)
        }

        static func turnZ(_ a: Double) -> Mat3 {
            let c = cos(a), s = sin(a)
            return Mat3(m00: c, m01: -s, m02: 0, m10: s, m11: c, m12: 0, m20: 0, m21: 0, m22: 1)
        }

        static func viewAt(_ turn: Double) -> Mat3 {
            turnX(0.6155).multiply(turnY(.pi / 4.0 + (2.0 * .pi) * turn))
        }
    }

    private static let palettes: [(RGB, RGB, RGB)] = [
        (RGB(255, 107, 61), RGB(255, 179, 71), RGB(255, 61, 128)),
        (RGB(18, 163, 128), RGB(46, 212, 191), RGB(92, 227, 125)),
        (RGB(31, 107, 255), RGB(33, 212, 237), RGB(99, 102, 242)),
        (RGB(245, 158, 10), RGB(252, 224, 71), RGB(250, 115, 23)),
        (RGB(13, 166, 184), RGB(51, 212, 153), RGB(59, 130, 245)),
        (RGB(51, 212, 153), RGB(163, 230, 54), RGB(33, 212, 237)),
    ]

    private static func palette(for projectId: String) -> (RGB, RGB, RGB) {
        var value: UInt32 = 5381
        for scalar in projectId.unicodeScalars {
            value = value &* 33 &+ scalar.value
        }
        return palettes[Int(value) % palettes.count]
    }

    private static func toneSet(ink: RGB, palette: (RGB, RGB, RGB), color: Double) -> (RGB, RGB, RGB, RGB) {
        (
            ink.blended(to: palette.0, amount: color),
            ink.blended(to: palette.1, amount: color),
            ink.blended(to: palette.2, amount: color),
            ink.blended(to: RGB(255, 255, 255), amount: color)
        )
    }

    private static func paintOrb(
        in context: inout GraphicsContext,
        size: Double,
        ink: RGB,
        palette: (RGB, RGB, RGB),
        color: Double,
        turn: Double
    ) {
        let (a, b, c, white) = toneSet(ink: ink, palette: palette, color: color)
        let centre = size / 2.0
        let radius = size * 0.35
        let strokeWidth = max(size * 0.04, 0.9)
        let tau = 2.0 * .pi
        let light = -0.9 + tau * turn.truncatingRemainder(dividingBy: 1.0)
        let eye = 7.0

        let glassRect = CGRect(x: centre - radius, y: centre - radius, width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: glassRect),
            with: .radialGradient(
                Gradient(colors: [b.color(alpha: 0.22), a.color(alpha: 0.03)]),
                center: CGPoint(x: centre + cos(light) * radius * 0.4, y: centre + sin(light) * radius * 0.4),
                startRadius: 0,
                endRadius: radius
            )
        )

        let view = Mat3.viewAt(turn)
        let tumbles = [
            Mat3.turnY(0),
            Mat3.turnX(tau * turn),
            Mat3.turnZ(-2.0 * tau * turn),
        ]
        let segmentsCount = 48

        struct Segment {
            let from: CGPoint
            let to: CGPoint
            let depth: Double
        }

        var segments: [Segment] = []
        for index in 0..<3 {
            let placed = view.multiply(tumbles[index])
            var pts: [(CGPoint, Double)] = []
            pts.reserveCapacity(segmentsCount + 1)
            for step in 0...segmentsCount {
                let angle = (tau * Double(step)) / Double(segmentsCount)
                let v: Vec3
                switch index {
                case 0: v = Vec3(x: cos(angle), y: 0, z: sin(angle))
                case 1: v = Vec3(x: cos(angle), y: sin(angle), z: 0)
                default: v = Vec3(x: 0, y: cos(angle), z: sin(angle))
                }
                let p = placed.apply(v)
                let focus = eye / (eye - p.z)
                let pt = CGPoint(x: centre + p.x * radius * 0.9 * focus, y: centre - p.y * radius * 0.9 * focus)
                pts.append((pt, p.z))
            }
            for step in 1...segmentsCount {
                let prev = pts[step - 1]
                let curr = pts[step]
                segments.append(Segment(from: prev.0, to: curr.0, depth: (prev.1 + curr.1) / 2.0))
            }
        }

        segments.sort { $0.depth < $1.depth }
        for seg in segments {
            let near = (seg.depth + 1.0) / 2.0
            var path = Path()
            path.move(to: seg.from)
            path.addLine(to: seg.to)
            context.stroke(
                path,
                with: .color(b.blended(to: white, amount: near * 0.55).color(alpha: 0.16 + 0.78 * near)),
                style: StrokeStyle(lineWidth: strokeWidth * (0.45 + 0.9 * near), lineCap: .round)
            )
        }

        context.stroke(
            Path(ellipseIn: glassRect),
            with: .conicGradient(
                Gradient(stops: [
                    .init(color: white.color(alpha: 0.95), location: 0),
                    .init(color: b.color(alpha: 1.0), location: 0.18),
                    .init(color: a.color(alpha: 0.9), location: 0.5),
                    .init(color: c.color(alpha: 1.0), location: 0.78),
                    .init(color: white.color(alpha: 0.95), location: 1.0),
                ]),
                center: CGPoint(x: centre, y: centre),
                angle: .radians(light)
            ),
            lineWidth: strokeWidth * 0.7
        )
    }

    private static func paintBox(
        in context: inout GraphicsContext,
        size: Double,
        ink: RGB,
        palette: (RGB, RGB, RGB),
        color: Double,
        turn: Double
    ) {
        let (a, b, c, white) = toneSet(ink: ink, palette: palette, color: color)
        let centre = size / 2.0
        let scale = size * 0.235
        let strokeWidth = max(size * 0.045, 0.9)
        let tau = 2.0 * .pi
        let light = -0.9 + tau * turn
        let lit = Vec3(x: cos(light) * 0.7, y: -sin(light) * 0.7, z: 0.55)
        let eye = 4.5
        let half = 0.88
        let rotation = Mat3.viewAt(turn)

        let unit: [Vec3] = [
            Vec3(x: -1, y: -1, z: -1), Vec3(x: 1, y: -1, z: -1), Vec3(x: 1, y: 1, z: -1), Vec3(x: -1, y: 1, z: -1),
            Vec3(x: -1, y: -1, z: 1), Vec3(x: 1, y: -1, z: 1), Vec3(x: 1, y: 1, z: 1), Vec3(x: -1, y: 1, z: 1),
        ]

        let points = unit.map { v -> (point: CGPoint, depth: Double, focus: Double) in
            let r = rotation.apply(Vec3(x: v.x * half, y: v.y * half, z: v.z * half))
            let focus = eye / (eye - r.z)
            return (CGPoint(x: centre + r.x * focus * scale, y: centre - r.y * focus * scale), r.z, focus)
        }

        let faceSpecs: [(corners: [Int], normal: Vec3)] = [
            ([0, 1, 2, 3], Vec3(x: 0, y: 0, z: -1)),
            ([4, 5, 6, 7], Vec3(x: 0, y: 0, z: 1)),
            ([0, 1, 5, 4], Vec3(x: 0, y: -1, z: 0)),
            ([3, 2, 6, 7], Vec3(x: 0, y: 1, z: 0)),
            ([0, 3, 7, 4], Vec3(x: -1, y: 0, z: 0)),
            ([1, 2, 6, 5], Vec3(x: 1, y: 0, z: 0)),
        ]

        let faces = faceSpecs.map { spec -> (corners: [Int], toward: Bool, shade: Double) in
            let n = rotation.apply(spec.normal)
            let f = rotation.apply(Vec3(x: spec.normal.x * half, y: spec.normal.y * half, z: spec.normal.z * half))
            let toward = n.x * -f.x + n.y * -f.y + n.z * (eye - f.z) > 0
            let shade = min(max(0.5 + 0.5 * (n.x * lit.x + n.y * lit.y + n.z * lit.z), 0), 1)
            return (spec.corners, toward, shade)
        }

        for face in faces where face.toward {
            var path = Path()
            for (step, corner) in face.corners.enumerated() {
                let pt = points[corner].point
                if step == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            context.fill(path, with: .color(b.blended(to: white, amount: face.shade * 0.55).color(alpha: 0.06 + 0.24 * face.shade)))
        }

        let edges: [(Int, Int)] = [
            (0, 1), (1, 2), (2, 3), (3, 0),
            (4, 5), (5, 6), (6, 7), (7, 4),
            (0, 4), (1, 5), (2, 6), (3, 7),
        ]

        for (index, (from, to)) in edges.enumerated() {
            let start = points[from]
            let end = points[to]
            let front = faces.contains { $0.toward && $0.corners.contains(from) && $0.corners.contains(to) }
            let near = min(max(0.5 + ((start.depth + end.depth) / 2.0) * 0.35, 0), 1)
            let width = strokeWidth * pow((start.focus + end.focus) / 2.0, 1.5)
            let sweep = 0.5 + 0.5 * sin(light + Double(index) * 1.3)
            let edge = a.blended(to: c, amount: sweep).blended(to: white, amount: near * 0.55)
            var path = Path()
            path.move(to: start.point)
            path.addLine(to: end.point)
            context.stroke(
                path,
                with: .color(edge.color(alpha: front ? 0.95 : 0.28)),
                style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            )
        }
    }
}
