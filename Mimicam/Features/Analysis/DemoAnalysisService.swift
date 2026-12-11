// DemoMode AnalysisService: answers from DemoLibrary when the video is one of the
// pre-analyzed ones, otherwise falls back to the mock (the candle analysis).
// Owner: P2. Switched on in Services.forLaunch() while DemoMode is on.

import Foundation

final class DemoAnalysisService: AnalysisService {
    private let fallback: any AnalysisService
    private let minimumSeconds: Double

    /// `minimumSeconds` keeps Reading's scan animation on screen long enough to read
    /// as "analyzing" in the promo, instead of jumping straight to the shots.
    init(fallback: any AnalysisService = MockAnalysisService(), minimumSeconds: Double = 2.5) {
        self.fallback = fallback
        self.minimumSeconds = minimumSeconds
    }

    func analyze(videoURL: URL) async throws -> VideoAnalysis {
        let started = Date()
        guard let video = await DemoLibrary.video(forFileAt: videoURL) else {
            return try await fallback.analyze(videoURL: videoURL)
        }
        let analysis = try video.analysis()
        let left = minimumSeconds - Date().timeIntervalSince(started)
        if left > 0 { try await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
        return analysis
    }
}
