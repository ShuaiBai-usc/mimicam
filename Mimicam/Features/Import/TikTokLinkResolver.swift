// Owner: P2 (import). Written for the TikTok link import in the Mimic a shot sheet.
//
// Gets the video behind a pasted TikTok link on the phone itself, with no server:
// 1. Load the TikTok web page (short vm./vt. links redirect to it).
// 2. Read the JSON TikTok embeds in the page for its own player
//    (script __UNIVERSAL_DATA_FOR_REHYDRATION__ › webapp.video-detail › itemStruct).
// 3. Download one of the MP4 addresses listed there. TikTok's CDN only serves them
//    with the cookies the page set and a tiktok.com Referer, which one URLSession
//    with a cookie store gives for free.
//
// TikTok has no official download API and changes its page now and then, so this
// can break. Every failure maps to a LinkImportError whose message points to the
// manual fallback: save the video in TikTok, then upload it.
//
// Foundation only (no UIKit), so the same file can be compiled into a command line
// test: swiftc TikTokLinkResolver.swift main.swift.

import Foundation

/// What a TikTok page says about its video.
struct ResolvedLinkVideo: Equatable {
    let id: String
    let title: String
    let duration: Double?
    let thumbnailURL: URL?
    /// MP4 addresses, best first. Some CDN mirrors fail or return a placeholder,
    /// so the download tries them in order.
    let candidates: [URL]
    let pageURL: URL
}

enum LinkImportError: LocalizedError, Equatable {
    case notTikTok
    case expiredLink
    case notAVideo
    case privateVideo
    case regionBlocked
    case pageChanged
    case offline
    case failed

    var errorDescription: String? {
        switch self {
        case .notTikTok:
            return "Only TikTok links can be imported for now. Save the video, then upload it."
        case .expiredLink:
            return "This TikTok link has expired. Copy it again from TikTok."
        case .notAVideo:
            return "This TikTok link isn't a video. Photo posts can't be imported."
        case .privateVideo:
            return "This video is private. Save it in TikTok, then upload it here."
        case .regionBlocked:
            return "TikTok doesn't show this video in your region. Save it, then upload it."
        case .pageChanged:
            return "Couldn't get this video from TikTok. In TikTok, tap Share › Save video, then upload it here."
        case .offline:
            return "Can't reach TikTok. Check your connection, or upload the video instead."
        case .failed:
            return "Couldn't get this video. In TikTok, tap Share › Save video, then upload it here."
        }
    }
}

struct TikTokLinkResolver {
    /// Desktop Safari: TikTok serves the full page, with the player JSON, to it.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    /// One session for the page and the video, so the CDN sees the page's cookies.
    let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieAcceptPolicy = .always
            config.httpShouldSetCookies = true
            config.timeoutIntervalForRequest = 30
            self.session = URLSession(configuration: config)
        }
    }

    static func isTikTok(_ text: String) -> Bool {
        guard let host = link(from: text)?.host()?.lowercased() else { return false }
        return host == "tiktok.com" || host.hasSuffix(".tiktok.com")
    }

    // MARK: Resolve

    /// Loads the TikTok page and reads the video's details and MP4 addresses.
    func resolve(_ text: String) async throws -> ResolvedLinkVideo {
        guard Self.isTikTok(text), let url = Self.link(from: text) else { throw LinkImportError.notTikTok }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await load(request)
        let pageURL = response.url ?? url
        if pageURL.path.contains("/photo/") { throw LinkImportError.notAVideo }
        // A dead short link lands on the TikTok home page.
        if pageURL.path.isEmpty || pageURL.path == "/" { throw LinkImportError.expiredLink }
        if pageURL.path.hasPrefix("/login") { throw LinkImportError.privateVideo }
        guard let html = String(data: data, encoding: .utf8) else { throw LinkImportError.pageChanged }
        return try Self.parse(html: html, pageURL: pageURL)
    }

    /// Reads the player JSON out of a TikTok page. Separate from the network so it can be tested.
    static func parse(html: String, pageURL: URL) throws -> ResolvedLinkVideo {
        guard let json = scriptJSON(id: "__UNIVERSAL_DATA_FOR_REHYDRATION__", in: html),
              let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let scope = root["__DEFAULT_SCOPE__"] as? [String: Any]
        else { throw LinkImportError.pageChanged }
        // The full page has webapp.video-detail. TikTok's lighter "reflow" page, which
        // it serves to phone browsers, has the same item under another key with only
        // playAddr and downloadAddr; both work.
        guard let detail = (scope["webapp.video-detail"] ?? scope["webapp.reflow.video.detail"]) as? [String: Any]
        else { throw LinkImportError.notAVideo }

        let status = (detail["statusCode"] as? NSNumber)?.intValue ?? 0
        switch status {
        case 0: break
        case 10216, 10222: throw LinkImportError.privateVideo
        case 10204: throw LinkImportError.regionBlocked
        default: throw LinkImportError.failed
        }

        guard let item = (detail["itemInfo"] as? [String: Any])?["itemStruct"] as? [String: Any],
              let video = item["video"] as? [String: Any]
        else { throw LinkImportError.privateVideo }

        let candidates = mp4Candidates(video)
        guard !candidates.isEmpty else { throw LinkImportError.notAVideo }

        let id = item["id"] as? String ?? pageURL.lastPathComponent
        let desc = (item["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let thumb = (video["cover"] as? String) ?? (video["originCover"] as? String)
        return ResolvedLinkVideo(id: id,
                                 title: desc.isEmpty ? "TikTok video" : desc,
                                 duration: (video["duration"] as? NSNumber)?.doubleValue,
                                 thumbnailURL: thumb.flatMap(URL.init(string:)),
                                 candidates: candidates,
                                 pageURL: pageURL)
    }

    /// MP4 addresses, best first: H.264 at the highest bitrate (plays everywhere and
    /// has sound), then the player's default address, then HEVC, then the
    /// watermarked download. Skips bytevc2 (TikTok's own codec, unplayable) and
    /// video-only HEVC streams.
    static func mp4Candidates(_ video: [String: Any]) -> [URL] {
        struct Option { let urls: [String]; let h264: Bool; let bitrate: Int }
        var options: [Option] = []
        for info in video["bitrateInfo"] as? [[String: Any]] ?? [] {
            guard let play = info["PlayAddr"] as? [String: Any],
                  let urls = play["UrlList"] as? [String], !urls.isEmpty else { continue }
            let key = ((play["UrlKey"] as? String) ?? "") + ((info["CodecType"] as? String) ?? "")
            if key.contains("bytevc2") { continue }
            let h264 = key.contains("h264") || key.contains("avc")
            options.append(Option(urls: urls, h264: h264,
                                  bitrate: (info["Bitrate"] as? NSNumber)?.intValue ?? 0))
        }
        options.sort { ($0.h264 ? 1 : 0, $0.bitrate) > ($1.h264 ? 1 : 0, $1.bitrate) }

        var ordered: [String] = options.filter(\.h264).flatMap(\.urls)
        if let play = video["playAddr"] as? String { ordered.append(play) }
        ordered += options.filter { !$0.h264 }.flatMap(\.urls)
            .filter { !$0.contains("/media-video-hvc1/") }
        if let download = video["downloadAddr"] as? String { ordered.append(download) }

        var seen = Set<String>()
        return ordered.compactMap { raw -> URL? in
            let fixed = raw.hasPrefix("//") ? "https:" + raw : raw
            guard seen.insert(fixed).inserted, let url = URL(string: fixed),
                  url.scheme == "https" || url.scheme == "http",
                  url.host() != "www.tiktok.com" else { return nil }
            return url
        }
    }

    // MARK: Download

    /// Downloads the first MP4 address that gives a real video into the temporary folder.
    func download(_ video: ResolvedLinkVideo) async throws -> URL {
        var lastError: LinkImportError = .pageChanged
        // The phone page lists only 1 or 2 addresses and a CDN hiccup now and then
        // fails one, so the whole list gets a second pass.
        for candidate in video.candidates + video.candidates {
            try Task.checkCancellation()
            var request = URLRequest(url: candidate)
            request.timeoutInterval = 60
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("https://www.tiktok.com/", forHTTPHeaderField: "Referer")
            request.setValue("bytes=0-", forHTTPHeaderField: "Range")
            do {
                let (temp, response) = try await session.download(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 || status == 206, Self.looksLikeMP4(temp) else {
                    try? FileManager.default.removeItem(at: temp)
                    continue
                }
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("tiktok-\(video.id)-\(UUID().uuidString.prefix(8))")
                    .appendingPathExtension("mp4")
                try FileManager.default.moveItem(at: temp, to: copy)
                return copy
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                lastError = Self.map(error)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = .failed
            }
        }
        throw lastError
    }

    /// A real MP4 is bigger than a placeholder and starts with an ftyp box.
    static func looksLikeMP4(_ file: URL) -> Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        guard size >= 32 * 1024, let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 12)) ?? Data()
        return head.count == 12 && head[4..<8] == Data("ftyp".utf8)
    }

    // MARK: Helpers

    private func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw LinkImportError.pageChanged
            }
            return (data, response)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw Self.map(error)
        }
    }

    private static func map(_ error: URLError) -> LinkImportError {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
             .cannotConnectToHost, .dnsLookupFailed, .timedOut, .dataNotAllowed:
            return .offline
        default:
            return .failed
        }
    }

    static func link(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        return URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed)
    }

    /// The text of `<script id="…">…</script>`.
    static func scriptJSON(id: String, in html: String) -> String? {
        guard let idRange = html.range(of: "id=\"\(id)\""),
              let open = html.range(of: ">", range: idRange.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex)
        else { return nil }
        return String(html[open.upperBound..<close.lowerBound])
    }
}
