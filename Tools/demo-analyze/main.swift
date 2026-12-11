// demo-analyze: runs the app's real Gemini analysis on a reference video, on a Mac,
// and bundles the result for DemoMode (Mimicam/Features/Analysis/DemoLibrary.swift).
//
// Built by Tools/demo-analyze/run.sh together with the app's own AnalysisPrompt.swift
// and GeminiClient.swift, so the prompt, schema, model and thinking level are exactly
// the ones the app sends. See run.sh for usage.

import AVFoundation
import CryptoKit
import Foundation

// MARK: - Arguments

struct Options {
    var slug = ""
    var video: URL?
    var links: [String] = []
    var model = GeminiClient.defaultModel
    var repo = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func parse() -> Options {
    var o = Options()
    var args = CommandLine.arguments.dropFirst()
    func value(_ flag: String) -> String {
        guard let v = args.popFirst() else { fail("\(flag) needs a value") }
        return v
    }
    while let arg = args.popFirst() {
        switch arg {
        case "--slug": o.slug = value(arg)
        case "--video": o.video = URL(fileURLWithPath: (value(arg) as NSString).expandingTildeInPath)
        case "--link": o.links.append(value(arg))
        case "--model": o.model = value(arg)
        case "--repo": o.repo = URL(fileURLWithPath: value(arg))
        default: fail("unknown argument \(arg)")
        }
    }
    guard o.slug.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil else {
        fail("--slug is required: lowercase letters, digits and dashes, e.g. --slug candle")
    }
    guard o.video != nil || !o.links.isEmpty else { fail("give --video FILE, --link URL, or both") }
    return o
}

// MARK: - Key

/// GEMINI_API_KEY from the environment, else from Config/Secrets.xcconfig,
/// else from Config/Base.xcconfig (some machines keep it there uncommitted).
func apiKey(repo: URL) -> String {
    if let env = ProcessInfo.processInfo.environment["GEMINI_API_KEY"], !env.isEmpty { return env }
    for name in ["Config/Secrets.xcconfig", "Config/Base.xcconfig"] {
        guard let text = try? String(contentsOf: repo.appending(path: name), encoding: .utf8) else { continue }
        for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == "GEMINI_API_KEY", !parts[1].isEmpty,
               parts[1] != "paste-your-key-here", !parts[1].hasPrefix("$(") {
                return parts[1]
            }
        }
    }
    fail("no GEMINI_API_KEY in the environment, Config/Secrets.xcconfig or Config/Base.xcconfig")
}

// MARK: - Links

/// Short TikTok links (vt./vm.tiktok.com) redirect to the full /video/<id> page.
/// The full link is added next to the short one, so DemoLibrary matches both.
func expandShortLink(_ link: String) async -> String? {
    guard let url = URL(string: link.contains("://") ? link : "https://" + link),
          let host = url.host()?.lowercased(),
          host == "vt.tiktok.com" || host == "vm.tiktok.com" else { return nil }
    var request = URLRequest(url: url)
    request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                     forHTTPHeaderField: "User-Agent")
    guard let (_, response) = try? await URLSession.shared.data(for: request),
          let final = response.url, final.path.contains("/video/") else { return nil }
    var parts = URLComponents(url: final, resolvingAgainstBaseURL: false)
    parts?.query = nil
    return parts?.url?.absoluteString
}

#if TIKTOK_RESOLVER
/// Downloads the video behind a TikTok link with the app's own resolver (PR 33).
func download(_ link: String) async throws -> (URL, String) {
    let resolver = TikTokLinkResolver()
    let video = try await resolver.resolve(link)
    return (try await resolver.download(video), video.pageURL.absoluteString)
}
#endif

// MARK: - Library file

func updateManifest(at url: URL, with entry: [String: Any]) throws {
    var root: [String: Any] = ["videos": []]
    if let data = try? Data(contentsOf: url),
       let existing = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
        root = existing
    }
    var videos = (root["videos"] as? [[String: Any]]) ?? []
    videos.removeAll { ($0["slug"] as? String) == (entry["slug"] as? String) }
    videos.append(entry)
    videos.sort { ($0["slug"] as? String ?? "") < ($1["slug"] as? String ?? "") }
    root["videos"] = videos
    let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try (out + Data("\n".utf8)).write(to: url)
}

func sha256(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

// MARK: - Run

let options = parse()
let key = apiKey(repo: options.repo)
let demos = options.repo.appending(path: "Mimicam/Resources/Demos")
try FileManager.default.createDirectory(at: demos, withIntermediateDirectories: true)

var links = options.links
for link in options.links {
    if let full = await expandShortLink(link), !links.contains(full) { links.append(full) }
}

var source = options.video
if source == nil {
    #if TIKTOK_RESOLVER
    print("Downloading \(options.links[0]) …")
    do {
        let (file, page) = try await download(options.links[0])
        source = file
        if !links.contains(page) { links.append(page) }
    } catch {
        fail("couldn't download the link (\(error.localizedDescription)). Save the video and pass --video FILE.")
    }
    #else
    fail("this build can't download links (TikTokLinkResolver.swift isn't on this branch). Save the video and pass --video FILE.")
    #endif
}
guard let source, FileManager.default.fileExists(atPath: source.path) else { fail("video file not found") }

let videoOut = demos.appending(path: "demo-\(options.slug).mp4")
if source.standardizedFileURL != videoOut.standardizedFileURL {
    try? FileManager.default.removeItem(at: videoOut)
    try FileManager.default.copyItem(at: source, to: videoOut)
}
let bytes = (try? videoOut.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
if bytes > 30_000_000 {
    print("warning: the video is \(bytes / 1_000_000) MB. Consider trimming it before it goes into git.")
}

print("Analyzing with \(options.model) …")
let client = GeminiClient(apiKey: key, model: options.model)
let t0 = Date()
let file = try await client.uploadVideo(at: videoOut)
let t1 = Date()
let json: Data
do {
    json = try await client.generateJSON(file: file, prompt: AnalysisPrompt.text, schema: AnalysisPrompt.schema)
} catch {
    await client.delete(file)
    fail(error.localizedDescription)
}
let t2 = Date()
await client.delete(file)

guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
      let shots = object["shots"] as? [[String: Any]] else {
    fail("Gemini's answer isn't the expected JSON:\n\(String(decoding: json, as: UTF8.self))")
}
let pretty = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
try (pretty + Data("\n".utf8)).write(to: demos.appending(path: "demo-\(options.slug).json"))

let duration = try await AVURLAsset(url: videoOut).load(.duration).seconds
let entry: [String: Any] = [
    "slug": options.slug,
    "links": links,
    "sha256": try sha256(of: videoOut),
    "duration": (duration * 1000).rounded() / 1000,
]
try updateManifest(at: demos.appending(path: "demo_library.json"), with: entry)

print("""

\(object["title"] as? String ?? "?") · \(String(format: "%.1f", duration)) s · \(shots.count) shots
""")
for shot in shots {
    print(String(format: "  %2d  %5.1f–%5.1f s  ", shot["index"] as? Int ?? 0,
                 shot["start"] as? Double ?? 0, shot["end"] as? Double ?? 0) + (shot["summary"] as? String ?? ""))
}
print("""

Upload + processing: \(String(format: "%.1f", t1.timeIntervalSince(t0))) s
Generation:          \(String(format: "%.1f", t2.timeIntervalSince(t1))) s

Wrote Mimicam/Resources/Demos/demo-\(options.slug).mp4, demo-\(options.slug).json and demo_library.json.
Links that open it in DemoMode:
""")
links.forEach { print("  \($0)") }
