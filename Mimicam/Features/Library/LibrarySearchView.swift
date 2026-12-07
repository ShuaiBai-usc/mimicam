// Owner: P1. Task card: Docs/tasks/P1-06.md
// Figma: Search (74:1767). Opened from the search button on My shots.
// Searches the user's own shots by project title, shot line, camera move and shot type.

import SwiftUI

/// Navigation value for Search.
struct LibrarySearchRoute: Hashable {}

struct LibrarySearchView: View {
    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var projects: [Project] = []
    @State private var query = ""
    @FocusState private var isFocused: Bool
    /// Last three searches, newest first, separated by new lines.
    @AppStorage("librarySearchRecent") private var recentStore = ""

    private var recent: [String] { recentStore.split(separator: "\n").map(String.init) }

    private var results: [ShotDetailRoute.Item] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        return projects.flatMap { project in
            project.analysis.shots.compactMap { shot in
                let text = [project.analysis.title, shot.summary, LibraryFormat.move(shot.plan.move.type), shot.plan.shotType]
                    .joined(separator: " ").lowercased()
                return words.allSatisfy { text.contains($0) } ? ShotDetailRoute.Item(project: project, shot: shot) : nil
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.home) {
                searchRow
                if !recent.isEmpty {
                    HStack(spacing: DS.Spacing.s) {
                        ForEach(recent, id: \.self) { term in
                            Chip(label: term, isOn: false) { query = term }
                        }
                    }
                }
                if !query.isEmpty {
                    Text("Shots")
                        .font(DS.Typography.section)
                        .tracking(DS.Tracking.section)
                        .foregroundStyle(DS.Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    // DESIGN-GAP: no "no results" state in Figma. The grid is just empty.
                    ResultGrid(items: results) { item in
                        remember(query)
                        router.path.append(ShotDetailRoute(projectID: item.project.id, shotID: item.shot.id))
                    }
                }
            }
            .padding(.top, DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.screen)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            projects = await services.store.loadAll()
            isFocused = true
        }
    }

    private var searchRow: some View {
        HStack(spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.s) {
                Image("icon-search")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconField, height: DS.Size.iconField)
                    .foregroundStyle(DS.Palette.mute)
                // DESIGN-GAP: Figma shows the field with text only; the empty field has no placeholder.
                TextField("", text: $query)
                    .font(DS.Typography.searchField)
                    .foregroundStyle(DS.Palette.ink)
                    .tint(DS.Palette.signal)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { remember(query) }
                    .accessibilityLabel("Search shots")
            }
            .padding(.horizontal, DS.Spacing.row)
            .padding(.vertical, DS.Spacing.fieldY)
            .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.pill))

            Button("Cancel") { router.path.removeLast() }
                .font(DS.Typography.cardTitle)
                .foregroundStyle(DS.Palette.ink)
        }
    }

    private func remember(_ term: String) {
        let term = term.trimmingCharacters(in: .whitespaces).lowercased()
        guard !term.isEmpty else { return }
        recentStore = ([term] + recent.filter { $0 != term }).prefix(3).joined(separator: "\n")
    }
}

/// Search results: the shot grid without the move pill and take count, as in the frame.
private struct ResultGrid: View {
    let items: [ShotDetailRoute.Item]
    let onSelect: (ShotDetailRoute.Item) -> Void

    private let columns = [GridItem(.flexible(), spacing: DS.Spacing.gridGap, alignment: .top),
                           GridItem(.flexible(), spacing: DS.Spacing.gridGap, alignment: .top)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: DS.Spacing.row) {
            ForEach(items) { item in
                Button { onSelect(item) } label: {
                    VStack(alignment: .leading, spacing: DS.Spacing.s) {
                        ShotThumbnail(path: item.shot.thumbnailPath)
                            .frame(maxWidth: .infinity)
                            .frame(height: DS.Size.shotTileHeight)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
                        Text(item.shot.summary)
                            .font(DS.Typography.action)
                            .foregroundStyle(DS.Palette.ink)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

#Preview("Search") {
    NavigationStack { LibrarySearchView() }
        .environment(AppRouter())
        .environment(\.services, LibraryPreviewData.services)
}
