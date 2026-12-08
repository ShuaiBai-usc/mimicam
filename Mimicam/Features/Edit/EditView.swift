// Owner: P5. Task card: Docs/tasks/P5-05.md
// Figma: 03 Mimic & edit (54:386)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct EditView: View {
    let projectID: UUID

    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Build my version", task: "P5-05", figmaFrame: "03 Mimic & edit (54:386)")
    }
}

#Preview {
    EditView(projectID: UUID())
        .environment(\.services, .mock)
}
