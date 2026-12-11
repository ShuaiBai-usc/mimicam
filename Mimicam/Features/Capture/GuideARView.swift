// The AR guide drawn into the camera view: a ghost phone where the plan's camera
// is, its view frame, a pin down to the floor, and the camera move's path. During a
// rehearsal or a take the ghost travels the path at the plan's pace.
// Owner: P4. Redesign of the capture guide (see the P4 capture-guide plan).
//
// DESIGN-GAP: Figma 54:387 shows a 2D target ring. The ghost phone, its frame and
// the path replace it; colors and line weights follow the AR frames (Signal, white).

import ARKit
import Observation
import QuartzCore
import SceneKit
import SwiftUI

/// What the guide is doing, set by CaptureView, read on the render thread.
enum GuideMode: Equatable {
    /// Ghost waits at the start pose.
    case align
    /// Ghost plays the move, looping, from `start` (CACurrentMediaTime).
    case rehearse(start: TimeInterval)
    /// Ghost plays the move once at the take's pace.
    case record(start: TimeInterval)
}

/// Self-shoot mode: how the real person on screen compares with the AR stand-in.
struct PersonFit: Equatable {
    /// Vision found a person in the view.
    var detected: Bool
    /// Target center minus person center, as a fraction of the view's width. Positive:
    /// the person should move toward the screen's right, which is their own left.
    var dx: Float
    /// Person height over stand-in height on screen. Nil when either is cut off by the
    /// screen edge (a close shot), so size cannot be compared.
    var sizeRatio: Float?

    static let lateralTolerance: Float = 0.06
    static let sizeTolerance: Float = 0.12
}

/// Shared between SwiftUI (main) and the SceneKit render thread.
@Observable
final class GuideModel: @unchecked Sendable {
    // Outputs, set on main.
    /// The phone is inside tolerance of the ghost right now (no hold time).
    private(set) var isAligned = false
    /// Meters from the phone to the ghost.
    private(set) var distance: Float?
    /// 0 to 1: how close the phone's position and aim are to the ghost's (the Match %).
    private(set) var poseMatch: Double = 0
    /// Screen direction toward the ghost when it is off screen (radians, 0 = right, y down).
    private(set) var offscreenAngle: Double?
    /// The plan frame is known, so the ghost is drawn.
    private(set) var hasFrame = false
    /// Self-shoot mode: the real person against the stand-in, while people detection is on.
    private(set) var personFit: PersonFit?

    // Inputs, behind a lock for the render thread.
    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var _plan: ShotPlan?
    @ObservationIgnored private var _mode: GuideMode = .align
    @ObservationIgnored private var _frame: simd_float4x4?
    @ObservationIgnored private var _floor: Float = -0.75
    @ObservationIgnored private var _revision = 0
    @ObservationIgnored private var _scene: SceneLink?
    @ObservationIgnored private var _sceneRevision = 0
    @ObservationIgnored private var _zoom: Float = 1
    // Self-shoot mode.
    @ObservationIgnored private var _standInHeight: Float = 1.70
    @ObservationIgnored private var _showStandIn = false
    @ObservationIgnored private var _showGhost = true
    @ObservationIgnored private var _people: [CGRect]?
    /// User's hand correction of the plan frame (drag and twist on the camera view):
    /// a move along the floor in world meters (x, z) and a turn about the plan origin.
    @ObservationIgnored private var _nudge = SIMD2<Float>(0, 0)
    @ObservationIgnored private var _yaw: Float = 0

    /// Position and angle tolerances for "lined up". Task card P4-03 asked for 3 cm and 3°;
    /// loosened to 6 cm and 6° (roll 12°) after testing hand-held on device, where 3 cm / 3°
    /// rarely held for the 0.5 s lock.
    static let positionTolerance: Float = 0.06
    static let angleTolerance: Float = 6
    static let rollTolerance: Float = 12

    /// Match % from the pose error: about 95% at the lock tolerances (6 cm, 6°),
    /// about 37% at 30 cm or 25° off, near 0 a meter away.
    static func poseMatch(distance: Float, angle: Float) -> Double {
        let d = Double(distance) / 0.3
        let a = Double(angle) / 25
        return exp(-(d * d)) * exp(-(a * a))
    }

    func configure(plan: ShotPlan?) {
        lock.lock(); _plan = plan; _revision += 1; _nudge = .zero; _yaw = 0; lock.unlock()
    }

    // MARK: Hand correction
    // The frame from ARKit can land the ghost in a wall when the table is guessed
    // from planes. Dragging moves the whole set along the floor, twisting turns it
    // about the table, double-tap puts it back. Height and tilt guidance are not
    // affected: they measure from the table top, which a floor move does not change.

    func moveBy(_ delta: SIMD2<Float>) {
        lock.lock(); _nudge += delta; lock.unlock()
    }

    func turnBy(_ radians: Float) {
        lock.lock(); _yaw += radians; lock.unlock()
    }

    func resetAdjustment() {
        lock.lock(); _nudge = .zero; _yaw = 0; lock.unlock()
    }

    /// Height of the plan origin (table top) in the world, for turning a touch into a floor point.
    var originHeight: Float? {
        lock.lock(); defer { lock.unlock() }
        return _frame?.columns.3.y
    }

    func setMode(_ mode: GuideMode) {
        lock.lock(); _mode = mode; lock.unlock()
    }

    func setFrame(_ frame: simd_float4x4?, floor: Float) {
        lock.lock(); _frame = frame; _floor = floor; lock.unlock()
        if hasFrame != (frame != nil) { hasFrame = frame != nil }
    }

    /// Walls from the room scan, drawn once the session has found the scanned room.
    func setScene(_ scene: SceneLink?) {
        lock.lock(); defer { lock.unlock() }
        guard scene != _scene else { return }
        _scene = scene; _sceneRevision += 1
    }

    /// Digital zoom of the preview; the ghost's frame shrinks to match.
    func setZoom(_ zoom: Double) {
        lock.lock(); _zoom = Float(max(1, zoom)); lock.unlock()
    }

    // MARK: Self-shoot mode

    /// The user's height, for the stand-in.
    func setStandInHeight(_ meters: Double) {
        lock.lock(); _standInHeight = Float(min(2.2, max(1.0, meters))); _revision += 1; lock.unlock()
    }

    /// The stand-in shows while the user frames a self-shoot shot and hides once they
    /// step in; the ghost phone hides once the phone is on its stand.
    func setVisibility(standIn: Bool, ghost: Bool) {
        lock.lock(); _showStandIn = standIn; _showGhost = ghost; lock.unlock()
    }

    /// People from Vision (normalized, origin bottom left, captured image), or nil when
    /// detection is off.
    func setPeople(_ people: [CGRect]?) {
        lock.lock(); _people = people; lock.unlock()
        if people == nil, personFit != nil { personFit = nil }
    }

    fileprivate struct Snapshot {
        var plan: ShotPlan?
        var mode: GuideMode
        var frame: simd_float4x4?
        var floor: Float
        var revision: Int
        var scene: SceneLink?
        var sceneRevision: Int
        var zoom: Float
        var standInHeight: Float
        var showStandIn: Bool
        var showGhost: Bool
        var people: [CGRect]?
    }

    fileprivate func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        let adjusted = _frame.map { frame -> simd_float4x4 in
            var moved = frame * simd_float4x4(simd_quatf(angle: _yaw, axis: SIMD3(0, 1, 0)))
            moved.columns.3.x += _nudge.x
            moved.columns.3.z += _nudge.y
            return moved
        }
        return Snapshot(plan: _plan, mode: _mode, frame: adjusted, floor: _floor, revision: _revision,
                        scene: _scene, sceneRevision: _sceneRevision, zoom: _zoom,
                        standInHeight: _standInHeight, showStandIn: _showStandIn, showGhost: _showGhost,
                        people: _people)
    }

    fileprivate func publish(aligned: Bool, distance: Float?, offscreen: Double?, match: Double,
                             personFit: PersonFit? = nil) {
        DispatchQueue.main.async {
            if self.isAligned != aligned { self.isAligned = aligned }
            self.distance = distance
            self.poseMatch = match
            self.offscreenAngle = offscreen
            if self.personFit != personFit { self.personFit = personFit }
        }
    }

    /// Progress along the move for a mode at time `now`.
    static func progress(_ mode: GuideMode, plan: ShotPlan, now: TimeInterval) -> Double {
        let duration = max(1, plan.move.duration)
        switch mode {
        case .align:
            return 0
        case .rehearse(let start):
            // Move, hold the end for half a second, jump back.
            let cycle = duration + 0.5
            return min(1, (now - start).truncatingRemainder(dividingBy: cycle) / duration)
        case .record(let start):
            return min(1, max(0, (now - start) / duration))
        }
    }
}

struct GuideARView: UIViewRepresentable {
    let session: ARSession
    let model: GuideModel

    func makeCoordinator() -> GuideRenderer { GuideRenderer(model: model) }

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.session = session
        view.automaticallyUpdatesLighting = false
        view.rendersCameraGrain = false
        view.delegate = context.coordinator
        view.scene.rootNode.addChildNode(context.coordinator.planRoot)

        // Hand correction: one finger drags the set along the floor, two fingers turn it,
        // double-tap resets. DESIGN-GAP: Figma has no gesture for the AR guide.
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(GuideRenderer.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        let turn = UIRotationGestureRecognizer(target: context.coordinator, action: #selector(GuideRenderer.handleTurn(_:)))
        let reset = UITapGestureRecognizer(target: context.coordinator, action: #selector(GuideRenderer.handleReset(_:)))
        reset.numberOfTapsRequired = 2
        for recognizer in [pan, turn, reset] as [UIGestureRecognizer] {
            recognizer.delegate = context.coordinator
            view.addGestureRecognizer(recognizer)
        }
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}

/// Builds and moves the SceneKit nodes. Runs on SceneKit's render thread.
final class GuideRenderer: NSObject, ARSCNViewDelegate, UIGestureRecognizerDelegate, @unchecked Sendable {
    let planRoot = SCNNode()
    private let model: GuideModel
    private let ghost = SCNNode()
    private let viewFrame = SCNNode()
    private let pin = SCNNode()
    private let pinLine = SCNNode(geometry: SCNCylinder(radius: 0.002, height: 1))
    private let pinRing = SCNNode(geometry: SCNTorus(ringRadius: 0.08, pipeRadius: 0.004))
    private let signal = UIColor(DS.Palette.signal)
    private let white = UIColor(DS.Palette.paper).withAlphaComponent(0.9)
    private let path = SCNNode()
    private let walls = SCNNode()
    // Self-shoot mode: the stand-in and the main person's feet in plan coordinates.
    private let standIns = SCNNode()
    private var mainPerson: SIMD3<Float>?
    private var builtHeight: Float = 0
    private var builtRevision = -1
    private var builtSceneRevision = -1
    private var frameSize: CGSize = .zero
    private var frameZoom: Float = 1
    private var lastPublish: TimeInterval = 0

    /// How far in front of the ghost its view frame floats, meters.
    private let frameDistance: Float = 0.6
    /// The frame is drawn a little inside the true view so it shows inside the screen edges.
    private let frameInset: Float = 0.9

    // MARK: Hand correction gestures (main thread)

    private var lastFloorPoint: SIMD2<Float>?

    @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view = gesture.view as? ARSCNView else { return }
        let point = floorPoint(in: view, at: gesture.location(in: view))
        switch gesture.state {
        case .began:
            lastFloorPoint = point
        case .changed:
            // Ignore jumps from touches near the horizon, where the floor point runs far away.
            if let point, let last = lastFloorPoint, simd_length(point - last) < 0.5 { model.moveBy(point - last) }
            lastFloorPoint = point ?? lastFloorPoint
        default:
            lastFloorPoint = nil
        }
    }

    @objc func handleTurn(_ gesture: UIRotationGestureRecognizer) {
        // Screen rotation is clockwise-positive; a turn about +y seen from above is counterclockwise.
        model.turnBy(-Float(gesture.rotation))
        gesture.rotation = 0
    }

    @objc func handleReset(_ gesture: UITapGestureRecognizer) {
        model.resetAdjustment()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    /// Where the touch's ray meets the horizontal plane through the table top, as world (x, z).
    private func floorPoint(in view: ARSCNView, at point: CGPoint) -> SIMD2<Float>? {
        guard let height = model.originHeight else { return nil }
        let near = view.unprojectPoint(SCNVector3(Float(point.x), Float(point.y), 0))
        let far = view.unprojectPoint(SCNVector3(Float(point.x), Float(point.y), 1))
        let dy = far.y - near.y
        guard abs(dy) > 1e-5 else { return nil }
        let t = (height - near.y) / dy
        guard t > 0, t.isFinite else { return nil }
        return SIMD2(near.x + (far.x - near.x) * t, near.z + (far.z - near.z) * t)
    }

    init(model: GuideModel) {
        self.model = model
        super.init()
        planRoot.addChildNode(walls)
        planRoot.addChildNode(standIns)
        planRoot.addChildNode(path)
        planRoot.addChildNode(pin)
        planRoot.addChildNode(ghost)
        ghost.addChildNode(viewFrame)
        ghost.addChildNode(Self.phoneBody())
        pinLine.geometry?.materials = [Self.material(white.withAlphaComponent(0.7))]
        pinRing.geometry?.materials = [Self.material(signal)]
        pin.addChildNode(pinLine)
        pin.addChildNode(pinRing)
        planRoot.isHidden = true
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard let view = renderer as? ARSCNView else { return }
        let state = model.snapshot()
        guard let plan = state.plan, let frame = state.frame, let camera = view.pointOfView else {
            planRoot.isHidden = true
            model.publish(aligned: false, distance: nil, offscreen: nil, match: 0)
            return
        }
        planRoot.isHidden = false
        planRoot.simdTransform = frame
        if builtRevision != state.revision {
            builtRevision = state.revision
            rebuildPath(plan)
            rebuildStandIns(plan, floor: state.floor, height: state.standInHeight)
        } else if let first = standIns.childNodes.first, abs(first.simdPosition.y - state.floor) > 0.001 {
            rebuildStandIns(plan, floor: state.floor, height: state.standInHeight)
        }
        standIns.isHidden = !state.showStandIn
        ghost.isHidden = !state.showGhost
        path.isHidden = !state.showGhost
        if builtSceneRevision != state.sceneRevision {
            builtSceneRevision = state.sceneRevision
            rebuildWalls(state.scene)
        }
        rebuildFrameIfNeeded(camera, zoom: state.zoom)

        let now = CACurrentMediaTime()
        let target = ShotPath.pose(plan, at: GuideModel.progress(state.mode, plan: plan, now: now))
        ghost.simdTransform = target.transform
        updatePin(target, floor: state.floor)

        // Compare the phone with the ghost.
        let goal = frame * target.transform
        let me = camera.simdWorldTransform
        let position = SIMD3(me.columns.3.x, me.columns.3.y, me.columns.3.z)
        let goalPosition = SIMD3(goal.columns.3.x, goal.columns.3.y, goal.columns.3.z)
        let distance = simd_distance(position, goalPosition)
        let forwardError = Self.angle(-SIMD3(me.columns.2.x, me.columns.2.y, me.columns.2.z),
                                      -SIMD3(goal.columns.2.x, goal.columns.2.y, goal.columns.2.z))
        let rollError = Self.angle(SIMD3(me.columns.1.x, me.columns.1.y, me.columns.1.z),
                                   SIMD3(goal.columns.1.x, goal.columns.1.y, goal.columns.1.z))
        let isRecording: Bool
        if case .record = state.mode { isRecording = true } else { isRecording = false }
        // During a take the ghost moves, so allow a little more slack.
        let slack: Float = isRecording ? 5.0 / 3.0 : 1
        let aligned = distance < GuideModel.positionTolerance * slack
            && forwardError < GuideModel.angleTolerance * slack
            && rollError < GuideModel.rollTolerance
        setColor(aligned ? signal : white)
        // The pin helps find the spot from across the room; up close it is clutter.
        pin.isHidden = !state.showGhost || distance < 0.3 || target.position.y - state.floor < 0.05

        guard now - lastPublish > 0.05 else { return }
        lastPublish = now
        model.publish(aligned: aligned, distance: distance,
                      offscreen: Self.offscreenAngle(of: goalPosition, in: view, zoom: state.zoom),
                      match: GuideModel.poseMatch(distance: distance, angle: forwardError),
                      personFit: personFit(state, frame: frame, view: view))
    }

    // MARK: Self-shoot stand-in

    /// A see-through figure the user's height at each person in the plan, on the floor,
    /// shaped like the plan view's grey figure (capsule body, round head), with a ring
    /// marking the spot to step onto.
    private func rebuildStandIns(_ plan: ShotPlan, floor: Float, height: Float) {
        standIns.childNodes.forEach { $0.removeFromParentNode() }
        builtHeight = height
        let people = plan.subjects.filter { $0.kind == .person }
        mainPerson = people.first.map { SIMD3(Float($0.position.x), floor, Float($0.position.z)) }
        // The plan view's figure is 1.54 m tall; scale it to the user.
        let scale = height / 1.54
        for person in people {
            let node = SCNNode()
            node.simdPosition = SIMD3(Float(person.position.x), floor, Float(person.position.z))
            node.simdScale = SIMD3(repeating: scale)
            let color = white.withAlphaComponent(0.35)
            let body = SCNNode(geometry: SCNCapsule(capRadius: 0.16, height: 1.25))
            body.geometry?.materials = [Self.material(color)]
            body.position = SCNVector3(0, 0.625, 0)
            let head = SCNNode(geometry: SCNSphere(radius: 0.12))
            head.geometry?.materials = [Self.material(color)]
            head.position = SCNVector3(0, 1.42, 0)
            let ring = SCNNode(geometry: SCNTorus(ringRadius: 0.25, pipeRadius: 0.006))
            ring.geometry?.materials = [Self.material(signal)]
            node.addChildNode(body)
            node.addChildNode(head)
            node.addChildNode(ring)
            standIns.addChildNode(node)
        }
    }

    /// Compares the biggest person Vision found with the stand-in's box on screen.
    private func personFit(_ state: GuideModel.Snapshot, frame planFrame: simd_float4x4,
                           view: ARSCNView) -> PersonFit? {
        guard let people = state.people, let feet = mainPerson,
              let arFrame = view.session.currentFrame else { return nil }
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        // The stand-in's box (shoulder width, a little depth, full height) on screen,
        // as fractions of the view.
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity, minY = CGFloat.infinity, maxY = -CGFloat.infinity
        for x: Float in [-0.22, 0.22] {
            for z: Float in [-0.15, 0.15] {
                for y: Float in [0, builtHeight] {
                    let world = planFrame * SIMD4<Float>(feet.x + x, feet.y + y, feet.z + z, 1)
                    let p = view.projectPoint(SCNVector3(world.x, world.y, world.z))
                    guard p.z < 1 else { return nil }
                    minX = min(minX, CGFloat(p.x) / size.width); maxX = max(maxX, CGFloat(p.x) / size.width)
                    minY = min(minY, CGFloat(p.y) / size.height); maxY = max(maxY, CGFloat(p.y) / size.height)
                }
            }
        }
        let target = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        // Vision's rects: bottom-left origin in the captured image; flip to top-left,
        // then map into the view with the frame's display transform.
        let display = arFrame.displayTransform(for: .portrait, viewportSize: size)
        let found = people.map { r in
            CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height).applying(display)
        }
        guard let person = found.max(by: { $0.width * $0.height < $1.width * $1.height }) else {
            return PersonFit(detected: false, dx: 0, sizeRatio: nil)
        }
        let targetInView = target.minY > -0.02 && target.maxY < 1.02
        let personInView = person.minY > 0.01 && person.maxY < 0.99
        let ratio: Float? = targetInView && personInView && target.height > 0.05
            ? Float(person.height / target.height) : nil
        return PersonFit(detected: true, dx: Float(target.midX - person.midX), sizeRatio: ratio)
    }

    // MARK: Nodes

    private static func phoneBody() -> SCNNode {
        let plane = SCNPlane(width: 0.075, height: 0.155)
        plane.cornerRadius = 0.012
        let material = SCNMaterial()
        material.diffuse.contents = UIColor(DS.Palette.signal).withAlphaComponent(0.45)
        material.isDoubleSided = true
        material.lightingModel = .constant
        plane.materials = [material]
        return SCNNode(geometry: plane)
    }

    /// The view frame and the four lines from the ghost to its corners.
    private func rebuildFrameIfNeeded(_ camera: SCNNode, zoom: Float) {
        guard let projection = camera.camera?.projectionTransform else { return }
        let m = simd_float4x4(projection)
        let tanHalfWidth = 1 / m.columns.0.x, tanHalfHeight = 1 / m.columns.1.y
        let size = CGSize(width: CGFloat(tanHalfWidth), height: CGFloat(tanHalfHeight))
        guard abs(size.width - frameSize.width) > 0.01 || abs(size.height - frameSize.height) > 0.01
                || abs(zoom - frameZoom) > 0.01 else { return }
        frameSize = size
        frameZoom = zoom
        viewFrame.childNodes.forEach { $0.removeFromParentNode() }
        // Zoomed in, the visible view is narrower by the zoom factor.
        let w = frameDistance * tanHalfWidth * frameInset / zoom, h = frameDistance * tanHalfHeight * frameInset / zoom
        let corners = [SIMD3(-w, -h, -frameDistance), SIMD3(w, -h, -frameDistance),
                       SIMD3(w, h, -frameDistance), SIMD3(-w, h, -frameDistance)]
        for i in 0..<4 {
            viewFrame.addChildNode(Self.tube(from: corners[i], to: corners[(i + 1) % 4], radius: 0.004))
            viewFrame.addChildNode(Self.tube(from: .zero, to: corners[i], radius: 0.0015))
        }
    }

    private func rebuildPath(_ plan: ShotPlan) {
        path.childNodes.forEach { $0.removeFromParentNode() }
        guard ShotPath.isMoving(plan) else { return }
        let points = ShotPath.samples(plan, count: 30).map(\.position)
        for (i, p) in points.enumerated() where i % 2 == 0 {
            let dot = SCNNode(geometry: SCNSphere(radius: 0.007))
            dot.geometry?.materials = [Self.material(signal)]
            dot.simdPosition = p
            path.addChildNode(dot)
        }
        // A faint ghost at the end of the move.
        let end = Self.phoneBody()
        end.opacity = 0.5
        end.simdTransform = ShotPath.pose(plan, at: 1).transform
        path.addChildNode(end)
    }

    /// The scanned walls as faint panels with a line along the floor.
    private func rebuildWalls(_ scene: SceneLink?) {
        walls.childNodes.forEach { $0.removeFromParentNode() }
        guard let scene else { return }
        for wall in scene.walls {
            let along = wall.b - wall.a
            let length = simd_length(along)
            guard length > 0.05 else { continue }
            let panel = SCNPlane(width: CGFloat(length), height: CGFloat(wall.height))
            let material = Self.material(white.withAlphaComponent(0.08))
            material.isDoubleSided = true
            material.writesToDepthBuffer = false
            panel.materials = [material]
            let node = SCNNode(geometry: panel)
            let mid = (wall.a + wall.b) / 2
            node.simdPosition = SIMD3(mid.x, scene.floorY + wall.height / 2, mid.y)
            // SCNPlane lies along x; turn x onto the wall (y-rotation maps x to (cos, 0, -sin)).
            node.simdOrientation = simd_quatf(angle: atan2(-along.y, along.x), axis: SIMD3(0, 1, 0))
            walls.addChildNode(node)
            let a3 = SIMD3(wall.a.x, scene.floorY, wall.a.y), b3 = SIMD3(wall.b.x, scene.floorY, wall.b.y)
            walls.addChildNode(Self.tube(from: a3, to: b3, radius: 0.004, color: white.withAlphaComponent(0.5)))
        }
    }

    /// A line straight down from the ghost and a ring where it meets the floor.
    private func updatePin(_ pose: GuidePose, floor: Float) {
        let top = pose.position
        let bottom = SIMD3(top.x, floor, top.z)
        let length = max(0.001, top.y - floor)
        pinLine.simdPosition = (top + bottom) / 2
        pinLine.simdScale = SIMD3(1, length, 1)
        pinRing.simdPosition = bottom
    }

    private func setColor(_ color: UIColor) {
        for node in viewFrame.childNodes {
            node.geometry?.firstMaterial?.diffuse.contents = color
        }
    }

    private static func tube(from a: SIMD3<Float>, to b: SIMD3<Float>, radius: CGFloat,
                             color: UIColor = .white) -> SCNNode {
        let length = simd_distance(a, b)
        let node = SCNNode(geometry: SCNCylinder(radius: radius, height: CGFloat(length)))
        node.geometry?.materials = [material(color)]
        node.simdPosition = (a + b) / 2
        if length > 0.0001 {
            let direction = simd_normalize(b - a)
            node.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: direction)
        }
        return node
    }

    private static func material(_ color: UIColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = .constant
        return material
    }

    // MARK: Math

    private static func angle(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let c = simd_dot(simd_normalize(a), simd_normalize(b))
        return acos(min(1, max(-1, c))) * 180 / .pi
    }

    /// Nil when the point is on screen; otherwise the screen direction to it.
    private static func offscreenAngle(of point: SIMD3<Float>, in view: ARSCNView, zoom: Float) -> Double? {
        let projected = view.projectPoint(SCNVector3(point.x, point.y, point.z))
        let size = view.bounds.size
        guard size.width > 0 else { return nil }
        let behind = projected.z > 1
        let x = CGFloat(projected.x), y = CGFloat(projected.y)
        // Zoomed in, only the middle 1/zoom of the view is on screen.
        let halfW = size.width / (2 * CGFloat(zoom)), halfH = size.height / (2 * CGFloat(zoom))
        if !behind, abs(x - size.width / 2) <= halfW, abs(y - size.height / 2) <= halfH { return nil }
        var dx = x - size.width / 2, dy = y - size.height / 2
        if behind { dx = -dx; dy = -dy }
        return atan2(Double(dy), Double(dx))
    }
}

/// One-line hint shown for a few seconds when the guide first appears, so the drag is
/// discoverable. DESIGN-GAP: not in Figma.
struct GuideAdjustHint: View {
    let visible: Bool
    @State private var shown = false

    var body: some View {
        Text("Drag to move the guide · Twist to turn · Double-tap to reset")
            .font(DS.Typography.detail)
            .foregroundStyle(DS.Palette.paper)
            .multilineTextAlignment(.center)
            .padding(.horizontal, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.s)
            .background(DS.Palette.scrimSoft, in: Capsule())
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(false)
            .padding(.horizontal, DS.Spacing.screen)
            .task(id: visible) {
                guard visible else { return }
                withAnimation(.smooth(duration: 0.35)) { shown = true }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                withAnimation(.smooth(duration: 0.35)) { shown = false }
            }
    }
}
