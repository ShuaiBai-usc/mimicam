// Owner: P2. Task card: Docs/tasks/P2-04.md
// Figma: Project · shots (52:110)
//
// Project hub: filmstrip of every shot, one row per shot with its time range,
// line and status, and "Plan shot N" for the selected shot.

import SwiftUI

struct ShotListView: View {
    let projectID: UUID

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var project: Project?
    @State private var selectedID: UUID?

    private var shots: [Shot] { project?.analysis.shots ?? [] }
    private var selected: Shot? { shots.first { $0.id == selectedID } ?? shots.first }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let project {
                filmstrip
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, Layout.filmstripTop)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(shots) { shot in
                            row(shot, status: ShotStatus.of(shot, in: project))
                        }
                    }
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, Layout.listTop)
                }
                .scrollIndicators(.hidden)
                planButton
            } else {
                // DESIGN-GAP: no loading state in Figma; the store answers at once.
                Spacer()
            }
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    private func load() async {
        project = await services.store.loadAll().first { $0.id == projectID }
        guard let project, selectedID == nil else { return }
        // Start on the first shot that has not been filmed yet.
        selectedID = (project.analysis.shots.first { ShotStatus.of($0, in: project) == .notPlanned }
                      ?? project.analysis.shots.first)?.id
    }

    // MARK: Nav bar

    private var navBar: some View {
        HStack {
            IconButton(icon: "icon-back", label: "Back") { router.path.removeLast() }
            Spacer()
            // DESIGN-GAP: Figma shows a "more" button but no menu for it (Project more 74:893 is P5's).
            // Left out, as on Shot detail.
            Color.clear.frame(width: DS.Size.navButton, height: DS.Size.navButton)
        }
        .overlay {
            Text(project?.analysis.title ?? "")
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
                .lineLimit(1)
                .padding(.horizontal, DS.Size.navButton + DS.Spacing.s)
        }
        .frame(height: DS.Size.navBarHeight)
        .padding(.horizontal, DS.Spacing.screen)
    }

    // MARK: Filmstrip

    private var filmstrip: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(shots) { shot in
                Button {
                    selectedID = shot.id
                } label: {
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: Layout.filmstripHeight)
                        .overlay { ShotThumbnail(path: shot.thumbnailPath) }
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous))
                        .overlay {
                            if shot.id == selected?.id {
                                RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous)
                                    .strokeBorder(DS.Palette.signal, lineWidth: Layout.selectedBorder)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shot \(shot.index)")
                .accessibilityAddTraits(shot.id == selected?.id ? .isSelected : [])
            }
        }
    }

    // MARK: Rows

    private func row(_ shot: Shot, status: ShotStatus) -> some View {
        Button {
            selectedID = shot.id
        } label: {
            HStack(alignment: .top, spacing: DS.Spacing.row) {
                ShotThumbnail(path: shot.thumbnailPath)
                    .frame(width: DS.Size.detectedThumb.width, height: DS.Size.detectedThumb.height)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb / 2, style: .continuous))

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.s) {
                        Text("Shot \(shot.index)")
                            .font(DS.Typography.projectTitle)
                            .foregroundStyle(DS.Palette.ink)
                        Text(meta(shot, status: status))
                            .font(DS.Typography.detail)
                            .foregroundStyle(DS.Palette.mute)
                    }
                    Text(shot.summary)
                        .font(DS.Typography.subtitle)
                        .foregroundStyle(DS.Palette.graphite)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                indicator(for: shot, status: status)
                    .frame(maxHeight: DS.Size.detectedThumb.height)
            }
            .padding(.vertical, DS.Spacing.row)
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.line).frame(height: DS.Size.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(shot.id == selected?.id ? .isSelected : [])
    }

    /// "0:04 · 3.0s"; filmed shots add the take count.
    private func meta(_ shot: Shot, status: ShotStatus) -> String {
        let start = Int(shot.start.rounded(.down))
        var text = String(format: "%d:%02d · %.1fs", start / 60, start % 60, shot.duration)
        if case .filmed(let takes) = status {
            // DESIGN-GAP: Figma shows only the check for a filmed shot; the take count
            // (P2-04 acceptance) is added to this line.
            text += takes == 1 ? " · 1 take" : " · \(takes) takes"
        }
        return text
    }

    @ViewBuilder
    private func indicator(for shot: Shot, status: ShotStatus) -> some View {
        if shot.id == selected?.id {
            // Selected: Signal ring with a dot (Shot 3 in 52:110).
            Circle()
                .strokeBorder(DS.Palette.signal, lineWidth: Layout.ringWidth)
                .overlay { Circle().fill(DS.Palette.signal).padding(Layout.ringDotInset) }
                .frame(width: DS.Size.icon, height: DS.Size.icon)
        } else if case .filmed = status {
            Image("icon-check")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .foregroundStyle(DS.Palette.ink)
                .accessibilityLabel("Filmed")
        } else if status == .planReady {
            // DESIGN-GAP: Figma has no "plan ready" state. A Mute check in the empty ring.
            Circle()
                .strokeBorder(DS.Palette.line, lineWidth: Layout.ringWidth / 2)
                .overlay {
                    Image("icon-check")
                        .renderingMode(.template)
                        .resizable()
                        .padding(Layout.ringDotInset)
                        .foregroundStyle(DS.Palette.mute)
                }
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .accessibilityLabel("Plan ready")
        } else {
            Circle()
                .strokeBorder(DS.Palette.mute.opacity(0.6), lineWidth: Layout.ringWidth / 2)
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .accessibilityLabel("Not planned")
        }
    }

    // MARK: Plan button

    private var planButton: some View {
        Button("Plan shot \(selected?.index ?? 1)") {
            guard let selected else { return }
            router.open(.analyzing(projectID: projectID, shotID: selected.id))
        }
        .buttonStyle(MimicamButtonStyle(kind: .primary))
        .disabled(selected == nil)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.s)
    }

    // TOKEN-REQUEST (P1): read from 52:110, not in DS yet.
    private enum Layout {
        static let filmstripTop: CGFloat = 18
        static let filmstripHeight: CGFloat = 92
        static let listTop: CGFloat = 8
        static let selectedBorder: CGFloat = 3
        static let ringWidth: CGFloat = 3
        static let ringDotInset: CGFloat = 6
    }
}

#Preview {
    let services = Services.mock
    var project = MockData.project
    for index in project.analysis.shots.indices {
        project.analysis.shots[index].thumbnailPath = DiscoverCatalog.imagePath("discover-candle-\(min(index + 1, 4))")
    }
    let id = project.id
    Task { await services.store.save(project) }
    return NavigationStack { ShotListView(projectID: id) }
        .environment(AppRouter())
        .environment(\.services, services)
}
