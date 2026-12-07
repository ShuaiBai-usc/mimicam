// Owner: P1. Task card: Docs/tasks/P1-07.md
// Figma: Profile (74:1659), My gear sheet (177:2992)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct ProfileView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Profile", task: "P1-07", figmaFrame: "Profile (74:1659), My gear sheet (177:2992)")
    }
}

#Preview {
    ProfileView()
        .environment(\.services, .mock)
}
