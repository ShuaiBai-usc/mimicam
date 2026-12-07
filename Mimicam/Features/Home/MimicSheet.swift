// Owner: P1. Task card: Docs/tasks/P1-04.md
// Figma: Mimic a shot sheet (151:1095, 151:1223)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct MimicSheet: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Mimic a shot", task: "P1-04", figmaFrame: "Mimic a shot sheet (151:1095, 151:1223)")
    }
}

#Preview {
    MimicSheet()
        .environment(\.services, .mock)
}
