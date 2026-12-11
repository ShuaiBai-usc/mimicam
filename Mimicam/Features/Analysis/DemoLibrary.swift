// Pre-analyzed reference videos for DemoMode.
// Owner: P2. Written for the promo video: a pasted link or an uploaded video that
// is in this library opens with a real Gemini analysis that was made ahead of
// time, so Reading takes a couple of seconds instead of about a minute.
//
// Each video is three bundled files, made by Tools/demo-analyze on a Mac:
//   demo-<slug>.mp4         the reference video
//   demo-<slug>.json        Gemini's raw answer (AnalysisPrompt.schema, no IDs)
//   demo_library.json       one entry per video: slug, links, SHA-256, duration
// The raw answer goes through GeminiAnalysisService.decode, the same mapping the
// live analysis uses, so a cached video and a live one end up identical.

import AVFoundation
import CryptoKit
import Foundation

struct DemoVideo: Decodable, Hashable {
    let slug: String
    /// Links that open this video: full, short (vt.tiktok.com/…) or both.
    let links: [String]
    /// SHA-256 of the mp4, lowercase hex. Matches an upload of the same file.
    let sha256: String?
    /// Seconds. Fallback match when Photos hands back a re-encoded copy.
    let duration: Double?

    var videoURL: URL? {
        Bundle.main.url(forResource: "demo-\(slug)", withExtension: "mp4")
    }

    /// The cached analysis, mapped like a live Gemini answer (new IDs each time).
    func analysis() throws -> VideoAnalysis {
        guard let url = Bundle.main.url(forResource: "demo-\(slug)", withExtension: "json") else {
            throw BundleJSON.LoadError.missing("demo-\(slug).json")
        }
        return try GeminiAnalysisService.decode(Data(contentsOf: url))
    }
}

enum DemoLibrary {
    private struct Manifest: Decodable { let videos: [DemoVideo] }

    /// Every bundled video whose mp4 and analysis are both present.
    static let videos: [DemoVideo] = {
        guard let manifest = try? BundleJSON.load(Manifest.self, named: "demo_library") else { return [] }
        return manifest.videos.filter {
            $0.videoURL != nil && Bundle.main.url(forResource: "demo-\($0.slug)", withExtension: "json") != nil
        }
    }()

    // MARK: Links

    /// The bundled video a pasted link points to, if any. No network.
    static func video(forLink text: String) -> DemoVideo? {
        guard let key = linkKey(text) else { return nil }
        return videos.first { $0.links.contains { linkKey($0) == key } }
    }

    /// A stable key for a link: the platform's video ID when the link has one
    /// ("tiktok:7301…", "youtube:dQw4…", "instagram:C8x…"), otherwise host + path.
    /// Short links (vt.tiktok.com/ZS…) carry no ID, so they match only themselves:
    /// Tools/demo-analyze records the short link next to the full one.
    static func linkKey(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" "),
              let url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed),
              var host = url.host()?.lowercased() else { return nil }
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }

        func after(_ marker: String) -> String? {
            guard let i = parts.firstIndex(of: marker), i + 1 < parts.count else { return nil }
            return parts[i + 1]
        }

        if host == "tiktok.com", let id = after("video") ?? after("photo"), id.allSatisfy(\.isNumber) {
            return "tiktok:\(id)"
        }
        if host == "youtu.be", let id = parts.first {
            return "youtube:\(id)"
        }
        if host.hasSuffix("youtube.com") {
            if let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "v" })?.value {
                return "youtube:\(id)"
            }
            if let id = after("shorts") { return "youtube:\(id)" }
        }
        if host == "instagram.com", let id = after("reel") ?? after("reels") ?? after("p") {
            return "instagram:\(id)"
        }
        return host + "/" + parts.joined(separator: "/")
    }

    // MARK: Files

    /// The bundled video behind a file: the bundled mp4 itself, an upload of the
    /// same bytes, or failing that a video of the same length (within 0.15 s)
    /// when exactly one bundled video has it.
    static func video(forFileAt url: URL) async -> DemoVideo? {
        let library = videos
        guard !library.isEmpty else { return nil }
        let path = url.standardizedFileURL.path
        if let bundled = library.first(where: { $0.videoURL?.standardizedFileURL.path == path }) {
            return bundled
        }
        if let hash = await Task.detached(priority: .userInitiated, operation: { sha256(of: url) }).value,
           let same = library.first(where: { $0.sha256?.lowercased() == hash }) {
            return same
        }
        guard let seconds = try? await AVURLAsset(url: url).load(.duration).seconds, seconds.isFinite else {
            return nil
        }
        let close = library.filter { abs(($0.duration ?? -10) - seconds) < 0.15 }
        return close.count == 1 ? close[0] : nil
    }

    /// Lowercase hex SHA-256, read in 1 MB chunks so a long video never sits in memory.
    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
