// Owner: P2 (import). Written for the TikTok link import, see Tools/link-resolver/README.md.
//
// TikTok, Instagram and YouTube have no official download API, so a pasted link is
// sent to the dev resolver (Tools/link-resolver/resolver.py, yt-dlp) that runs on
// a Mac on the same Wi-Fi. It downloads the video; this client copies the MP4 into
// the app's temporary folder, the same place an upload from Photos lands.
//
// The sites change often and block scrapers, so every failure has a message that
// points the user to the manual fallback: save the video, then upload it.

import Foundation

/// What the resolver found behind a link.
struct ResolvedLinkVideo: Equatable {
    let title: String
    let duration: Double?
    let thumbnailURL: URL?
    /// Where the downloaded MP4 can be fetched from the resolver.
    let remoteVideoURL: URL
}

enum LinkImportError: LocalizedError, Equatable {
    case notConfigured
    case serverUnreachable
    case unsupportedLink
    case blocked
    case tooLarge
    case failed

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Link import isn't set up in this build. Save the video, then upload it."
        case .serverUnreachable:
            return "Can't reach the link import server. Start it on your Mac, or save the video and upload it."
        case .unsupportedLink:
            return "This link isn't a TikTok, Instagram or YouTube video."
        case .blocked:
            return "Couldn't get this video. In TikTok, tap Share › Save video, then upload it here."
        case .tooLarge:
            return "This video is too large to import from a link. Save it, then upload it."
        case .failed:
            return "Couldn't get this video. Save it, then upload it here."
        }
    }
}

struct LinkVideoResolver {
    var baseURL: URL? = AppConfig.linkResolverURL
    var session: URLSession = .shared

    /// Asks the resolver to download the video behind `link` and returns its details.
    /// Takes 5 to 30 seconds for a TikTok video.
    func resolve(_ link: String) async throws -> ResolvedLinkVideo {
        guard let baseURL else { throw LinkImportError.notConfigured }
        var request = URLRequest(url: baseURL.appendingPathComponent("resolve"))
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["url": link.trimmingCharacters(in: .whitespacesAndNewlines)])

        let (data, response) = try await send(request)
        guard let http = response as? HTTPURLResponse else { throw LinkImportError.failed }
        guard http.statusCode == 200 else {
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            switch code {
            case "unsupported_link": throw LinkImportError.unsupportedLink
            case "blocked": throw LinkImportError.blocked
            case "too_large": throw LinkImportError.tooLarge
            default: throw LinkImportError.failed
            }
        }
        guard let body = try? JSONDecoder().decode(ResolveBody.self, from: data),
              let video = URL(string: body.video, relativeTo: baseURL)?.absoluteURL
        else { throw LinkImportError.failed }
        return ResolvedLinkVideo(title: body.title ?? "Video",
                                 duration: body.duration,
                                 thumbnailURL: body.thumbnail.flatMap(URL.init(string:)),
                                 remoteVideoURL: video)
    }

    /// Copies the resolved MP4 into the app's temporary folder.
    func download(_ video: ResolvedLinkVideo) async throws -> URL {
        var request = URLRequest(url: video.remoteVideoURL)
        request.timeoutInterval = 120
        let temp: URL
        let response: URLResponse
        do {
            (temp, response) = try await session.download(for: request)
        } catch {
            throw Self.map(error)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LinkImportError.failed }
        // Some TikTok mirrors serve a tiny placeholder; the resolver filters those,
        // and this is the last check before the file reaches Reading.
        let size = (try? FileManager.default.attributesOfItem(atPath: temp.path)[.size] as? Int) ?? 0
        guard size >= 32 * 1024 else { throw LinkImportError.blocked }
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")
        do {
            try FileManager.default.moveItem(at: temp, to: copy)
        } catch {
            throw LinkImportError.failed
        }
        return copy
    }

    private func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw Self.map(error)
        }
    }

    private static func map(_ error: Error) -> Error {
        if error is CancellationError { return error }
        guard let urlError = error as? URLError else { return LinkImportError.failed }
        switch urlError.code {
        case .cancelled: return CancellationError()
        case .cannotConnectToHost, .cannotFindHost, .notConnectedToInternet,
             .networkConnectionLost, .dnsLookupFailed, .appTransportSecurityRequiresSecureConnection:
            return LinkImportError.serverUnreachable
        case .timedOut: return LinkImportError.blocked
        default: return LinkImportError.failed
        }
    }

    private struct ResolveBody: Decodable {
        let title: String?
        let duration: Double?
        let thumbnail: String?
        let video: String
    }

    private struct ErrorBody: Decodable {
        let error: String
    }
}
