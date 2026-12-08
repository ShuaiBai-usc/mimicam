// Debug-only harness for P2-01 / P2-02: pick a video, run the live analysis
// three times, check that each run decodes into VideoAnalysis, and print the JSON.
// Not part of the app's screens and not routed. Open it from the Xcode canvas:
// select this file, then run the "Live Gemini check" preview.
// Owner: P2.

#if DEBUG
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct GeminiCheckView: View {
    @Environment(\.services) private var services
    @State private var pickerItem: PhotosPickerItem?
    @State private var videoURL: URL?
    @State private var log: [String] = []
    @State private var lastJSON = ""
    @State private var isRunning = false

    var body: some View {
        NavigationStack {
            List {
                Section("Video") {
                    PhotosPicker("Pick a video from Photos", selection: $pickerItem, matching: .videos)
                    if let demo = Bundle.main.url(forResource: "demo_candle", withExtension: "mp4") {
                        Button("Use bundled demo_candle.mp4") { videoURL = demo }
                    }
                    Text(videoURL?.lastPathComponent ?? "No video selected")
                        .foregroundStyle(.secondary)
                }
                Section("Run") {
                    Button(isRunning ? "Running…" : "Analyze 3 times") {
                        Task { await runThreeTimes() }
                    }
                    .disabled(videoURL == nil || isRunning)
                    ForEach(log.indices, id: \.self) { Text(log[$0]).font(.footnote.monospaced()) }
                }
                if !lastJSON.isEmpty {
                    Section("Last result (contract JSON)") {
                        Text(lastJSON).font(.caption2.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Gemini check")
        }
        .onChange(of: pickerItem) { _, item in
            Task { await load(item) }
        }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            if let movie = try await item.loadTransferable(type: GeminiCheckMovie.self) {
                videoURL = movie.url
            }
        } catch {
            log.append("Could not load video: \(error.localizedDescription)")
        }
    }

    private func runThreeTimes() async {
        guard let videoURL else { return }
        isRunning = true
        defer { isRunning = false }
        log = []
        for run in 1...3 {
            let started = Date()
            do {
                let analysis = try await services.analysis.analyze(videoURL: videoURL)
                let seconds = Date().timeIntervalSince(started)
                log.append(String(format: "Run %d ✓ %.0fs · %d shots · \"%@\"", run, seconds, analysis.shots.count, analysis.title))
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                lastJSON = String(data: (try? encoder.encode(analysis)) ?? Data(), encoding: .utf8) ?? ""
                print("[GeminiCheck] run \(run)\n\(lastJSON)")
            } catch {
                log.append("Run \(run) ✗ \(error.localizedDescription)")
                print("[GeminiCheck] run \(run) failed: \(error)")
            }
        }
    }
}

/// A video picked from Photos, copied to a temporary file we can upload.
struct GeminiCheckMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return GeminiCheckMovie(url: copy)
        }
    }
}

#Preview("Live Gemini check") {
    var services = Services.mock
    services.analysis = GeminiAnalysisService()
    return GeminiCheckView()
        .environment(\.services, services)
}

#Preview("Mock") {
    GeminiCheckView()
        .environment(\.services, .mock)
}
#endif
