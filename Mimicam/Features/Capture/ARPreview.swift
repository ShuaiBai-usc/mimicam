// Camera feed of an ARSession, behind the SwiftUI overlays. No 3D content.
// Owner: P4. Task cards: Docs/tasks/P4-02.md, P4-03.md

import ARKit
import SwiftUI

struct ARPreview: UIViewRepresentable {
    let session: ARSession

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.session = session
        view.automaticallyUpdatesLighting = false
        view.rendersCameraGrain = false
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
