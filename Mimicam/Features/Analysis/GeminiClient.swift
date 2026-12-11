// Low-level Gemini REST client: upload a video with the Files API, wait until
// Gemini has processed it, then ask for JSON that follows a response schema.
// Owner: P2. Task card: Docs/tasks/P2-01.md
//
// Plain URLSession, no SDK (AGENTS.md: Apple frameworks only).
// The key comes from AppConfig.geminiAPIKey and is sent as a header,
// never in the URL, so it does not end up in logs.

import AVFoundation
import Foundation

enum GeminiError: LocalizedError {
    case missingAPIKey
    case unreadableVideo
    case http(status: Int, message: String)
    case uploadFailed(String)
    case processingFailed(String)
    case processingTimedOut
    case emptyResponse
    case invalidJSON(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "No Gemini API key. Add GEMINI_API_KEY to Config/Secrets.xcconfig."
        case .unreadableVideo:
            return "The video file could not be read."
        case .http(let status, let message):
            return "Gemini returned HTTP \(status): \(message)"
        case .uploadFailed(let detail):
            return "Video upload failed: \(detail)"
        case .processingFailed(let detail):
            return "Gemini could not process the video: \(detail)"
        case .processingTimedOut:
            return "Gemini took too long to process the video."
        case .emptyResponse:
            return "Gemini returned no content."
        case .invalidJSON(let detail):
            return "Gemini's answer did not match the schema: \(detail)"
        }
    }

    /// Errors worth one retry. A missing key or an unreadable file will fail again.
    var isRetryable: Bool {
        switch self {
        case .missingAPIKey, .unreadableVideo:
            return false
        case .http(let status, _):
            return status == 408 || status == 429 || status >= 500
        default:
            return true
        }
    }
}

/// A file uploaded with the Files API.
struct GeminiFile: Decodable {
    let name: String       // "files/abc123"
    let uri: String        // used as file_uri in generateContent
    let mimeType: String
    let state: String?     // PROCESSING, ACTIVE or FAILED
    /// How Gemini should read the video; set by `uploadVideo` from the clip's length.
    var sampling: VideoSampling = .geminiDefault

    private enum CodingKeys: String, CodingKey { case name, uri, mimeType, state }
}

/// How many frames per second Gemini looks at, and how detailed each frame is.
///
/// Gemini samples 1 frame per second by default, so a shot shorter than about
/// 1.5 s often gets one frame and is merged into its neighbor (a 1.3 s walk in
/// the coffee demo video was). Short clips, which is most of TikTok, get more
/// frames. Above 1 fps the frames drop to low resolution (66 instead of 258
/// tokens each), so 4 fps costs about as many tokens as 1 fps did and the
/// analysis time stays about the same.
struct VideoSampling: Equatable {
    var fps: Double
    var lowResolution: Bool

    static let geminiDefault = VideoSampling(fps: 1, lowResolution: false)

    static func forDuration(_ seconds: Double?) -> VideoSampling {
        guard let seconds, seconds > 0 else { return .geminiDefault }
        switch seconds {
        case ...30: return VideoSampling(fps: 4, lowResolution: true)
        case ...60: return VideoSampling(fps: 2, lowResolution: true)
        default: return .geminiDefault
        }
    }
}

final class GeminiClient {
    /// Model used for video analysis. Recorded in Docs/prompts/analyze.md.
    /// Change it here if Google retires it.
    static let defaultModel = "gemini-4-hydrogen"

    private let apiKey: String
    private let model: String
    private let session: URLSession
    private let baseURL = URL(string: "https://generativelanguage.googleapis.com")!

    /// How long to wait for Gemini to finish processing an uploaded video.
    private let processingTimeout: TimeInterval = 180

    /// Fixed sampling for every video, for comparing settings. Nil picks it from the clip's length.
    private let samplingOverride: VideoSampling?

    init(apiKey: String = AppConfig.geminiAPIKey, model: String = GeminiClient.defaultModel,
         samplingOverride: VideoSampling? = nil) {
        self.apiKey = apiKey
        self.model = model
        self.samplingOverride = samplingOverride
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 180    // one request (video generation can take a while)
        config.timeoutIntervalForResource = 300   // upload or generation end to end
        self.session = URLSession(configuration: config)
    }

    // MARK: - Files API

    /// Uploads a local video and waits until Gemini can read it.
    func uploadVideo(at fileURL: URL) async throws -> GeminiFile {
        guard !apiKey.isEmpty else { throw GeminiError.missingAPIKey }
        guard let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 else {
            throw GeminiError.unreadableVideo
        }
        let mimeType = Self.mimeType(for: fileURL)

        // 1. Start a resumable upload and get the upload URL.
        var start = URLRequest(url: baseURL.appending(path: "upload/v1beta/files"))
        start.httpMethod = "POST"
        start.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        start.setValue("resumable", forHTTPHeaderField: "X-Goog-Upload-Protocol")
        start.setValue("start", forHTTPHeaderField: "X-Goog-Upload-Command")
        start.setValue(String(size), forHTTPHeaderField: "X-Goog-Upload-Header-Content-Length")
        start.setValue(mimeType, forHTTPHeaderField: "X-Goog-Upload-Header-Content-Type")
        start.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let startBody: [String: Any] = ["file": ["display_name": fileURL.lastPathComponent]]
        start.httpBody = try JSONSerialization.data(withJSONObject: startBody)
        let (_, startResponse) = try await send(start)
        guard let uploadURLString = startResponse.value(forHTTPHeaderField: "X-Goog-Upload-URL"),
              let uploadURL = URL(string: uploadURLString) else {
            throw GeminiError.uploadFailed("no upload URL in the response")
        }

        // 2. Send the bytes and finalize.
        var upload = URLRequest(url: uploadURL)
        upload.httpMethod = "POST"
        upload.setValue(String(size), forHTTPHeaderField: "Content-Length")
        upload.setValue("0", forHTTPHeaderField: "X-Goog-Upload-Offset")
        upload.setValue("upload, finalize", forHTTPHeaderField: "X-Goog-Upload-Command")
        let (data, response) = try await session.upload(for: upload, fromFile: fileURL)
        try Self.check(response, data: data)

        struct UploadResult: Decodable { let file: GeminiFile }
        guard let uploaded = try? JSONDecoder().decode(UploadResult.self, from: data).file else {
            throw GeminiError.uploadFailed("unexpected upload response")
        }

        // 3. Wait for processing, and pick the frame rate from the clip's length.
        async let active = waitUntilActive(uploaded)
        let duration = try? await AVURLAsset(url: fileURL).load(.duration).seconds
        var file = try await active
        file.sampling = samplingOverride ?? .forDuration(duration.flatMap { $0.isFinite ? $0 : nil })
        return file
    }

    private func waitUntilActive(_ file: GeminiFile) async throws -> GeminiFile {
        var current = file
        let deadline = Date().addingTimeInterval(processingTimeout)
        while current.state != "ACTIVE" {
            if current.state == "FAILED" { throw GeminiError.processingFailed(current.name) }
            if Date() > deadline { throw GeminiError.processingTimedOut }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            var request = URLRequest(url: baseURL.appending(path: "v1beta/\(current.name)"))
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            let (data, _) = try await send(request)
            guard let refreshed = try? JSONDecoder().decode(GeminiFile.self, from: data) else {
                throw GeminiError.processingFailed("unexpected file status response")
            }
            current = refreshed
        }
        return current
    }

    /// Best effort: uploaded files expire on their own, this just tidies up.
    func delete(_ file: GeminiFile) async {
        var request = URLRequest(url: baseURL.appending(path: "v1beta/\(file.name)"))
        request.httpMethod = "DELETE"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        _ = try? await session.data(for: request)
    }

    // MARK: - generateContent

    /// Asks Gemini about an uploaded file and returns the raw JSON text of the answer.
    func generateJSON(file: GeminiFile, prompt: String, schema: [String: Any]) async throws -> Data {
        var video: [String: Any] = ["file_data": ["mime_type": file.mimeType, "file_uri": file.uri]]
        if file.sampling.fps != VideoSampling.geminiDefault.fps {
            video["video_metadata"] = ["fps": file.sampling.fps]
        }
        return try await generateJSON(parts: [video, ["text": prompt]], schema: schema,
                                      lowResolution: file.sampling.lowResolution)
    }

    /// Text-only call, used by plan adaptation (P2-05).
    func generateJSON(prompt: String, schema: [String: Any]) async throws -> Data {
        try await generateJSON(parts: [["text": prompt]], schema: schema)
    }

    private func generateJSON(parts: [[String: Any]], schema: [String: Any],
                              lowResolution: Bool = false) async throws -> Data {
        guard !apiKey.isEmpty else { throw GeminiError.missingAPIKey }
        var request = URLRequest(url: baseURL.appending(path: "v1beta/models/\(model):generateContent"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let content: [String: Any] = ["role": "user", "parts": parts]
        var generationConfig: [String: Any] = [
            "responseMimeType": "application/json",
            "responseSchema": schema,
            "temperature": 0.2,
            // Low thinking keeps a 30-second video well under a minute (PRD:
            // analysis under 60 s). Raise to "medium" if plans get worse.
            "thinkingConfig": ["thinkingLevel": "low"],
        ]
        if lowResolution { generationConfig["mediaResolution"] = "MEDIA_RESOLUTION_LOW" }
        let body: [String: Any] = ["contents": [content], "generationConfig": generationConfig]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await send(request)

        struct Response: Decodable {
            struct Candidate: Decodable {
                struct Content: Decodable {
                    struct Part: Decodable {
                        let text: String?
                        let thought: Bool?
                    }
                    let parts: [Part]?
                }
                let content: Content?
            }
            let candidates: [Candidate]?
        }
        let decoded = try? JSONDecoder().decode(Response.self, from: data)
        let text = decoded?.candidates?.first?.content?.parts?
            .filter { $0.thought != true }
            .compactMap(\.text)
            .joined() ?? ""
        guard !text.isEmpty, let json = text.data(using: .utf8) else { throw GeminiError.emptyResponse }
        return json
    }

    // MARK: - Helpers

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        try Self.check(response, data: data)
        return (data, response as! HTTPURLResponse)
    }

    private static func check(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw GeminiError.http(status: -1, message: "no HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            struct APIError: Decodable { struct Body: Decodable { let message: String? }; let error: Body? }
            let message = (try? JSONDecoder().decode(APIError.self, from: data))?.error?.message
                ?? String(data: data, encoding: .utf8) ?? ""
            throw GeminiError.http(status: http.statusCode, message: message)
        }
    }

    static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mov": return "video/quicktime"
        case "m4v": return "video/x-m4v"
        default: return "video/mp4"
        }
    }
}
