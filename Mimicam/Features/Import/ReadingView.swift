// Owner: P2. Task card: Docs/tasks/P2-03.md
// Figma: Reading sequence (165:1279 → 165:1548)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct ReadingView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Reading the video", task: "P2-03", figmaFrame: "Reading sequence (165:1279 → 165:1548)")
    }
}

#Preview {
    ReadingView()
        .environment(\.services, .mock)
}
