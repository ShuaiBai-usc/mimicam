// Owner: P3. Task cards: Docs/tasks/P3-01.md, P3-02.md, P3-05.md, P3-06.md
// Figma: Plan · Scene (53:302), Top view (185:2079), Tab × view (177:1512, 177:1734, 177:1950),
// Move playing (74:1527, 177:2442, 185:2554). The 3D plan in Figma is an illustration:
// the look (dark card, faint grid, white outlines, Signal view cone and markers) comes from
// Figma, the geometry comes only from the plan data.
//
// Coordinates follow Docs/contract.md and map 1:1 onto SceneKit:
// meters, origin at the center of the table top, x right, y up, z toward the camera.
//
// Natural light (P4-06 / P4-07 follow-up). There is no outdoor or sun field in the
// contract, so natural light is drawn from what the plan and scan already say:
// - Indoors, a light whose gear is `.window` is drawn as a window frame with a soft
//   daylight shaft falling on the table, and the scanned windows are drawn in the walls.
// - Outdoors (P4-07 hands over a scan with no walls, windows or table), the key light is
//   the sun: P4 turns the user until the sun sits where the plan's key light is, so the
//   sun is drawn in the key light's direction with parallel rays.
// DESIGN-GAP: Figma has no natural-light or outdoor 3D frames; this reuses the plan's
// line style. Listed in the PR for P1.

import SceneKit
import SwiftUI
import UIKit

enum PlanViewPreset: String, CaseIterable, Hashable {
    case top, front, side, free

    var title: String {
        switch self {
        case .top: "Top"
        case .front: "Front"
        case .side: "Side"
        case .free: "Free"
        }
    }
}

/// A numbered marker in the 3D view, matching a checklist row.
struct PlanMarker: Hashable {
    var number: Int
    var position: Vec3
}

enum PlanSceneBuilder {

    // MARK: Node names

    enum NodeName {
        static let phone = "plan.phone"
        static let viewCone = "plan.viewCone"
        static let table = "plan.table"
        static let room = "plan.room"
        static let floorGrid = "plan.floorGrid"
        static let markers = "plan.markers"
        static let movePath = "plan.movePath"
        static let highlight = "plan.highlight"
        static let camera = "plan.camera"
        static let subjectPrefix = "plan.subject."
        static let lightPrefix = "plan.light."
        static func subject(_ id: UUID) -> String { subjectPrefix + id.uuidString }
        static func light(_ id: UUID) -> String { lightPrefix + id.uuidString }
    }

    // MARK: Space

    struct TableBox {
        var center: SCNVector3
        var size: SCNVector3
    }

    /// The box the plan is drawn in, worked out from the scan when there is one.
    struct Space {
        var minX: Float, maxX: Float
        var minZ: Float, maxZ: Float
        var floorY: Float
        var ceilingY: Float
        var table: TableBox?
        /// Outdoors: no walls, the sun is the key light.
        var isOutdoors: Bool
        /// Horizontal reach of everything in the plan, for framing the views.
        var reach: Float
        /// Highest point of the plan (lights, phone), for framing the views.
        var top: Float
        /// Windows from the scan: a window light is drawn at the nearest one.
        var windows: [Opening] = []
        /// How far out the sun is drawn, fixed from the plan alone so the framing that
        /// includes the sun cannot push the sun further out.
        var sunDistance: Float = 1.4

        var extent: Float { max(maxX - minX, maxZ - minZ, ceilingY - floorY) }
    }

    /// Contract: "The floor is at y = -(table height), about -0.75."
    static let defaultFloorY: Float = -0.75

    /// P4-07 hands the plan adapter a 20 x 10 x 20 m scan with no walls, no windows and
    /// no table when the user shoots outdoors. The contract has no flag for it, so it is
    /// recognised by that shape. TODO(P3): switch to a contract flag if P5 adds one.
    static func isOutdoors(_ room: RoomScan?) -> Bool {
        guard let room else { return false }
        return room.walls.isEmpty && room.windows.isEmpty && room.table == nil && room.size.x >= 10
    }

    static func space(for plan: ShotPlan, room: RoomScan?) -> Space {
        var space = baseSpace(for: plan, room: room)
        space.windows = room?.windows ?? []
        space.sunDistance = max(space.reach + 0.6, 1.4)
        // Keep a window light or the sun in frame: they are drawn out at the window or
        // in the sky, not at the plan point.
        for light in plan.lights where isWindowLight(light) || (space.isOutdoors && light.role == .key) {
            let p = drawnPosition(of: light, space: space)
            space.reach = max(space.reach, max(abs(p.x), abs(p.z)))
            space.top = max(space.top, p.y)
        }
        return space
    }

    private static func baseSpace(for plan: ShotPlan, room: RoomScan?) -> Space {
        let reach = planReach(plan)
        let top = planTop(plan)

        if isOutdoors(room) {
            let half = max(reach + 0.8, 1.8)
            return Space(minX: -half, maxX: half, minZ: -half, maxZ: half,
                         floorY: defaultFloorY, ceilingY: defaultFloorY + 2.2,
                         table: nil, isOutdoors: true, reach: reach, top: top)
        }

        if let room, !room.walls.isEmpty {
            var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
            var minZ = Float.greatestFiniteMagnitude, maxZ = -Float.greatestFiniteMagnitude
            var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
            for wall in room.walls {
                let c = wall.center, s = wall.size
                minX = min(minX, Float(c.x - s.x / 2)); maxX = max(maxX, Float(c.x + s.x / 2))
                minZ = min(minZ, Float(c.z - s.z / 2)); maxZ = max(maxZ, Float(c.z + s.z / 2))
                minY = min(minY, Float(c.y - s.y / 2)); maxY = max(maxY, Float(c.y + s.y / 2))
            }
            return Space(minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, floorY: minY, ceilingY: maxY,
                         table: room.table.map(tableBox), isOutdoors: false, reach: reach, top: top)
        }

        // A scan without walls (plane detection fallback), or no scan yet.
        let size = room?.size ?? Vec3(x: 3.6, y: 2.6, z: 4.2)
        let halfX = Float(size.x) / 2, halfZ = Float(size.z) / 2
        let table: TableBox?
        if let room {
            table = room.table.map(tableBox)
        } else {
            table = TableBox(center: SCNVector3(0, -0.015, 0), size: SCNVector3(1.2, 0.03, 0.7))
        }
        return Space(minX: -halfX, maxX: halfX, minZ: -halfZ, maxZ: halfZ,
                     floorY: defaultFloorY, ceilingY: defaultFloorY + Float(size.y),
                     table: table, isOutdoors: false, reach: reach, top: top)
    }

    private static func tableBox(_ plane: Plane) -> TableBox {
        let thickness = max(Float(plane.size.y), 0.03)
        return TableBox(center: SCNVector3(Float(plane.center.x), Float(plane.center.y) - thickness / 2, Float(plane.center.z)),
                        size: SCNVector3(Float(plane.size.x), thickness, Float(plane.size.z)))
    }

    private static func planPoints(_ plan: ShotPlan) -> [Vec3] {
        plan.lights.map(\.position) + plan.subjects.map(\.position) + [plan.camera.position, plan.move.end.position]
    }

    private static func planReach(_ plan: ShotPlan) -> Float {
        planPoints(plan).map { Float(max(abs($0.x), abs($0.z))) }.max() ?? 1
    }

    private static func planTop(_ plan: ShotPlan) -> Float {
        planPoints(plan).map { Float($0.y) }.max() ?? 0.6
    }

    // MARK: Scene

    static func makeScene(plan: ShotPlan, room: RoomScan?) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        let space = space(for: plan, room: room)
        let root = scene.rootNode

        addSceneLights(to: root)
        root.addChildNode(floorGrid(space))
        if !space.isOutdoors { root.addChildNode(roomOutline(space)) }
        for window in room?.windows ?? [] { root.addChildNode(scannedWindowNode(window)) }
        if let table = space.table { root.addChildNode(tableNode(table)) }
        for subject in plan.subjects { root.addChildNode(subjectNode(subject, floorY: space.floorY)) }
        for light in plan.lights { root.addChildNode(lightNode(light, space: space)) }
        root.addChildNode(phoneNode(camera: plan.camera, lensMM: plan.lensMM))
        return scene
    }

    // MARK: Camera presets (P3-02)

    struct CameraPose {
        var transform: SCNMatrix4
        var orthographicScale: Double
        var target: SCNVector3
    }

    static func makeCameraNode(pose: CameraPose) -> SCNNode {
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = pose.orthographicScale
        camera.zNear = 0.01
        camera.zFar = 100
        let node = SCNNode()
        node.name = NodeName.camera
        node.camera = camera
        node.transform = pose.transform
        return node
    }

    /// Where the card's camera sits for each view. All views are orthographic, like
    /// the flat Figma illustrations. Top: straight down, the phone at the bottom.
    /// Front: from the camera side. Side: from camera-right, so the phone is on the left.
    /// Free: three-quarter from above, the whole room in view.
    static func pose(for preset: PlanViewPreset, space: Space) -> CameraPose {
        let framed = max(space.reach + 0.35, 0.9)
        let midY = (space.floorY + max(space.top, 0.3)) / 2
        let helper = SCNNode()
        let target: SCNVector3
        let scale: Float

        switch preset {
        case .top:
            target = SCNVector3(0, 0, 0)
            helper.position = SCNVector3(0, 12, 0)
            helper.look(at: target, up: SCNVector3(0, 0, -1), localFront: SCNVector3(0, 0, -1))
            scale = framed * 0.72
        case .front:
            target = SCNVector3(0, midY, 0)
            helper.position = SCNVector3(0, midY, 12)
            helper.look(at: target)
            scale = max(framed * 0.68, (max(space.top, 0.3) - space.floorY) * 0.62)
        case .side:
            target = SCNVector3(0, midY, 0)
            helper.position = SCNVector3(12, midY, 0)
            helper.look(at: target)
            scale = max(framed * 0.68, (max(space.top, 0.3) - space.floorY) * 0.62)
        case .free:
            target = SCNVector3(0, space.floorY * 0.4, 0)
            let direction = normalized(SCNVector3(1.0, 0.9, 1.15))
            helper.position = target + direction * 12
            helper.look(at: target)
            // Framed on the plan, not the whole room: a scanned room is several meters
            // across and would shrink the setup to a dot. The room's edges run off the card.
            scale = framed * (space.isOutdoors ? 1.25 : 1.05)
        }
        return CameraPose(transform: helper.transform, orthographicScale: Double(scale), target: target)
    }

    // MARK: Scene lighting

    private static func addSceneLights(to root: SCNNode) {
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 650
        root.addChildNode(ambient)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 500
        key.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 5, 0)
        root.addChildNode(key)
    }

    // MARK: Room

    private static func floorGrid(_ space: Space) -> SCNNode {
        let step: Float = 0.5
        var points: [SCNVector3] = []
        var x = (space.minX / step).rounded(.up) * step
        while x <= space.maxX + 0.001 {
            points += [SCNVector3(x, space.floorY, space.minZ), SCNVector3(x, space.floorY, space.maxZ)]
            x += step
        }
        var z = (space.minZ / step).rounded(.up) * step
        while z <= space.maxZ + 0.001 {
            points += [SCNVector3(space.minX, space.floorY, z), SCNVector3(space.maxX, space.floorY, z)]
            z += step
        }
        let node = lineNode(points, color: PlanColors.grid)
        node.name = NodeName.floorGrid
        return node
    }

    private static func roomOutline(_ space: Space) -> SCNNode {
        let (x0, x1, z0, z1) = (space.minX, space.maxX, space.minZ, space.maxZ)
        let (y0, y1) = (space.floorY, space.ceilingY)
        let corners = [SCNVector3(x0, y0, z0), SCNVector3(x1, y0, z0), SCNVector3(x1, y0, z1), SCNVector3(x0, y0, z1),
                       SCNVector3(x0, y1, z0), SCNVector3(x1, y1, z0), SCNVector3(x1, y1, z1), SCNVector3(x0, y1, z1)]
        let node = lineNode(boxEdges.flatMap { [corners[$0.0], corners[$0.1]] }, color: PlanColors.outline)
        node.name = NodeName.room
        return node
    }

    /// A window from the scan (P3-06): frame and cross in the wall, with a faint
    /// daylight fill so it reads as a light source.
    static func scannedWindowNode(_ window: Opening) -> SCNNode {
        let node = SCNNode()
        node.name = "plan.window"
        node.position = vec(window.center)
        let facing = vec(window.facing)
        // Turn the node so its local -z points into the room (along `facing`).
        node.look(at: node.position + facing)
        node.addChildNode(windowFrame(width: Float(window.width), height: Float(window.height)))
        return node
    }

    private static func windowFrame(width: Float, height: Float) -> SCNNode {
        let node = SCNNode()
        let w = width / 2, h = height / 2
        let frame = [SCNVector3(-w, -h, 0), SCNVector3(w, -h, 0), SCNVector3(w, -h, 0), SCNVector3(w, h, 0),
                     SCNVector3(w, h, 0), SCNVector3(-w, h, 0), SCNVector3(-w, h, 0), SCNVector3(-w, -h, 0),
                     SCNVector3(0, -h, 0), SCNVector3(0, h, 0), SCNVector3(-w, 0, 0), SCNVector3(w, 0, 0)]
        node.addChildNode(lineNode(frame, color: PlanColors.daylightLine))
        let pane = SCNPlane(width: CGFloat(width), height: CGFloat(height))
        let mat = glowMaterial(PlanColors.daylightPane)
        mat.isDoubleSided = true
        mat.writesToDepthBuffer = false
        pane.firstMaterial = mat
        node.addChildNode(SCNNode(geometry: pane))
        return node
    }

    private static func tableNode(_ table: TableBox) -> SCNNode {
        let box = SCNBox(width: CGFloat(table.size.x), height: CGFloat(table.size.y),
                         length: CGFloat(table.size.z), chamferRadius: 0.004)
        box.firstMaterial = material(PlanColors.table)
        let node = SCNNode(geometry: box)
        node.name = NodeName.table
        node.position = table.center
        node.addChildNode(edgesOfBox(size: table.size, color: PlanColors.outline))
        return node
    }

    // MARK: Subjects

    private static func subjectNode(_ subject: Subject, floorY: Float) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.subject(subject.id)
        let p = subject.position
        switch subject.kind {
        case .person:
            // A standing figure on the floor at the subject's x/z, like the grey
            // figures in Figma. The plan's y is where the action is (hands).
            node.position = SCNVector3(Float(p.x), floorY, Float(p.z))
            let body = SCNCapsule(capRadius: 0.16, height: 1.25)
            body.firstMaterial = material(PlanColors.person)
            // Slightly see-through, so a person in front of the table in Front view
            // does not hide the setup.
            node.opacity = 0.8
            let bodyNode = SCNNode(geometry: body)
            bodyNode.position = SCNVector3(0, 0.625, 0)
            let head = SCNSphere(radius: 0.12)
            head.firstMaterial = material(PlanColors.person)
            let headNode = SCNNode(geometry: head)
            headNode.position = SCNVector3(0, 1.42, 0)
            node.addChildNode(bodyNode)
            node.addChildNode(headNode)
        case .prop:
            let side: Float = 0.12
            let box = SCNBox(width: CGFloat(side), height: CGFloat(side), length: CGFloat(side), chamferRadius: 0.012)
            box.firstMaterial = material(PlanColors.prop)
            node.position = SCNVector3(Float(p.x), Float(p.y), Float(p.z))
            node.addChildNode(SCNNode(geometry: box))
            node.addChildNode(edgesOfBox(size: SCNVector3(side, side, side), color: PlanColors.outline))
        }
        return node
    }

    /// Signal outline around a subject while its Keep / Remove sheet is open (P3-05).
    static func highlightNode(around node: SCNNode) -> SCNNode {
        let (lo, hi) = node.boundingBox
        let pad: Float = 0.05
        let size = SCNVector3(hi.x - lo.x + pad * 2, hi.y - lo.y + pad * 2, hi.z - lo.z + pad * 2)
        let outline = edgesOfBox(size: size, color: PlanColors.signal)
        outline.position = SCNVector3((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2)
        outline.name = NodeName.highlight
        return outline
    }

    // MARK: Lights

    /// Where a light is drawn. Outdoors the key light is the sun, drawn far out in the
    /// key light's direction; every other light is drawn at its plan position.
    static func drawnPosition(of light: LightSpec, space: Space) -> SCNVector3 {
        if space.isOutdoors && light.role == .key { return sunPosition(for: light, space: space) }
        if isWindowLight(light) { return windowPosition(for: light, space: space) }
        return vec(light.position)
    }

    static func isWindowLight(_ light: LightSpec) -> Bool { light.gear == .window || light.role == .window }

    /// A window is fixed in the room: draw it at the nearest scanned window. Without a
    /// scan, keep the plan's direction but put it where a window could be: at least
    /// 1.3 m from the table and at window height, so the daylight visibly travels in.
    static func windowPosition(for light: LightSpec, space: Space) -> SCNVector3 {
        let planned = vec(light.position)
        if let nearest = space.windows.min(by: {
            length(vec($0.center) + planned * -1) < length(vec($1.center) + planned * -1)
        }) {
            return vec(nearest.center)
        }
        var flat = SCNVector3(planned.x, 0, planned.z)
        if length(flat) < 0.05 { flat = SCNVector3(-1, 0, 0) }
        let out = normalized(flat) * max(length(flat), 1.3)
        return SCNVector3(out.x, max(planned.y, 0.55), out.z)
    }

    private static func sunDirection(for light: LightSpec) -> SCNVector3 {
        var d = vec(light.position)
        // Keep the sun above the horizon even if the key light sits low.
        d.y = max(d.y, 0.35 * max(abs(d.x), abs(d.z), 0.3))
        return normalized(d)
    }

    private static func sunPosition(for light: LightSpec, space: Space) -> SCNVector3 {
        sunDirection(for: light) * space.sunDistance
    }

    private static func lightNode(_ light: LightSpec, space: Space) -> SCNNode {
        if space.isOutdoors && light.role == .key { return sunNode(light, space: space) }
        if isWindowLight(light) { return windowLightNode(light, space: space) }

        let node = SCNNode()
        node.name = NodeName.light(light.id)
        node.position = vec(light.position)

        let dot = SCNSphere(radius: 0.035)
        dot.firstMaterial = glowMaterial(PlanColors.light)
        node.addChildNode(SCNNode(geometry: dot))
        let halo = SCNSphere(radius: 0.085)
        halo.firstMaterial = glowMaterial(PlanColors.lightHalo)
        node.addChildNode(SCNNode(geometry: halo))

        let distance = length(node.position)
        if distance > 0.05 {
            // `look(at:)` takes world coordinates. The light node is not in the scene
            // yet, so its own transform is the world transform, and the root it joins
            // has the identity transform: aiming at (0,0,0) aims at the table center.
            let aim = SCNNode()
            node.addChildNode(aim)
            aim.look(at: SCNVector3Zero)

            let beamLength = CGFloat(distance * 0.8)
            let spread = CGFloat(0.12 + 0.18 * min(max(light.intensity, 0), 1))
            let cone = SCNCone(topRadius: spread, bottomRadius: 0.02, height: beamLength)
            cone.radialSegmentCount = 32
            let mat = glowMaterial(PlanColors.beam)
            mat.isDoubleSided = true
            mat.writesToDepthBuffer = false
            cone.firstMaterial = mat
            let beam = SCNNode(geometry: cone)
            // SCNCone runs along +y with its top at +y; turn it to run along -z
            // (the aim node's front), wide end away from the light.
            beam.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
            beam.position = SCNVector3(0, 0, -Float(beamLength) / 2)
            aim.addChildNode(beam)
        }
        return node
    }

    /// Indoors: a window used as a light. Window frame facing the table, and a soft
    /// shaft of daylight from the window onto the table top.
    private static func windowLightNode(_ light: LightSpec, space: Space) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.light(light.id)
        let position = windowPosition(for: light, space: space)
        let scanned = space.windows.first { length(vec($0.center) + position * -1) < 0.01 }
        let width = Float(scanned?.width ?? 0.9), height = Float(scanned?.height ?? 1.1)

        // Face the table horizontally (windows are upright).
        let frame = SCNNode()
        frame.position = position
        frame.look(at: SCNVector3(0, position.y, 0))
        frame.addChildNode(windowFrame(width: width, height: height))
        node.addChildNode(frame)

        // Daylight shaft: from the window rectangle to a patch on the table top.
        let corners = [SCNVector3(-width / 2, -height / 2, 0), SCNVector3(width / 2, -height / 2, 0),
                       SCNVector3(width / 2, height / 2, 0), SCNVector3(-width / 2, height / 2, 0)]
            .map { frame.convertPosition($0, to: nil) }
        // The patch on the table keeps the window's left and right, and light from the
        // top of the window lands on the far side of the patch, so the shaft never twists.
        let right = normalized(frame.convertVector(SCNVector3(1, 0, 0), to: nil))
        var toward = SCNVector3(-position.x, 0, -position.z)
        toward = length(toward) > 0.001 ? normalized(toward) : SCNVector3(0, 0, -1)
        let tabletop = SCNVector3(0, 0.002, 0)
        let far = [tabletop + right * -0.32 + toward * -0.2, tabletop + right * 0.32 + toward * -0.2,
                   tabletop + right * 0.32 + toward * 0.2, tabletop + right * -0.32 + toward * 0.2]
        node.addChildNode(shaftNode(near: corners, far: far, fill: PlanColors.daylightShaft))
        node.addChildNode(lineNode(zip(corners, far).flatMap { [$0, $1] }, color: PlanColors.daylightRay))
        return node
    }

    /// Outdoors: the sun in the key light's direction, with parallel rays onto the ground.
    private static func sunNode(_ light: LightSpec, space: Space) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.light(light.id)
        let position = sunPosition(for: light, space: space)
        node.position = position

        let core = SCNSphere(radius: 0.11)
        core.firstMaterial = glowMaterial(PlanColors.sun)
        node.addChildNode(SCNNode(geometry: core))
        for (radius, color) in [(0.2, PlanColors.sunHalo), (0.32, PlanColors.sunHaloOuter)] {
            let halo = SCNSphere(radius: radius)
            halo.firstMaterial = glowMaterial(color)
            node.addChildNode(SCNNode(geometry: halo))
        }

        // Parallel rays: a small grid of lines along -direction, from a plane near the
        // sun down to the ground, spread around the subject.
        let direction = sunDirection(for: light)
        let side = normalized(cross(direction, SCNVector3(0, 1, 0)))
        let up = normalized(cross(side, direction))
        var rays: [SCNVector3] = []
        for i in -2...2 {
            for j in -1...1 {
                let offset = side * (Float(i) * 0.22) + up * (Float(j) * 0.22)
                let start = SCNVector3(offset.x, offset.y, offset.z) + direction * -0.15
                // Ray end on the ground plane (y = floor), in world space minus the node position.
                let worldStart = position + start
                let t = (worldStart.y - space.floorY) / max(direction.y, 0.05)
                let worldEnd = worldStart + direction * -t
                rays += [start, worldEnd + position * -1]
            }
        }
        node.addChildNode(lineNode(rays, color: PlanColors.sunRay))
        return node
    }

    // MARK: Phone and move

    /// The phone at a pose, with its view cone. Faces -z (toward the table) and tilts
    /// by `tiltDeg`, negative pointing down.
    static func phoneNode(camera: CameraSpec, lensMM: Int) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.phone
        apply(pose: camera, to: node)

        let body = SCNBox(width: 0.075, height: 0.155, length: 0.009, chamferRadius: 0.008)
        body.firstMaterial = material(PlanColors.phone)
        let bodyNode = SCNNode(geometry: body)
        node.addChildNode(bodyNode)
        bodyNode.addChildNode(edgesOfBox(size: SCNVector3(0.075, 0.155, 0.009), color: PlanColors.signal))

        // View cone: the 35 mm equivalent frame (36 x 24 mm), portrait, out to the subject.
        let reach = min(max(length(vec(camera.position)), 0.3), 1.6)
        let lens = Float(max(lensMM, 10))
        let halfW = reach * (12 / lens)
        let halfH = reach * (18 / lens)
        let apex = SCNVector3(0, 0, -0.006)
        let base = [SCNVector3(-halfW, -halfH, -reach), SCNVector3(halfW, -halfH, -reach),
                    SCNVector3(halfW, halfH, -reach), SCNVector3(-halfW, halfH, -reach)]
        let cone = SCNNode()
        cone.name = NodeName.viewCone
        cone.addChildNode(pyramidNode(apex: apex, base: base, color: PlanColors.coneFill))
        let edges = [apex, base[0], apex, base[1], apex, base[2], apex, base[3],
                     base[0], base[1], base[1], base[2], base[2], base[3], base[3], base[0]]
        cone.addChildNode(lineNode(edges, color: PlanColors.signal))
        node.addChildNode(cone)
        return node
    }

    static func apply(pose: CameraSpec, to node: SCNNode) {
        node.position = vec(pose.position)
        node.eulerAngles = SCNVector3(Float(pose.tiltDeg * .pi / 180), 0, 0)
    }

    /// The phone's pose at `t` (0 to 1) along the move (P3-06). Straight interpolation
    /// between the start and end poses; an orbit is drawn as its chord.
    static func pose(along plan: ShotPlan, at t: Double) -> CameraSpec {
        let t = min(max(t, 0), 1)
        let eased = t * t * (3 - 2 * t)
        let a = plan.camera, b = plan.move.end
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * eased }
        return CameraSpec(position: Vec3(x: mix(a.position.x, b.position.x),
                                         y: mix(a.position.y, b.position.y),
                                         z: mix(a.position.z, b.position.z)),
                          tiltDeg: mix(a.tiltDeg, b.tiltDeg))
    }

    /// Signal path from the start to the end pose, with an arrowhead, on the Move tab.
    static func movePathNode(for plan: ShotPlan) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.movePath
        let start = vec(plan.camera.position), end = vec(plan.move.end.position)
        let span = end + start * -1
        let distance = length(span)
        guard distance > 0.01 else { return node }
        node.addChildNode(lineNode([start, end], color: PlanColors.signal))
        let head = SCNCone(topRadius: 0, bottomRadius: 0.03, height: 0.07)
        head.firstMaterial = glowMaterial(PlanColors.signal)
        let headNode = SCNNode(geometry: head)
        headNode.position = end
        // SCNCone points along +y; turn +y onto the move direction.
        let dir = normalized(span)
        let axis = cross(SCNVector3(0, 1, 0), dir)
        let angle = acos(min(max(dir.y, -1), 1))
        if length(axis) > 0.0001 {
            headNode.rotation = SCNVector4(axis.x, axis.y, axis.z, angle)
        } else if dir.y < 0 {
            headNode.rotation = SCNVector4(1, 0, 0, Float.pi)
        }
        node.addChildNode(headNode)
        return node
    }

    // MARK: Markers (P3-03)

    /// Numbered Signal circles that always face the camera and draw on top.
    /// `scale` is the camera's orthographic scale, so markers keep their on-screen size.
    static func markersNode(_ markers: [PlanMarker], scale: Double) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.markers
        let side = CGFloat(scale * 0.24)
        var placed: [SCNVector3] = []
        for marker in markers {
            let plane = SCNPlane(width: side, height: side)
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            mat.diffuse.contents = markerImage(marker.number)
            mat.readsFromDepthBuffer = false
            mat.writesToDepthBuffer = false
            mat.isDoubleSided = true
            plane.firstMaterial = mat
            let child = SCNNode(geometry: plane)
            // Two rows can point at the same spot (both "on the table"): nudge the later
            // marker sideways so both numbers stay readable.
            var position = vec(marker.position) + SCNVector3(0, Float(side) * 0.6, 0)
            while placed.contains(where: { length($0 + position * -1) < Float(side) * 0.9 }) {
                position = position + SCNVector3(Float(side) * 1.05, 0, 0)
            }
            placed.append(position)
            child.position = position
            child.constraints = [SCNBillboardConstraint()]
            child.renderingOrder = 100
            node.addChildNode(child)
        }
        return node
    }

    private static func markerImage(_ number: Int) -> UIImage {
        let size = CGSize(width: 64, height: 64)
        return UIGraphicsImageRenderer(size: size).image { _ in
            PlanColors.signal.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)).fill()
            let font = UIFont(name: "Inter-Bold", size: 30) ?? .systemFont(ofSize: 30, weight: .bold)
            let text = "\(number)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: PlanColors.light]
            let textSize = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2),
                      withAttributes: attributes)
        }
    }

    // MARK: Geometry helpers

    private static let boxEdges = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4),
                                   (0, 4), (1, 5), (2, 6), (3, 7)]

    private static func lineNode(_ points: [SCNVector3], color: UIColor) -> SCNNode {
        guard !points.isEmpty else { return SCNNode() }
        let source = SCNGeometrySource(vertices: points)
        let indices = (0..<Int32(points.count)).map { $0 }
        let element = SCNGeometryElement(indices: indices, primitiveType: .line)
        let geometry = SCNGeometry(sources: [source], elements: [element])
        geometry.firstMaterial = glowMaterial(color)
        return SCNNode(geometry: geometry)
    }

    private static func edgesOfBox(size: SCNVector3, color: UIColor) -> SCNNode {
        let (x, y, z) = (size.x / 2, size.y / 2, size.z / 2)
        let c = [SCNVector3(-x, -y, -z), SCNVector3(x, -y, -z), SCNVector3(x, -y, z), SCNVector3(-x, -y, z),
                 SCNVector3(-x, y, -z), SCNVector3(x, y, -z), SCNVector3(x, y, z), SCNVector3(-x, y, z)]
        return lineNode(boxEdges.flatMap { [c[$0.0], c[$0.1]] }, color: color)
    }

    private static func pyramidNode(apex: SCNVector3, base: [SCNVector3], color: UIColor) -> SCNNode {
        let vertices = [apex] + base
        let indices: [Int32] = [0, 1, 2, 0, 2, 3, 0, 3, 4, 0, 4, 1]
        return filledNode(vertices: vertices, indices: indices, color: color)
    }

    /// Four side faces between two quads (a light shaft).
    private static func shaftNode(near: [SCNVector3], far: [SCNVector3], fill: UIColor) -> SCNNode {
        let vertices = near + far
        var indices: [Int32] = []
        for i in 0..<4 {
            let a = Int32(i), b = Int32((i + 1) % 4)
            indices += [a, b, b + 4, a, b + 4, a + 4]
        }
        return filledNode(vertices: vertices, indices: indices, color: fill)
    }

    private static func filledNode(vertices: [SCNVector3], indices: [Int32], color: UIColor) -> SCNNode {
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let mat = glowMaterial(color)
        mat.isDoubleSided = true
        mat.writesToDepthBuffer = false
        geometry.firstMaterial = mat
        return SCNNode(geometry: geometry)
    }

    private static func material(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = color
        return m
    }

    /// Unlit, for lines, glows and transparent shapes.
    private static func glowMaterial(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.blendMode = .alpha
        return m
    }

    static func vec(_ v: Vec3) -> SCNVector3 { SCNVector3(Float(v.x), Float(v.y), Float(v.z)) }
    static func length(_ v: SCNVector3) -> Float { (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot() }
    private static func distance(_ a: SCNVector3, _ b: SCNVector3) -> Float { length(a + b * -1) }
    private static func normalized(_ v: SCNVector3) -> SCNVector3 {
        let l = length(v)
        return l > 0 ? SCNVector3(v.x / l, v.y / l, v.z / l) : v
    }
    private static func cross(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
        SCNVector3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
}

fileprivate func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
fileprivate func * (a: SCNVector3, s: Float) -> SCNVector3 { SCNVector3(a.x * s, a.y * s, a.z * s) }

/// Plan scene colors, all derived from DS tokens. Tokens.swift has no 3D colors; the
/// opacities are read off the Figma illustration in 53:302. Daylight and sun use Paper
/// and Signal Soft (the warm cream), since DS has no daylight color.
enum PlanColors {
    static let signal = UIColor(DS.Palette.signal)
    static let coneFill = UIColor(DS.Palette.signal).withAlphaComponent(0.28)
    static let grid = UIColor(DS.Palette.paper).withAlphaComponent(0.10)
    static let outline = UIColor(DS.Palette.paper).withAlphaComponent(0.38)
    static let table = UIColor(DS.Palette.graphite)
    static let prop = UIColor(DS.Palette.mute)
    static let person = UIColor(DS.Palette.graphite)
    static let phone = UIColor(DS.Palette.ink)
    static let light = UIColor(DS.Palette.paper)
    static let lightHalo = UIColor(DS.Palette.paper).withAlphaComponent(0.16)
    static let beam = UIColor(DS.Palette.paper).withAlphaComponent(0.07)
    static let daylightLine = UIColor(DS.Palette.signalSoft).withAlphaComponent(0.85)
    static let daylightPane = UIColor(DS.Palette.signalSoft).withAlphaComponent(0.16)
    static let daylightShaft = UIColor(DS.Palette.signalSoft).withAlphaComponent(0.12)
    static let daylightRay = UIColor(DS.Palette.signalSoft).withAlphaComponent(0.35)
    static let sun = UIColor(DS.Palette.signalSoft)
    static let sunHalo = UIColor(DS.Palette.signalSoft).withAlphaComponent(0.30)
    static let sunHaloOuter = UIColor(DS.Palette.signalSoft).withAlphaComponent(0.12)
    static let sunRay = UIColor(DS.Palette.signalSoft).withAlphaComponent(0.30)
}
