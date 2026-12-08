// Owner: P3. Task cards: Docs/tasks/P3-01.md, P3-02.md, P3-05.md, P3-06.md
// Figma: Plan · Scene (53:302), Top view (185:2079), Tab × view (177:1512 …),
// Item selected (53:722), Move playing (74:1527 …).
// The SceneKit view inside the dark plan card. Free view: drag to orbit, pinch to zoom.
// Top, Front and Side are fixed views; switching animates the camera.

import SceneKit
import SwiftUI

struct PlanSceneView: View {
    let plan: ShotPlan
    let room: RoomScan?
    var preset: PlanViewPreset = .free
    var markers: [PlanMarker] = []
    var highlightedSubject: UUID? = nil
    var showsMovePath = false
    /// 0 to 1 while the move plays or is scrubbed; nil shows the start pose.
    var moveProgress: Double? = nil
    var onLongPressSubject: (UUID) -> Void = { _ in }

    var body: some View {
        PlanSceneRepresentable(plan: plan, room: room, preset: preset, markers: markers,
                               highlightedSubject: highlightedSubject, showsMovePath: showsMovePath,
                               moveProgress: moveProgress, onLongPressSubject: onLongPressSubject)
            .background(DS.Palette.night)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
    }
}

private struct PlanSceneRepresentable: UIViewRepresentable {
    let plan: ShotPlan
    let room: RoomScan?
    let preset: PlanViewPreset
    let markers: [PlanMarker]
    let highlightedSubject: UUID?
    let showsMovePath: Bool
    let moveProgress: Double?
    let onLongPressSubject: (UUID) -> Void

    /// Figma gives no duration for view changes; AGENTS.md default.
    private static let animation: TimeInterval = 0.35

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.defaultCameraController.minimumVerticalAngle = 5
        view.defaultCameraController.maximumVerticalAngle = 89
        let press = UILongPressGestureRecognizer(target: context.coordinator,
                                                 action: #selector(Coordinator.longPressed(_:)))
        view.addGestureRecognizer(press)
        context.coordinator.view = view
        context.coordinator.onLongPressSubject = onLongPressSubject
        rebuild(view, context.coordinator)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        c.onLongPressSubject = onLongPressSubject
        if c.plan != plan || c.room != room {
            rebuild(view, c)
            return
        }
        if c.preset != preset { move(view, c, to: preset, animated: true) }
        if c.markers != markers {
            c.markers = markers
            setMarkers(view, c)
        }
        if c.highlightedSubject != highlightedSubject { setHighlight(view, c) }
        if c.showsMovePath != showsMovePath { setMovePath(view, c) }
        if c.moveProgress != moveProgress { setPhonePose(view, c) }
    }

    // MARK: Building

    private func rebuild(_ view: SCNView, _ c: Coordinator) {
        let scene = PlanSceneBuilder.makeScene(plan: plan, room: room)
        let space = PlanSceneBuilder.space(for: plan, room: room)
        let cameraNode = PlanSceneBuilder.makeCameraNode(pose: PlanSceneBuilder.pose(for: preset, space: space))
        scene.rootNode.addChildNode(cameraNode)
        view.scene = scene
        view.pointOfView = cameraNode
        c.plan = plan
        c.room = room
        c.space = space
        c.cameraNode = cameraNode
        c.preset = preset
        c.markers = markers
        configureControl(view, c)
        setMarkers(view, c)
        setHighlight(view, c)
        setMovePath(view, c)
        setPhonePose(view, c)
    }

    /// Reads the coordinator, not this struct: it also runs when a camera animation
    /// ends, by which time the struct's values may be out of date.
    private func configureControl(_ view: SCNView, _ c: Coordinator) {
        guard let space = c.space else { return }
        // Only Free orbits; Top, Front and Side stay put like the Figma views.
        view.allowsCameraControl = c.preset == .free
        view.defaultCameraController.target = PlanSceneBuilder.pose(for: .free, space: space).target
    }

    /// P3-02: animate the camera to a view preset. Switching tabs does not call this.
    private func move(_ view: SCNView, _ c: Coordinator, to preset: PlanViewPreset, animated: Bool) {
        guard let space = c.space else { return }
        c.preset = preset
        let pose = PlanSceneBuilder.pose(for: preset, space: space)
        // The orbit gesture may have swapped in its own camera node: take it back.
        let camera = c.cameraNode ?? view.pointOfView
        if let camera, view.pointOfView !== camera {
            if let current = view.pointOfView { camera.transform = current.transform
                camera.camera?.orthographicScale = current.camera?.orthographicScale ?? pose.orthographicScale }
            view.pointOfView = camera
        }
        view.allowsCameraControl = false
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? Self.animation : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        SCNTransaction.completionBlock = { [weak view] in
            guard let view, c.preset == preset else { return }
            configureControl(view, c)
            setMarkers(view, c) // markers keep their on-screen size at the new zoom
        }
        camera?.transform = pose.transform
        camera?.camera?.orthographicScale = pose.orthographicScale
        SCNTransaction.commit()
    }

    private func setMarkers(_ view: SCNView, _ c: Coordinator) {
        let markers = c.markers
        guard let root = view.scene?.rootNode else { return }
        root.childNode(withName: PlanSceneBuilder.NodeName.markers, recursively: false)?.removeFromParentNode()
        guard !markers.isEmpty, let space = c.space else { return }
        let scale = view.pointOfView?.camera?.orthographicScale
            ?? PlanSceneBuilder.pose(for: c.preset ?? .free, space: space).orthographicScale
        root.addChildNode(PlanSceneBuilder.markersNode(markers, scale: scale))
    }

    private func setHighlight(_ view: SCNView, _ c: Coordinator) {
        c.highlightedSubject = highlightedSubject
        guard let root = view.scene?.rootNode else { return }
        root.childNode(withName: PlanSceneBuilder.NodeName.highlight, recursively: true)?.removeFromParentNode()
        guard let id = highlightedSubject,
              let node = root.childNode(withName: PlanSceneBuilder.NodeName.subject(id), recursively: false) else { return }
        node.addChildNode(PlanSceneBuilder.highlightNode(around: node))
    }

    private func setMovePath(_ view: SCNView, _ c: Coordinator) {
        c.showsMovePath = showsMovePath
        guard let root = view.scene?.rootNode else { return }
        root.childNode(withName: PlanSceneBuilder.NodeName.movePath, recursively: false)?.removeFromParentNode()
        if showsMovePath { root.addChildNode(PlanSceneBuilder.movePathNode(for: plan)) }
    }

    private func setPhonePose(_ view: SCNView, _ c: Coordinator) {
        c.moveProgress = moveProgress
        guard let phone = view.scene?.rootNode.childNode(withName: PlanSceneBuilder.NodeName.phone, recursively: false)
        else { return }
        PlanSceneBuilder.apply(pose: PlanSceneBuilder.pose(along: plan, at: moveProgress ?? 0), to: phone)
    }

    // MARK: Coordinator

    final class Coordinator: NSObject {
        weak var view: SCNView?
        var plan: ShotPlan?
        var room: RoomScan?
        var space: PlanSceneBuilder.Space?
        var cameraNode: SCNNode?
        var preset: PlanViewPreset?
        var markers: [PlanMarker] = []
        var highlightedSubject: UUID?
        var showsMovePath = false
        var moveProgress: Double?
        var onLongPressSubject: (UUID) -> Void = { _ in }

        /// P3-05: long-press a person or prop. Plan data decides what is removable.
        @objc func longPressed(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let view else { return }
            let point = gesture.location(in: view)
            let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue,
                                                     .ignoreHiddenNodes: true])
            for hit in hits {
                var node: SCNNode? = hit.node
                while let current = node {
                    if let name = current.name, name.hasPrefix(PlanSceneBuilder.NodeName.subjectPrefix),
                       let id = UUID(uuidString: String(name.dropFirst(PlanSceneBuilder.NodeName.subjectPrefix.count))) {
                        onLongPressSubject(id)
                        return
                    }
                    node = current.parent
                }
            }
        }
    }
}

#Preview("Candle · scanned room") {
    PlanSceneView(plan: MockData.analysis.shots[0].plan, room: MockData.room,
                  markers: [PlanMarker(number: 1, position: Vec3(x: 0, y: 0.05, z: 0))])
        .frame(height: 220)
        .padding(DS.Spacing.screen)
}

#Preview("Window as key light") {
    PlanSceneView(plan: PlanPreviewData.windowKey, room: MockData.room)
        .frame(height: 220)
        .padding(DS.Spacing.screen)
}

#Preview("Outdoors · sun as key") {
    PlanSceneView(plan: MockData.analysis.shots[0].plan,
                  room: RoomScan(size: Vec3(x: 20, y: 10, z: 20), windows: [], walls: [], table: nil))
        .frame(height: 220)
        .padding(DS.Spacing.screen)
}

#Preview("Top view") {
    PlanSceneView(plan: MockData.analysis.shots[0].plan, room: MockData.room, preset: .top)
        .frame(height: 220)
        .padding(DS.Spacing.screen)
}
