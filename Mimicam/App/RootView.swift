// Root container: tab content, the custom tab bar with the center + button,
// and the Mimic a shot sheet that + opens over any tab. Owner: P1 (P1-03).
// Figma: Design system "Tab bar" (51:286) and Home (52:35).

import SwiftUI

struct RootView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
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
            MimicSheet()
                .presentationDetents([.height(367)])
                .presentationDragIndicator(.visible)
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
        case .reading: ReadingView()
        case .shotList: ShotListView()
        case .analyzing: AnalyzingView()
        case .scan: ScanView()
        case .gearCheck: GearCheckView()
        case .plan: PlanView()
        case .capture: CaptureView()
        case .takeReview: TakeReviewView()
        case .edit: EditView()
        }
    }
}

/// Five slots: Home, Discover, +, My shots, Profile. The center + is an action, not a tab.
struct MimicTabBar: View {
    @Binding var selection: AppTab
    var onPlus: () -> Void

    var body: some View {
        HStack {
            item(.home, title: "Home", symbol: "house")
            item(.discover, title: "Discover", symbol: "safari")
            Button(action: onPlus) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DS.Palette.paper)
                    .frame(width: 56, height: 40)
                    .background(DS.Palette.ink, in: Capsule())
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Mimic a shot")
            item(.myShots, title: "My shots", symbol: "folder")
            item(.profile, title: "Profile", symbol: "person")
        }
        .padding(.top, DS.Spacing.s)
        .padding(.horizontal, DS.Spacing.s)
        .background(DS.Palette.paper)
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Palette.line).frame(height: 1)
        }
    }

    private func item(_ tab: AppTab, title: String, symbol: String) -> some View {
        Button {
            selection = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 20))
                Text(title).font(DS.Typography.caption)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(selection == tab ? DS.Palette.ink : DS.Palette.mute)
        }
    }
}

#Preview {
    RootView()
        .environment(AppRouter())
        .environment(\.services, .mock)
}
