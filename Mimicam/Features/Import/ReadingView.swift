// Owner: P2. Task card: Docs/tasks/P2-03.md
// Figma: Reading 1 (165:1279), Reading 2 (165:1369), Reading 3 (165:1459), Reading 4 (165:1548)
//
// The picked video's card is scanned while Gemini analyzes it. When the shots
// arrive, the card turns into one card per shot that fan out, then the
// project is saved and the screen is replaced by Project · shots.

import SwiftUI

struct ReadingView: View {
    let videoURL: URL

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router

    @State private var firstFrame: UIImage?
    @State private var progress: Double = 0.06
    @State private var scanAtBottom = false
    @State private var shots: [Shot] = []
    @State private var fanned = false
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: Layout.top)
            ZStack {
                if shots.isEmpty {
                    videoCard
                } else {
                    ForEach(Array(shots.enumerated()), id: \.element.id) { offset, shot in
                        shotCard(shot, offset: offset)
                    }
                }
            }
            .frame(width: Layout.card.width, height: Layout.card.height)
            .frame(maxWidth: .infinity)

            Text(shots.isEmpty ? "Reading the video" : "\(shots.count) shots found")
                .font(DS.Typography.title)
                .tracking(DS.Tracking.sora * 22)
                .foregroundStyle(DS.Palette.ink)
                .contentTransition(.opacity)
                .padding(.top, Layout.titleGap)

            ReadingProgressBar(value: progress)
                .padding(.top, DS.Spacing.row)

            Spacer()
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: attempt) { await run() }
        .alert("Couldn't read the video", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            // DESIGN-GAP: Figma has no error state for Reading. Plain system alert.
            Button("Try again") { attempt += 1 }
            Button("Cancel", role: .cancel) { router.path.removeLast() }
        } message: {
            Text(failure ?? "")
        }
    }

    // MARK: Cards

    private var videoCard: some View {
        ZStack(alignment: .top) {
            Group {
                if let firstFrame {
                    Image(uiImage: firstFrame).resizable().scaledToFill()
                } else {
                    DS.Palette.mist
                }
            }
            .frame(width: Layout.card.width, height: Layout.card.height)
            .clipped()

            // Scan line (165:1279 → 165:1369): white with a Signal glow, top to bottom.
            Rectangle()
                .fill(DS.Palette.paper)
                .frame(height: Layout.scanLine)
                .shadow(color: DS.Palette.signal, radius: Layout.scanGlow)
                .offset(y: scanAtBottom ? Layout.card.height - Layout.scanLine - Layout.scanInset : Layout.scanInset)
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
        .shadow(color: DS.Palette.ink.opacity(0.25), radius: Layout.cardShadow, y: Layout.cardShadow / 2)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { scanAtBottom = true }
        }
    }

    /// One shot. Stacked behind each other first (165:1459), then fanned (165:1548).
    private func shotCard(_ shot: Shot, offset: Int) -> some View {
        let middle = Double(shots.count - 1) / 2
        let t = middle == 0 ? 0 : (Double(offset) - middle) / middle   // -1 … 1
        let size = fanned ? Layout.fanCard : Layout.card
        return ShotThumbnail(path: shot.thumbnailPath)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
            .shadow(color: DS.Palette.ink.opacity(0.2), radius: Layout.cardShadow, y: Layout.cardShadow / 2)
            .rotationEffect(.degrees(t * (fanned ? Layout.fanAngle : Layout.stackAngle)))
            .offset(x: t * (fanned ? Layout.fanSpread : Layout.stackSpread),
                    y: fanned ? abs(t) * Layout.fanDrop : 0)
            .zIndex(Double(offset))
            // P2-03 notes: cards spring out staggered about 60 ms apart.
            .animation(.spring(response: 0.5, dampingFraction: 0.72).delay(Double(offset) * 0.06), value: fanned)
    }

    // MARK: Work

    private func run() async {
        failure = nil
        shots = []
        fanned = false
        progress = 0.06
        if firstFrame == nil { firstFrame = await ShotThumbnailer.firstFrame(of: videoURL) }

        // Gemini gives no progress, so the bar eases toward 90% over about a minute.
        let ticker = Task { @MainActor in
            while !Task.isCancelled && progress < 0.9 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                withAnimation(.linear(duration: 0.5)) { progress += (0.9 - progress) * 0.04 }
            }
        }
        defer { ticker.cancel() }

        do {
            let analysis = try await services.analysis.analyze(videoURL: videoURL)
            let projectID = UUID()
            let reference = (try? ShotThumbnailer.keepReference(videoURL, projectID: projectID)) ?? videoURL
            let withThumbs = await ShotThumbnailer.addThumbnails(to: analysis, videoURL: reference, projectID: projectID)
            let project = Project(id: projectID, analysis: withThumbs, room: nil, gear: [], takes: [],
                                  referenceVideoPath: reference.path)
            await services.store.save(project)

            ticker.cancel()
            withAnimation(.smooth(duration: 0.35)) {
                progress = 1
                shots = withThumbs.shots
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            fanned = true
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            openShotList(projectID)
        } catch is CancellationError {
            return
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Replaces Reading with Project · shots, so Back from the shot list goes Home.
    private func openShotList(_ projectID: UUID) {
        // The shot list opens with every shot ticked so the user can keep only some.
        ShotPick.request(projectID)
        var path = router.path
        if !path.isEmpty { path.removeLast() }
        path.append(Route.shotList(projectID: projectID))
        router.path = path
    }

    // MARK: Layout read from the Reading frames
    // TOKEN-REQUEST (P1): these sizes are not in DS yet. Listed in the PR.

    private enum Layout {
        static let top: CGFloat = 108             // safe area top to card top (162 - 54)
        static let card = CGSize(width: 200, height: 356)
        static let fanCard = CGSize(width: 108, height: 176)
        static let titleGap: CGFloat = 48         // card bottom to title
        static let scanLine: CGFloat = 3
        static let scanInset: CGFloat = 16
        static let scanGlow: CGFloat = 6
        static let cardShadow: CGFloat = 16
        static let stackAngle: Double = 6
        static let stackSpread: CGFloat = 18
        static let fanAngle: Double = 12
        static let fanSpread: CGFloat = 132
        static let fanDrop: CGFloat = 22
    }
}

/// 160 x 4 bar under "Reading the video": Line track, Signal fill.
private struct ReadingProgressBar: View {
    let value: Double

    var body: some View {
        Capsule()
            .fill(DS.Palette.line)
            .frame(width: 160, height: 4)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(DS.Palette.signal)
                    .frame(width: 160 * min(max(value, 0), 1))
            }
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue("\(Int(value * 100)) percent")
    }
}

#Preview {
    NavigationStack {
        ReadingView(videoURL: URL(fileURLWithPath: "/dev/null"))
    }
    .environment(AppRouter())
    .environment(\.services, .mock)
}
