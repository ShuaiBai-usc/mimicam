// Root container: tab content, the custom tab bar with the center + button,
// and the Mimic a shot sheet that + opens over any tab. Owner: P1 (P1-03).
// Figma: Design system "Tab bar" (51:286) and Home (52:35).

import SwiftUI

struct RootView: View {
    @Environment(AppRouter.self) private var router
    /// First launch shows onboarding (P1-05); Skip or the last button sets this.
    @AppStorage(OnboardingView.doneKey) private var hasOnboarded = false

    var body: some View {
        if hasOnboarded {
            main
        } else {
            OnboardingView()
                .transition(.opacity)
        }
    }

    private var main: some View {
        @Bindable var router = router
        return NavigationStack(path: $router.path) {
            tabContent
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    MimicTabBar(selection: $router.tab) {
                        router.isMimicSheetPresented = true
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    destination(for: route)
                }
        }
        .sheet(isPresented: $router.isMimicSheetPresented) {
            // MimicSheet sets its own height, corners and grabber.
            MimicSheet()
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch router.tab {
        case .home: HomeView()
        case .discover: DiscoverView()
        case .myShots: MyShotsView()
        case .profile: ProfileView()
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .reading(let videoURL): ReadingView(videoURL: videoURL)
        case .shotList(let projectID): ShotListView(projectID: projectID)
        case .analyzing(let projectID, let shotID): AnalyzingView(projectID: projectID, shotID: shotID)
        case .scan(let projectID, let shotID): ScanView(projectID: projectID, shotID: shotID)
        case .gearCheck(let projectID, let shotID): GearCheckView(projectID: projectID, shotID: shotID)
        case .plan(let projectID, let shotID): PlanView(projectID: projectID, shotID: shotID)
        case .capture(let projectID, let shotID): CaptureView(projectID: projectID, shotID: shotID)
        case .takeReview(let projectID, let takeID): TakeReviewView(projectID: projectID, takeID: takeID)
        case .edit(let projectID): EditView(projectID: projectID)
        }
    }
}

/// Five slots: Home, Discover, +, My shots, Profile. The center + is an action, not a tab.
/// Figma Tab bar (51:286) as used in v4: icons only, Ink icon and dot for the selected tab,
/// Faint icons for the others, and a 56 pt Signal circle that rises 6 pt above the bar.
/// The tab names are not shown on screen; they are the VoiceOver labels.
struct MimicTabBar: View {
    @Binding var selection: AppTab
    var onPlus: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            item(.home, label: "Home", icon: "icon-home")
            item(.discover, label: "Discover", icon: "icon-compass")
            shootButton
            item(.myShots, label: "My shots", icon: "icon-folder")
            item(.profile, label: "Profile", icon: "icon-user")
        }
        .frame(height: DS.Size.tabBarContent, alignment: .top)
        .background(alignment: .top) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(DS.Palette.barFill)
                .overlay(alignment: .top) {
                    Rectangle().fill(DS.Palette.line).frame(height: DS.Size.hairline)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var shootButton: some View {
        Button(action: onPlus) {
            Image("icon-plus")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .foregroundStyle(DS.Palette.paper)
                .frame(width: DS.Size.shootButton, height: DS.Size.shootButton)
                .background(DS.Palette.signal, in: Circle())
                .shadow(color: DS.Shadow.shoot.color, radius: DS.Shadow.shoot.radius, y: DS.Shadow.shoot.y)
        }
        .buttonStyle(.plain)
        .offset(y: -DS.Size.shootRise)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Mimic a shot")
    }

    private func item(_ tab: AppTab, label: String, icon: String) -> some View {
        let selected = selection == tab
        return Button {
            selection = tab
        } label: {
            VStack(spacing: DS.Size.activeDotGap) {
                Image(icon)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.icon, height: DS.Size.icon)
                Circle()
                    .frame(width: DS.Size.activeDot, height: DS.Size.activeDot)
                    .opacity(selected ? 1 : 0)
            }
            .foregroundStyle(selected ? DS.Palette.ink : DS.Palette.faint)
            .padding(.top, DS.Size.tabIconTop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview {
    RootView()
        .environment(AppRouter())
        .environment(\.services, .mock)
}
