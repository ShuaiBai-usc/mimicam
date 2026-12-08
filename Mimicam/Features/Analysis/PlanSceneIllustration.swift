// The dark 3D illustration on Analyzing and Analyzed: room, table, people and
// props, lights and the phone's view cone, drawn from the shot's plan.
// Owner: P2. Task card: Docs/tasks/P2-04.md
// Figma: Analyzing 1–4 (52:196, 171:1460, 171:1613, 171:1766), Analyzed (52:346)
//
// AGENTS.md: the 3D screens in Figma are illustrations; match their look and
// take the geometry from the plan data. This is a flat Canvas drawing with a
// simple oblique projection, not SceneKit (that is P3's plan screen).

import SwiftUI

struct PlanSceneIllustration: View, Animatable {
    let plan: ShotPlan
    /// How many Analyzing steps are done: 0 space, 1 people & props, 2 lights, 3 camera move, 4 ready.
    let revealed: Int
    /// 0 to 1 while a step is running, for the scan line on step 1 and 2.
    var scanPhase: Double
    /// False for scenes without a table (a car seat, a bed): no table box is drawn.
    var hasTable = true

    var animatableData: Double {
        get { scanPhase }
        set { scanPhase = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let projector = Projector(size: size)
            drawRoom(&context, projector)
            if revealed == 0 || revealed == 1 { drawScanDots(&context, size: size) }
            if revealed >= 1 { drawSubjects(&context, projector, dashed: revealed == 1) }
            if revealed >= 1 && hasTable { drawTable(&context, projector) }
            if revealed >= 2 { drawLights(&context, projector) }
            if revealed >= 3 { drawCamera(&context, projector) }
            if revealed <= 1 { drawScanLine(&context, size: size) }
        }
        .background(DS.Palette.night)
        .accessibilityElement()
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        "\(plan.lights.count) lights, \(plan.subjects.count) people and props, camera \(LibraryFormat.move(plan.move.type).lowercased())"
    }

    // MARK: Projection

    /// Oblique view from the front and above: x to the right, z toward the viewer, y up.
    private struct Projector {
        let size: CGSize
        var scale: CGFloat { min(size.width, size.height) * 0.26 }
        var origin: CGPoint { CGPoint(x: size.width / 2, y: size.height * 0.5) }

        func point(_ v: Vec3) -> CGPoint {
            CGPoint(x: origin.x + CGFloat(v.x) * scale,
                    y: origin.y + CGFloat(v.z) * scale * 0.5 - CGFloat(v.y) * scale * 0.85)
        }

        func point(x: Double, y: Double, z: Double) -> CGPoint { point(Vec3(x: x, y: y, z: z)) }
    }

    private static let floor = -0.75
    private static let room = 1.6
    private static let wallTop = 1.1

    // MARK: Layers

    private func drawRoom(_ context: inout GraphicsContext, _ p: Projector) {
        let r = Self.room, f = Self.floor, top = Self.wallTop
        // Floor as a diamond, with a grid.
        let corners = [(0.0, -r), (r, 0.0), (0.0, r), (-r, 0.0)].map { p.point(x: $0.0, y: f, z: $0.1) }
        var floorPath = Path()
        floorPath.addLines(corners)
        floorPath.closeSubpath()
        context.fill(floorPath, with: .color(DS.Palette.paper.opacity(0.03)))

        var grid = Path()
        for i in 1..<4 {
            let t = Double(i) / 4
            grid.move(to: lerp(corners[0], corners[1], t)); grid.addLine(to: lerp(corners[3], corners[2], t))
            grid.move(to: lerp(corners[0], corners[3], t)); grid.addLine(to: lerp(corners[1], corners[2], t))
        }
        context.stroke(grid, with: .color(DS.Palette.paper.opacity(0.08)), lineWidth: 1)
        context.stroke(floorPath, with: .color(DS.Palette.paper.opacity(0.22)), lineWidth: 1)

        // Two back walls.
        var walls = Path()
        for corner in [(0.0, -r), (r, 0.0), (-r, 0.0)] {
            walls.move(to: p.point(x: corner.0, y: f, z: corner.1))
            walls.addLine(to: p.point(x: corner.0, y: top, z: corner.1))
        }
        walls.move(to: p.point(x: -r, y: top, z: 0))
        walls.addLine(to: p.point(x: 0, y: top, z: -r))
        walls.addLine(to: p.point(x: r, y: top, z: 0))
        context.stroke(walls, with: .color(DS.Palette.paper.opacity(0.22)), lineWidth: 1)
    }

    private func drawTable(_ context: inout GraphicsContext, _ p: Projector) {
        let h = 0.3, top = 0.0, bottom = top - 0.18
        let topCorners = [(0.0, -h), (h, 0.0), (0.0, h), (-h, 0.0)].map { p.point(x: $0.0, y: top, z: $0.1) }
        let bottomCorners = [(0.0, -h), (h, 0.0), (0.0, h), (-h, 0.0)].map { p.point(x: $0.0, y: bottom, z: $0.1) }
        var box = Path()
        box.addLines(topCorners); box.closeSubpath()
        for i in [1, 2, 3] { box.move(to: topCorners[i]); box.addLine(to: bottomCorners[i]) }
        box.move(to: bottomCorners[1]); box.addLine(to: bottomCorners[2]); box.addLine(to: bottomCorners[3])
        context.fill(Path { $0.addLines(topCorners); $0.closeSubpath() }, with: .color(DS.Palette.paper.opacity(0.06)))
        context.stroke(box, with: .color(DS.Palette.paper.opacity(0.5)), lineWidth: 1)
    }

    private func drawSubjects(_ context: inout GraphicsContext, _ p: Projector, dashed: Bool) {
        let style = StrokeStyle(lineWidth: 1.5, dash: dashed ? [3, 3] : [])
        for subject in plan.subjects {
            let base = p.point(x: subject.position.x, y: Self.floor, z: subject.position.z)
            switch subject.kind {
            case .person:
                let bodyHeight = p.scale * 0.55, width = p.scale * 0.17
                let body = Path(roundedRect: CGRect(x: base.x - width / 2, y: base.y - bodyHeight,
                                                    width: width, height: bodyHeight),
                                cornerRadius: width / 2)
                let headSize = width * 0.9
                let head = Path(ellipseIn: CGRect(x: base.x - headSize / 2, y: base.y - bodyHeight - headSize - 3,
                                                  width: headSize, height: headSize))
                if dashed {
                    context.stroke(body, with: .color(DS.Palette.signal), style: style)
                    context.stroke(head, with: .color(DS.Palette.signal), style: style)
                } else {
                    context.fill(body, with: .color(DS.Palette.graphite))
                    context.fill(head, with: .color(DS.Palette.graphite))
                }
            case .prop:
                let top = p.point(subject.position)
                let side = p.scale * 0.1
                let rect = Path(roundedRect: CGRect(x: top.x - side / 2, y: top.y - side * 1.3,
                                                    width: side, height: side * 1.3), cornerRadius: 3)
                if dashed {
                    context.stroke(rect, with: .color(DS.Palette.signal), style: style)
                } else {
                    context.fill(rect, with: .color(revealed >= 4 ? DS.Palette.signal : DS.Palette.mute))
                }
            }
        }
    }

    private func drawLights(_ context: inout GraphicsContext, _ p: Projector) {
        for light in plan.lights {
            let c = p.point(light.position)
            let halo = 14.0, dot = 5.0 + 2 * light.intensity
            context.fill(Path(ellipseIn: CGRect(x: c.x - halo, y: c.y - halo, width: halo * 2, height: halo * 2)),
                         with: .color(DS.Palette.paper.opacity(0.1)))
            context.fill(Path(ellipseIn: CGRect(x: c.x - dot, y: c.y - dot, width: dot * 2, height: dot * 2)),
                         with: .color(DS.Palette.paper))
        }
    }

    private func drawCamera(_ context: inout GraphicsContext, _ p: Projector) {
        let camera = p.point(plan.camera.position)
        // The cone opens toward the table; its width follows the lens (36 mm wide frame).
        let halfAngle = atan(18.0 / Double(max(plan.lensMM, 10)))
        let distance = max(0.2, hypot(plan.camera.position.x, plan.camera.position.z))
        let spread = tan(halfAngle) * distance
        let target = p.point(x: 0, y: 0, z: 0)
        let left = p.point(x: -spread, y: 0, z: 0), right = p.point(x: spread, y: 0, z: 0)
        var cone = Path()
        cone.move(to: camera); cone.addLine(to: CGPoint(x: left.x, y: target.y))
        cone.addLine(to: CGPoint(x: right.x, y: target.y)); cone.closeSubpath()
        context.fill(cone, with: .color(DS.Palette.signal.opacity(0.22)))
        var edges = Path()
        edges.move(to: camera); edges.addLine(to: CGPoint(x: left.x, y: target.y))
        edges.move(to: camera); edges.addLine(to: CGPoint(x: right.x, y: target.y))
        context.stroke(edges, with: .color(DS.Palette.signal), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))

        // Camera move: line from the start to the end pose.
        if plan.move.type != .staticShot {
            var path = Path()
            path.move(to: camera)
            path.addLine(to: p.point(plan.move.end.position))
            context.stroke(path, with: .color(DS.Palette.signal), lineWidth: 2)
        }

        // The phone: a white triangle pointing at the scene.
        let s = 9.0
        var phone = Path()
        phone.move(to: CGPoint(x: camera.x - s, y: camera.y - s * 0.6))
        phone.addLine(to: CGPoint(x: camera.x + s, y: camera.y - s * 0.6))
        phone.addLine(to: CGPoint(x: camera.x, y: camera.y + s * 0.6))
        phone.closeSubpath()
        context.fill(phone, with: .color(DS.Palette.paper))
    }

    /// Scattered Signal points while the space is being read (52:196, 171:1460).
    private func drawScanDots(_ context: inout GraphicsContext, size: CGSize) {
        var generator = SeededRandom(seed: 579)
        for _ in 0..<46 {
            let x = generator.next() * size.width * 0.84 + size.width * 0.08
            let y = generator.next() * size.height * 0.6 + size.height * 0.22
            let visible = y < size.height * (0.15 + scanPhase * 0.85) || revealed >= 1
            guard visible else { continue }
            let r = 1.2 + generator.next() * 1.6
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(DS.Palette.signal.opacity(0.8)))
        }
    }

    private func drawScanLine(_ context: inout GraphicsContext, size: CGSize) {
        let y = size.height * (0.15 + scanPhase * 0.7)
        let line = Path(CGRect(x: size.width * 0.06, y: y, width: size.width * 0.88, height: 2))
        var glow = context
        glow.addFilter(.blur(radius: 4))
        glow.fill(line, with: .color(DS.Palette.signal))
        context.fill(line, with: .color(DS.Palette.signal))
    }

    private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

/// Same dots on every draw, so the scan does not flicker.
private struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(UInt64(1) << 31)
    }
}

#Preview {
    VStack {
        PlanSceneIllustration(plan: MockData.analysis.shots[2].plan, revealed: 1, scanPhase: 0.6)
            .frame(height: 372)
        PlanSceneIllustration(plan: MockData.analysis.shots[2].plan, revealed: 4, scanPhase: 0)
            .frame(height: 372)
    }
    .padding()
}
