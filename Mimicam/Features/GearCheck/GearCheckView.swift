// Owner: P3. Task card: Docs/tasks/P3-04.md
// Figma: Gear check (53:120)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct GearCheckView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Gear check", task: "P3-04", figmaFrame: "Gear check (53:120)")
    }
}

#Preview {
    GearCheckView()
        .environment(\.services, .mock)
}
