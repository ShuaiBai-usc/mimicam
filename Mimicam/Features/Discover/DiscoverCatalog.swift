// Owner: P1. Task card: Docs/tasks/P1-07.md
// The bundled, pre-analyzed content shown on Discover. Images are the Figma
// frame photos (Media/discover-*.jpg), copied into the app bundle.
//
// Only the candle unboxing has a real analysis (Resources/Mocks/analysis_candle.json).
// The three Trending shots and Desk setup borrow plans from it until real cached
// analyses exist; see the PR notes.

import Foundation

/// One shot people are recreating, ready to shoot.
struct TrendingShot: Identifiable {
    let id: UUID
    let title: String
    let count: String
    let image: String
    let analysis: VideoAnalysis
}

/// A whole video people are recreating.
struct DiscoverVideo: Identifiable {
    let id: UUID
    let creator: String?
    let count: String
    let cover: String
    let analysis: VideoAnalysis
    let referenceVideoPath: String?
}

enum DiscoverCatalog {
    /// Path of a bundled Discover image, usable as a `Shot.thumbnailPath`.
    static func imagePath(_ name: String) -> String? {
        Bundle.main.path(forResource: name, ofType: "jpg")
    }

    static var trending: [TrendingShot] {
        let shots = MockData.analysis.shots
        guard shots.count >= 4 else { return [] }
        return [
            trendingShot(id: "7A1E0000-0000-4000-8000-000000000001", title: "Slow push in", count: "12.4k",
                         image: "discover-trend-push", plan: shots[1].plan, move: nil,
                         summary: "Slow push in on a perfume bottle"),
            trendingShot(id: "7A1E0000-0000-4000-8000-000000000002", title: "Pour close-up", count: "8.1k",
                         image: "discover-trend-pour", plan: shots[3].plan, move: nil,
                         summary: "Coffee pours into a cup, close up"),
            trendingShot(id: "7A1E0000-0000-4000-8000-000000000003", title: "Mirror orbit", count: "5.6k",
                         image: "discover-trend-mirror", plan: shots[2].plan, move: .orbit,
                         summary: "The camera circles a mirror check"),
        ]
    }

    static var videos: [DiscoverVideo] {
        var candle = MockData.analysis
        let covers = ["discover-candle-1", "discover-candle-2", "discover-candle-3", "discover-candle-4", "discover-candle-cover"]
        for index in candle.shots.indices where index < covers.count {
            candle.shots[index].thumbnailPath = imagePath(covers[index])
        }
        // DESIGN-GAP: Desk setup has no analysis of its own yet. It reuses the
        // first four candle shots, without thumbnails, under its own title.
        let desk = VideoAnalysis(id: UUID(uuidString: "7A1E0000-0000-4000-8000-0000000000D1")!,
                                 title: "Desk setup",
                                 duration: MockData.analysis.shots.prefix(4).last?.end ?? 0,
                                 shots: Array(MockData.analysis.shots.prefix(4)))
        return [
            DiscoverVideo(id: candle.id, creator: "@ember.home", count: "3.2k", cover: "discover-candle-cover",
                          analysis: candle, referenceVideoPath: MockData.project.referenceVideoPath),
            DiscoverVideo(id: desk.id, creator: nil, count: "1.8k", cover: "discover-desk-cover",
                          analysis: desk, referenceVideoPath: nil),
        ]
    }

    /// The project for this analysis: the one already in the store, or a new one
    /// with My gear, saved. Opening the same Discover item twice reuses its project.
    static func project(for analysis: VideoAnalysis, referenceVideoPath: String?,
                        store: any ProjectStore) async -> Project {
        if let existing = await store.loadAll().first(where: { $0.analysis.id == analysis.id }) {
            return existing
        }
        let project = Project(id: UUID(), analysis: analysis, room: nil, gear: MyGear.load(),
                              takes: [], referenceVideoPath: referenceVideoPath)
        await store.save(project)
        return project
    }

    private static func trendingShot(id: String, title: String, count: String, image: String,
                                     plan: ShotPlan, move: MoveType?, summary: String) -> TrendingShot {
        var plan = plan
        if let move { plan.move.type = move }
        let shot = Shot(id: UUID(uuidString: id)!, index: 1, start: 0, end: 3, summary: summary,
                        thumbnailPath: imagePath(image), plan: plan)
        let analysis = VideoAnalysis(id: UUID(uuidString: id)!, title: title, duration: 3, shots: [shot])
        return TrendingShot(id: analysis.id, title: title, count: count, image: image, analysis: analysis)
    }
}
