// Owner: P4. Task card: Docs/tasks/P4-01.md
// Figma: 01b Scan your space (193:2196 → 193:2966)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct ScanView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Scan your space", task: "P4-01", figmaFrame: "01b Scan your space (193:2196 → 193:2966)")
    }
}

#Preview {
    ScanView()
        .environment(\.services, .mock)
}
