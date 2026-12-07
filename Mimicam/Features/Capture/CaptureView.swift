// Owner: P4. Task card: Docs/tasks/P4-03.md
// Figma: AR sequence (54:387 → 169:1636)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct CaptureView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Mimic", task: "P4-03", figmaFrame: "AR sequence (54:387 → 169:1636)")
    }
}

#Preview {
    CaptureView()
        .environment(\.services, .mock)
}
