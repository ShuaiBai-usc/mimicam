// Owner: P1. Task card: Docs/tasks/P1-04.md
// Figma: Home (52:35)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct HomeView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Home", task: "P1-04", figmaFrame: "Home (52:35)")
    }
}

#Preview {
    HomeView()
        .environment(\.services, .mock)
}
