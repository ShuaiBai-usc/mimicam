// Owner: P2. Task card: Docs/tasks/P2-04.md
// Figma: Project · shots (52:110)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct ShotListView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Project · shots", task: "P2-04", figmaFrame: "Project · shots (52:110)")
    }
}

#Preview {
    ShotListView()
        .environment(\.services, .mock)
}
