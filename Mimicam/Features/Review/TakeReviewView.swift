// Take review: the take next to the original, its score, Retake or Keep take.
// Owner: P5. Task card: Docs/tasks/P5-04.md
// Figma: Review intro (169:1776), Take review (54:518), Share take (74:1084)
// Keep the type name: the router uses it.

import SwiftUI

struct TakeReviewView: View {
    let projectID: UUID
    let takeID: UUID

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var project: Project?
    @State private var score: TakeScore?
    /// 0 → 1 as the score ring and bars fill in (Review intro → Take review).
    @State private var reveal: Double = 0
    @State private var isSharePresented = false

    private var take: Take? { project?.takes.first { $0.id == takeID } }
    private var shot: Shot? {
        guard let take else { return nil }
        return project?.analysis.shots.first { $0.id == take.shotID }
    }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let project, let take, let shot {
                VStack(spacing: DS.Spacing.m) {
                    clips(project: project, take: take, shot: shot)
                    ScoreCard(score: score, reveal: reveal)
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.s)
                Spacer(minLength: 0)
                buttons
            } else {
                // DESIGN-GAP: no loading or missing-take state in Figma.
                Spacer()
            }
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .mimicamSheet(isPresented: $isSharePresented, height: Layout.shareSheetHeight) {
            if let take, let shot {
                ShareTakeSheet(title: takeTitle, take: take, shot: shot, score: score) {
                    isSharePresented = false
                }
            }
        }
    }

    // MARK: Nav bar

    private var takeTitle: String {
        guard let project, let take else { return "Take" }
        let takes = project.takes.filter { $0.shotID == take.shotID }
        return "Take \((takes.firstIndex { $0.id == take.id } ?? 0) + 1)"
    }

    private var navBar: some View {
        HStack {
            IconButton(icon: "icon-back", label: "Back") { router.path.removeLast() }
            Spacer()
            IconButton(icon: "icon-share", label: "Share") { isSharePresented = true }
                .disabled(take == nil)
        }
        .overlay {
            Text(takeTitle)
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
        }
        .frame(height: DS.Size.navBarHeight)
        .padding(.horizontal, DS.Spacing.screen)
    }

    // MARK: Original / Yours

    private func clips(project: Project, take: Take, shot: Shot) -> some View {
        HStack(spacing: DS.Spacing.s) {
            ClipPanel(label: "Original",
                      videoURL: project.referenceVideoPath.map { URL(fileURLWithPath: $0) },
                      range: shot.start...shot.end,
                      stillPath: shot.thumbnailPath)
            ClipPanel(label: "Yours",
                      videoURL: URL(fileURLWithPath: take.videoPath),
                      range: nil,
                      stillPath: nil)
        }
        .frame(height: Layout.clipHeight)
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: DS.Spacing.s) {
            Button("Retake") { router.path.removeLast() }
                .buttonStyle(MimicamButtonStyle(kind: .secondary))
            Button("Keep take") { keep() }
                .buttonStyle(MimicamButtonStyle(kind: .primary))
                .disabled(take == nil)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.s)
    }

    // MARK: Actions

    private func load() async {
        project = await services.store.loadAll().first { $0.id == projectID }
        guard let take, let shot, var updated = project else { return }
        if let saved = take.score {
            score = saved
        } else {
            let referenceVideo = updated.referenceVideoPath.map { URL(fileURLWithPath: $0) }
            let computed = await services.scoring.score(take: take, reference: shot, referenceVideo: referenceVideo)
            // Save it, so Project progress and My shots show the match without scoring again.
            if let index = updated.takes.firstIndex(where: { $0.id == takeID }) {
                updated.takes[index].score = computed
                updated.updatedAt = Date()
                await services.store.save(updated)
                project = updated
            }
            score = computed
        }
        withAnimation(.smooth(duration: 0.35)) { reveal = 1 }
    }

    /// Keeps this take for its shot (any other take of the shot is no longer kept),
    /// then opens Project progress in place of Capture and this review.
    private func keep() {
        guard var updated = project, let take else { return }
        for index in updated.takes.indices where updated.takes[index].shotID == take.shotID {
            updated.takes[index].isKept = updated.takes[index].id == take.id
        }
        updated.updatedAt = Date()
        let saved = updated
        Task {
            await services.store.save(saved)
            router.popToRoot()
            router.open(.edit(projectID: projectID))
        }
    }

    // TOKEN-REQUEST (P1): read from 54:518, not in DS yet.
    private enum Layout {
        static let clipHeight: CGFloat = 290
        static let shareSheetHeight: CGFloat = 300
    }
}

// MARK: - Clip panel

/// One looping, muted clip with its "Original" / "Yours" pill. Without a video it shows
/// the still (the shot's thumbnail), and without that a plain Mist fill.
private struct ClipPanel: View {
    let label: String
    let videoURL: URL?
    let range: ClosedRange<Double>?
    let stillPath: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let videoURL, FileManager.default.fileExists(atPath: videoURL.path) {
                    LoopingVideo(url: videoURL, range: range)
                } else {
                    ShotThumbnail(path: stillPath)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            Text(label)
                .font(DS.Typography.meta)
                .foregroundStyle(DS.Palette.paper)
                .padding(.horizontal, DS.Spacing.badgeX)
                .padding(.vertical, DS.Spacing.badgeY)
                .background(DS.Palette.scrim, in: Capsule())
                .padding(DS.Spacing.sm)
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}

// MARK: - Score card (169:1776 → 54:518)

struct ScoreCard: View {
    /// Nil while scoring: the empty ring and gray bars of Review intro.
    let score: TakeScore?
    let reveal: Double

    var body: some View {
        HStack(spacing: Layout.ringToBars) {
            ring
            VStack(spacing: Layout.barGap) {
                bar("Framing", score?.framing)
                bar("Move", score?.move)
                bar("Timing", score?.timing)
            }
        }
        .padding(Layout.padding)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(score.map { "Score \($0.total). Framing \($0.framing), move \($0.move), timing \($0.timing)." } ?? "Scoring")
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(DS.Palette.track, lineWidth: Layout.ringWidth)
            Circle()
                .trim(from: 0, to: Double(score?.total ?? 0) / 100 * reveal)
                .stroke(DS.Palette.signal, style: StrokeStyle(lineWidth: Layout.ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let score {
                Text("\(score.total)")
                    .font(Layout.totalFont)
                    .foregroundStyle(DS.Palette.ink)
                    .contentTransition(.numericText())
                    .opacity(reveal)
            }
        }
        .frame(width: Layout.ring, height: Layout.ring)
    }

    private func bar(_ title: String, _ value: Int?) -> some View {
        VStack(spacing: DS.Spacing.xs) {
            HStack {
                Text(title).font(DS.Typography.detail).foregroundStyle(DS.Palette.graphite)
                Spacer()
                if let value {
                    Text("\(value)").font(DS.Typography.score).foregroundStyle(DS.Palette.ink).opacity(reveal)
                }
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.Palette.track)
                    if let value {
                        Capsule()
                            .fill(Self.barColor(value))
                            .frame(width: proxy.size.width * Double(value) / 100 * reveal)
                    }
                }
            }
            .frame(height: Layout.barHeight)
        }
    }

    /// 54:518 draws Framing 92 in Ink and Move 81 / Timing 84 in Signal: Ink from 90 up.
    static func barColor(_ value: Int) -> Color {
        value >= 90 ? DS.Palette.ink : DS.Palette.signal
    }

    // TOKEN-REQUEST (P1): read from 54:518.
    private enum Layout {
        static let ring: CGFloat = 92
        static let ringWidth: CGFloat = 8
        static let ringToBars: CGFloat = 20
        static let totalFont = Font.custom("Sora-Bold", size: 30, relativeTo: .title)
        static let barGap: CGFloat = 14
        static let barHeight: CGFloat = 4
        static let padding: CGFloat = 20
    }
}

#Preview("Take review") {
    let services = Services.mock
    let project = ReviewPreviewData.project
    Task { await services.store.save(project) }
    return NavigationStack { TakeReviewView(projectID: project.id, takeID: project.takes[0].id) }
        .environment(AppRouter())
        .environment(\.services, services)
}

#Preview("Score card") {
    VStack(spacing: 16) {
        ScoreCard(score: nil, reveal: 0)
        ScoreCard(score: TakeScore(framing: 92, move: 81, timing: 84, total: 86), reveal: 1)
    }
    .padding(24)
}

enum ReviewPreviewData {
    static var project: Project {
        var project = MockData.project
        let shot = project.analysis.shots[min(2, project.analysis.shots.count - 1)]
        project.takes = [Take(id: UUID(), shotID: shot.id, videoPath: "/dev/null", score: nil, isKept: false)]
        return project
    }
}
