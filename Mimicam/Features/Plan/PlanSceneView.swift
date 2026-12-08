// Owner: P3. Task card: Docs/tasks/P3-01.md
// Figma: Plan · Scene (53:302), the dark 3D card.
// Drag to orbit (turntable around the table), pinch to zoom.

import SceneKit
import SwiftUI

struct PlanSceneView: View {
    let plan: ShotPlan
    let room: RoomScan?

    var body: some View {
        PlanSceneRepresentable(plan: plan, room: room)
            .background(DS.Palette.night)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
    }
}

private struct PlanSceneRepresentable: UIViewRepresentable {
    let plan: ShotPlan
    let room: RoomScan?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        // Keep the orbit above the floor: from level to straight down.
        view.defaultCameraController.minimumVerticalAngle = 5
        view.defaultCameraController.maximumVerticalAngle = 89
        load(into: view, context: context)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        // Rebuild only when the plan or the room really changed (gear check,
        // long-press remove), so an orbit in progress is not reset on every redraw.
        if context.coordinator.plan != plan || context.coordinator.room != room {
            load(into: view, context: context)
        }
    }

    private func load(into view: SCNView, context: Context) {
        let scene = PlanSceneBuilder.makeScene(plan: plan, room: room)
        let space = PlanSceneBuilder.space(for: plan, room: room)
        let cameraNode = PlanSceneBuilder.makeCameraNode(for: space)
        scene.rootNode.addChildNode(cameraNode)
        view.scene = scene
        view.pointOfView = cameraNode
        // Orbit around the table center, not the room's bounding box center.
        view.defaultCameraController.target = SCNVector3(0, space.floorY * 0.4, 0)
        context.coordinator.plan = plan
        context.coordinator.room = room
    }

    final class Coordinator {
        var plan: ShotPlan?
        var room: RoomScan?
    }
}

#Preview("Candle · scanned room") {
    PlanSceneView(plan: MockData.analysis.shots.first!.plan, room: MockData.room)
        .frame(height: 220)
        .padding(DS.Spacing.screen)
}

#Preview("Before scan") {
    PlanSceneView(plan: MockData.analysis.shots.first!.plan, room: nil)
        .frame(height: 220)
        .padding(DS.Spacing.screen)
}

#Preview("Outdoors") {
    PlanSceneView(plan: MockData.analysis.shots.first!.plan,
                  room: RoomScan(size: Vec3(x: 20, y: 10, z: 20), windows: [], walls: [], table: nil))
        .frame(height: 220)
        .padding(DS.Spacing.screen)
}
