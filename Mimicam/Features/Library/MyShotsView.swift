// Owner: P1. Task card: Docs/tasks/P1-06.md
// Figma: 04 My shots & discover (55:478)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct MyShotsView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "My shots", task: "P1-06", figmaFrame: "04 My shots & discover (55:478)")
    }
}

#Preview {
    MyShotsView()
        .environment(\.services, .mock)
}
