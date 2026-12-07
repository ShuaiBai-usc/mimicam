// Owner: P1. Task card: Docs/tasks/P1-07.md
// Figma: 04 My shots & discover (55:478)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct DiscoverView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Discover", task: "P1-07", figmaFrame: "04 My shots & discover (55:478)")
    }
}

#Preview {
    DiscoverView()
        .environment(\.services, .mock)
}
