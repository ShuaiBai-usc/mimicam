// Owner: P3. Task card: Docs/tasks/P3-01.md
// Figma: Plan · Scene (53:302). The 3D plan in Figma is an illustration:
// the look (dark card, faint grid, white outlines, Signal view cone) comes from
// Figma, the geometry comes only from the plan data.
//
// Coordinates follow Docs/contract.md and map 1:1 onto SceneKit:
// meters, origin at the center of the table top, x right, y up, z toward the camera.

import SceneKit
import SwiftUI
import UIKit

/// Builds an SCNScene from a ShotPlan and an optional RoomScan.
/// Pure geometry, no UI state, so P3-02 (views), P3-05 (long-press) and
/// P3-06 (move playback) can reuse the node names below.
enum PlanSceneBuilder {

    // MARK: Node names used by later tasks

    enum NodeName {
        static let phone = "plan.phone"
        static let viewCone = "plan.viewCone"
        static let table = "plan.table"
        static let room = "plan.room"
        static let floorGrid = "plan.floorGrid"
        /// Subjects are named "plan.subject.<uuid>", lights "plan.light.<uuid>".
        static func subject(_ id: UUID) -> String { "plan.subject.\(id.uuidString)" }
        static func light(_ id: UUID) -> String { "plan.light.\(id.uuidString)" }
        static let subjectPrefix = "plan.subject."
        static let lightPrefix = "plan.light."
    }

    // MARK: Layout of the space

    /// The box the plan is drawn in, worked out from the scan when there is one.
    struct Space {
        var minX: Float, maxX: Float
        var minZ: Float, maxZ: Float
        var floorY: Float
        var ceilingY: Float
        /// Center, size of the table top. Nil: no table found (or outdoors).
        var table: (center: SCNVector3, size: SCNVector3)?
        /// No walls to draw: outdoors (P4-07 hands over a 20 x 10 x 20 m scan
        /// with no walls, windows or table).
        var isOpen: Bool

        var center: SCNVector3 {
            SCNVector3((minX + maxX) / 2, (floorY + ceilingY) / 2, (minZ + maxZ) / 2)
        }
        var extent: Float { max(maxX - minX, maxZ - minZ, ceilingY - floorY) }
    }

    /// Contract: "The floor is at y = -(table height), about -0.75."
    static let defaultFloorY: Float = -0.75
    /// Used before a scan exists: a room just big enough for the plan.
    static let defaultTable = (center: SCNVector3(0, -0.015, 0), size: SCNVector3(1.2, 0.03, 0.7))

    static func space(for plan: ShotPlan, room: RoomScan?) -> Space {
        // Outdoors (P4-07): no walls, no windows, no table. There is no flag in the
        // contract for this, so it is inferred. Open space is drawn as a ground grid
        // around the plan, not as a 20 m box.
        if let room, room.walls.isEmpty, room.windows.isEmpty, room.table == nil {
            let reach = max(planReach(plan) + 0.6, 1.8)
            return Space(minX: -reach, maxX: reach, minZ: -reach, maxZ: reach,
                         floorY: defaultFloorY, ceilingY: defaultFloorY + 2.2,
                         table: nil, isOpen: true)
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
            return Space(minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ,
                         floorY: minY, ceilingY: maxY,
                         table: room.table.map(tableBox), isOpen: false)
        }

        // A scan without walls (plane detection fallback), or no scan yet:
        // a room centered on the table, using the scan's size when there is one.
        let size = room?.size ?? Vec3(x: 3.6, y: 2.6, z: 4.2)
        let halfX = Float(size.x) / 2, halfZ = Float(size.z) / 2
        let table: (center: SCNVector3, size: SCNVector3)?
        if let room { table = room.table.map(tableBox) } else { table = defaultTable }
        return Space(minX: -halfX, maxX: halfX, minZ: -halfZ, maxZ: halfZ,
                     floorY: defaultFloorY, ceilingY: defaultFloorY + Float(size.y),
                     table: table, isOpen: false)
    }

    private static func tableBox(_ plane: Plane) -> (center: SCNVector3, size: SCNVector3) {
        let thickness = max(Float(plane.size.y), 0.03)
        // The table top sits at the plane's y; the slab hangs below it.
        return (SCNVector3(Float(plane.center.x), Float(plane.center.y) - thickness / 2, Float(plane.center.z)),
                SCNVector3(Float(plane.size.x), thickness, Float(plane.size.z)))
    }

    /// Farthest horizontal distance of anything in the plan from the origin.
    private static func planReach(_ plan: ShotPlan) -> Float {
        var points = plan.lights.map(\.position) + plan.subjects.map(\.position)
        points += [plan.camera.position, plan.move.end.position]
        return points.map { Float(max(abs($0.x), abs($0.z))) }.max() ?? 1
    }

    // MARK: Scene

    static func makeScene(plan: ShotPlan, room: RoomScan?) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        let space = space(for: plan, room: room)
        let root = scene.rootNode

        addSceneLights(to: root, space: space)
        root.addChildNode(floorGrid(space))
        if !space.isOpen { root.addChildNode(roomOutline(space)) }
        if let table = space.table { root.addChildNode(tableNode(table)) }
        for subject in plan.subjects { root.addChildNode(subjectNode(subject, floorY: space.floorY)) }
        for light in plan.lights { root.addChildNode(lightNode(light)) }
        root.addChildNode(phoneNode(camera: plan.camera, lensMM: plan.lensMM))
        return scene
    }

    /// Orthographic camera at the "Free" angle of Figma (three-quarter, from above,
    /// camera-right). P3-02 animates between presets from here.
    static func makeCameraNode(for space: Space) -> SCNNode {
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = Double(space.extent) * 0.62
        camera.zNear = 0.01
        camera.zFar = 100
        let node = SCNNode()
        node.name = "plan.camera"
        node.camera = camera
        let target = SCNVector3(0, space.floorY * 0.4, 0)
        let direction = normalized(SCNVector3(1.0, 0.9, 1.15))
        node.position = target + direction * 12
        node.look(at: target)
        return node
    }

    // MARK: Pieces

    private static func addSceneLights(to root: SCNNode, space: Space) {
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 650
        root.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 500
        sun.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 5, 0)
        root.addChildNode(sun)
    }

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

    /// The room as white edges only, like the Figma illustration (no filled walls,
    /// so the plan inside stays visible from every angle).
    private static func roomOutline(_ space: Space) -> SCNNode {
        let (x0, x1, z0, z1) = (space.minX, space.maxX, space.minZ, space.maxZ)
        let (y0, y1) = (space.floorY, space.ceilingY)
        let corners = [SCNVector3(x0, y0, z0), SCNVector3(x1, y0, z0), SCNVector3(x1, y0, z1), SCNVector3(x0, y0, z1),
                       SCNVector3(x0, y1, z0), SCNVector3(x1, y1, z0), SCNVector3(x1, y1, z1), SCNVector3(x0, y1, z1)]
        let edges = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4), (0, 4), (1, 5), (2, 6), (3, 7)]
        let node = lineNode(edges.flatMap { [corners[$0.0], corners[$0.1]] }, color: PlanColors.outline)
        node.name = NodeName.room
        return node
    }

    private static func tableNode(_ table: (center: SCNVector3, size: SCNVector3)) -> SCNNode {
        let box = SCNBox(width: CGFloat(table.size.x), height: CGFloat(table.size.y),
                         length: CGFloat(table.size.z), chamferRadius: 0.004)
        box.firstMaterial = material(PlanColors.table)
        let node = SCNNode(geometry: box)
        node.name = NodeName.table
        node.position = table.center
        node.addChildNode(edgesOfBox(size: table.size, color: PlanColors.outline))
        return node
    }

    private static func subjectNode(_ subject: Subject, floorY: Float) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.subject(subject.id)
        let p = subject.position
        switch subject.kind {
        case .person:
            // A standing figure on the floor at the subject's x/z, like the
            // grey figures in Figma. The plan's y is where the action is (hands).
            node.position = SCNVector3(Float(p.x), floorY, Float(p.z))
            let body = SCNCapsule(capRadius: 0.16, height: 1.25)
            body.firstMaterial = material(PlanColors.person)
            let bodyNode = SCNNode(geometry: body)
            bodyNode.position = SCNVector3(0, 0.625, 0)
            let head = SCNSphere(radius: 0.12)
            head.firstMaterial = material(PlanColors.person)
            let headNode = SCNNode(geometry: head)
            headNode.position = SCNVector3(0, 1.42, 0)
            node.addChildNode(bodyNode)
            node.addChildNode(headNode)
        case .prop:
            // The plan gives a point, not a size: a small block that rests on
            // the surface below its center.
            let side: Float = 0.12
            let box = SCNBox(width: CGFloat(side), height: CGFloat(side), length: CGFloat(side), chamferRadius: 0.012)
            box.firstMaterial = material(PlanColors.prop)
            let boxNode = SCNNode(geometry: box)
            node.position = SCNVector3(Float(p.x), Float(p.y), Float(p.z))
            node.addChildNode(boxNode)
            node.addChildNode(edgesOfBox(size: SCNVector3(side, side, side), color: PlanColors.outline))
        }
        return node
    }

    /// A light: a white glowing dot with a soft beam toward the subject at the origin.
    private static func lightNode(_ light: LightSpec) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.light(light.id)
        node.position = vec(light.position)

        let dot = SCNSphere(radius: 0.035)
        dot.firstMaterial = glowMaterial(PlanColors.light)
        node.addChildNode(SCNNode(geometry: dot))

        let halo = SCNSphere(radius: 0.085)
        halo.firstMaterial = glowMaterial(PlanColors.lightHalo)
        node.addChildNode(SCNNode(geometry: halo))

        // Beam toward the origin. The window is a light too (role .window or gear
        // .window): same look, its position is where the window is.
        let distance = length(node.position)
        if distance > 0.05 {
            // `look(at:)` takes world coordinates. The light node is not in the
            // scene yet, so its own transform is the world transform, and the
            // root it is added to has the identity transform: aiming at (0,0,0)
            // here aims at the table center.
            let aim = SCNNode()
            node.addChildNode(aim)
            aim.look(at: SCNVector3Zero)

            let beamLength = CGFloat(distance * 0.8)
            let spread = CGFloat(0.12 + 0.18 * min(max(light.intensity, 0), 1))
            let cone = SCNCone(topRadius: spread, bottomRadius: 0.02, height: beamLength)
            cone.radialSegmentCount = 32
            cone.firstMaterial = glowMaterial(PlanColors.beam)
            cone.firstMaterial?.isDoubleSided = true
            let beam = SCNNode(geometry: cone)
            // SCNCone runs along +y with its top at +y; turn it to run along -z
            // (the aim node's front), wide end away from the light.
            beam.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
            beam.position = SCNVector3(0, 0, -Float(beamLength) / 2)
            aim.addChildNode(beam)
        }
        return node
    }

    /// The phone at its start pose, with its view cone. Faces -z (toward the
    /// table) and tilts by `tiltDeg`, negative pointing down.
    static func phoneNode(camera: CameraSpec, lensMM: Int) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.phone
        node.position = vec(camera.position)
        node.eulerAngles = SCNVector3(Float(camera.tiltDeg * .pi / 180), 0, 0)

        // Portrait phone, back camera looking along -z.
        let body = SCNBox(width: 0.075, height: 0.155, length: 0.009, chamferRadius: 0.008)
        body.firstMaterial = material(PlanColors.phone)
        let bodyNode = SCNNode(geometry: body)
        node.addChildNode(bodyNode)
        bodyNode.addChildNode(edgesOfBox(size: SCNVector3(0.075, 0.155, 0.009), color: PlanColors.signal))

        // View cone: the 35 mm equivalent frame (36 x 24 mm), portrait, out to the
        // subject at the origin.
        let reach = min(max(length(vec(camera.position)), 0.3), 1.6)
        let lens = Float(max(lensMM, 10))
        let halfW = reach * (12 / lens)   // short side of the frame, 24 mm
        let halfH = reach * (18 / lens)   // long side, 36 mm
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

    // MARK: Geometry helpers

    private static func lineNode(_ points: [SCNVector3], color: UIColor) -> SCNNode {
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
        let edges = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4), (0, 4), (1, 5), (2, 6), (3, 7)]
        return lineNode(edges.flatMap { [c[$0.0], c[$0.1]] }, color: color)
    }

    private static func pyramidNode(apex: SCNVector3, base: [SCNVector3], color: UIColor) -> SCNNode {
        let vertices = [apex] + base
        let indices: [Int32] = [0, 1, 2, 0, 2, 3, 0, 3, 4, 0, 4, 1]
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
    private static func length(_ v: SCNVector3) -> Float { (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot() }
    private static func normalized(_ v: SCNVector3) -> SCNVector3 {
        let l = length(v)
        return l > 0 ? SCNVector3(v.x / l, v.y / l, v.z / l) : v
    }
}

private func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
private func * (a: SCNVector3, s: Float) -> SCNVector3 { SCNVector3(a.x * s, a.y * s, a.z * s) }

/// Plan scene colors, all derived from DS tokens (Tokens.swift has no 3D colors;
/// the opacities are read off the Figma illustration in 53:302).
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
}
