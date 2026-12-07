// App-wide navigation state. Owner: P1.
//
// Routes follow the demo path in Docs/PRD and the Figma v4 page:
// + → Mimic a shot sheet → Reading → Project · shots → Analyzing → Analyzed
//   → Scan your space → Your space → Gear check → Plan → Capture → Take review
//   → Project progress → Auto edit → Export.
// Every route into Capture passes through Scan and Gear check (PRD SC-1).

import SwiftUI
import Observation

enum AppTab: Hashable, CaseIterable {
    case home, discover, myShots, profile
}

enum Route: Hashable {
    case reading(videoURL: URL)
    case shotList(projectID: UUID)
    case analyzing(projectID: UUID, shotID: UUID)
    case scan(projectID: UUID, shotID: UUID)
    case gearCheck(projectID: UUID, shotID: UUID)
    case plan(projectID: UUID, shotID: UUID)
    case capture(projectID: UUID, shotID: UUID)
    case takeReview(projectID: UUID, takeID: UUID)
    case edit(projectID: UUID)
}

@Observable
final class AppRouter {
    var tab: AppTab = .home
    var isMimicSheetPresented = false
    var path = NavigationPath()

    func open(_ route: Route) {
        path.append(route)
    }

    func popToRoot() {
        path = NavigationPath()
    }
}
