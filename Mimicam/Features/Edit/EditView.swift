// Owner: P5. Task cards: Docs/tasks/P5-03.md (Project progress), P5-05 (Auto edit), P5-06 (export)
// Figma: Project progress (54:586), Auto edit (54:671)
//
// The route `.edit(projectID:)` opens Project progress; Build my version moves on
// to the auto edit in place. Keep the type name: the router uses it.

import SwiftUI

struct EditView: View {
    let projectID: UUID

    @State private var isEditing = false

    var body: some View {
        if isEditing {
            // TODO(P5-05): Auto edit (54:671) replaces this placeholder.
            PlaceholderScreen(title: "Build my version", task: "P5-05", figmaFrame: "Auto edit (54:671)")
                .toolbar(.visible, for: .navigationBar)
        } else {
            ProjectProgressView(projectID: projectID) { isEditing = true }
        }
    }
}

#Preview {
    let services = Services.mock
    let project = ProgressPreviewData.project
    Task { await services.store.save(project) }
    return NavigationStack { EditView(projectID: project.id) }
        .environment(AppRouter())
        .environment(\.services, services)
}
