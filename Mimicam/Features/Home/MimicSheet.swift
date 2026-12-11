// Owner: P1. Task card: Docs/tasks/P1-04.md
// Figma: Mimic a shot sheet (151:1095), link pasted (151:1223)
// Keep the type name: the router uses it.
//
// Link import: with DemoMode on, a recognized TikTok, Instagram or YouTube link
// opens its pre-analyzed copy from DemoLibrary when there is one, and the bundled
// demo video otherwise (PRD IM-4), so the demo runs offline. With DemoMode
// off, a TikTok link is resolved on the phone (TikTokLinkResolver reads the TikTok
// page and downloads its MP4), with no server. If that fails, or the link is
// Instagram or YouTube, the sheet says why and keeps the upload row as the fallback.

import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MimicSheet: View {
    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router

    @State private var link = ""
    @State private var clipboardLink: String?
    @State private var pickedItem: PhotosPickerItem?
    @State private var isImporting = false
    @State private var contentHeight: CGFloat = 0
    @State private var linkState: LinkState = .idle

    private var linkIsRecognized: Bool { VideoLink.isRecognized(link) }
    /// Real download from TikTok. DemoMode keeps the offline demo video.
    private var usesResolver: Bool { !AppConfig.isDemoMode }
    /// Shared so the page request and the video download use the same cookies.
    private static let resolver = TikTokLinkResolver()
    private var resolver: TikTokLinkResolver { Self.resolver }

    var body: some View {
        VStack(spacing: DS.Spacing.m) {
            Capsule()
                .fill(DS.Palette.grabber)
                .frame(width: DS.Size.grabber.width, height: DS.Size.grabber.height)
            SheetHeader(title: "Mimic a shot") { router.isMimicSheetPresented = false }
            linkField
            if linkIsRecognized, usesResolver, case .failed(let error) = linkState {
                // DESIGN-GAP: Figma has no state for a link that cannot be downloaded.
                // Plain text with the reason, then the upload row as the fallback.
                Text(error.errorDescription ?? "")
                    .font(DS.Typography.detail)
                    .foregroundStyle(DS.Palette.graphite)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { linkState = .idle; Task { await resolveLink(link) } }
                    .buttonStyle(MimicamButtonStyle(kind: .secondary))
                orDivider
                uploadRow
            } else if linkIsRecognized {
                if usesResolver {
                    DetectedVideoRow(state: linkState)
                } else {
                    DetectedVideoRow(state: .demo, link: link)
                }
                Button(action: breakItDown) {
                    if case .downloading = linkState {
                        // DESIGN-GAP: Figma has no loading state while the video downloads.
                        ProgressView()
                    } else {
                        Text("Break it down")
                    }
                }
                .buttonStyle(MimicamButtonStyle(kind: .signal))
                .disabled(usesResolver && !linkState.isReady)
            } else {
                if link.isEmpty, let clipboardLink {
                    ClipboardSuggestion(link: clipboardLink) { link = clipboardLink }
                }
                // DESIGN-GAP: Figma has no state for text that is not a TikTok,
                // Instagram or YouTube link. The sheet keeps the upload option and
                // shows no Break it down button.
                orDivider
                uploadRow
            }
        }
        .padding(.top, DS.Spacing.sPlus)
        .padding(.horizontal, DS.Spacing.screen)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(.smooth(duration: 0.35), value: linkIsRecognized)
        .animation(.smooth(duration: 0.35), value: linkState)
        .task(id: link) {
            linkState = .idle
            guard usesResolver, linkIsRecognized else { return }
            // Wait for typing to settle before asking the resolver.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await resolveLink(link)
        }
        .presentationDetents([.height(contentHeight + DS.Spacing.sheetBottom)])
        .presentationCornerRadius(DS.Radius.sheet)
        .presentationDragIndicator(.hidden)
        .presentationBackground(DS.Palette.paper)
        .onAppear(perform: readClipboard)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task { await importVideo(item) }
        }
    }

    // MARK: Link field

    private var linkField: some View {
        HStack(spacing: DS.Spacing.sPlus) {
            Image("icon-link")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconLink, height: DS.Size.iconLink)
                .foregroundStyle(link.isEmpty ? DS.Palette.mute : DS.Palette.ink)
            TextField("", text: $link,
                      prompt: Text("Paste a video link").foregroundColor(DS.Palette.mute))
                .font(DS.Typography.rowTitle)
                .foregroundStyle(DS.Palette.ink)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { if linkIsRecognized { breakItDown() } }
            if !link.isEmpty {
                Button { link = "" } label: {
                    Image("icon-x")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconClear, height: DS.Size.iconClear)
                        .foregroundStyle(DS.Palette.ink)
                        .frame(width: DS.Size.clearButton, height: DS.Size.clearButton)
                        .background(DS.Palette.track, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, DS.Spacing.m)
        .padding(.trailing, link.isEmpty ? DS.Spacing.m : DS.Spacing.s)
        .frame(height: DS.Size.buttonHeight)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.field))
        .overlay {
            if !link.isEmpty {
                RoundedRectangle(cornerRadius: DS.Radius.field)
                    .strokeBorder(DS.Palette.ink, lineWidth: DS.Size.fieldBorder)
            }
        }
    }

    // MARK: Or + Upload

    private var orDivider: some View {
        HStack(spacing: DS.Spacing.sm) {
            Rectangle().fill(DS.Palette.line).frame(height: DS.Size.hairline)
            Text("or")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.mute)
            Rectangle().fill(DS.Palette.line).frame(height: DS.Size.hairline)
        }
    }

    private var uploadRow: some View {
        PhotosPicker(selection: $pickedItem, matching: .videos, photoLibrary: .shared()) {
            HStack(spacing: DS.Spacing.row) {
                Image("icon-upload")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconUpload, height: DS.Size.iconUpload)
                    .foregroundStyle(DS.Palette.ink)
                    .frame(width: DS.Size.uploadIcon, height: DS.Size.uploadIcon)
                    .background(DS.Palette.paper, in: RoundedRectangle(cornerRadius: DS.Radius.suggestion))
                VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                    Text("Upload a video")
                        .font(DS.Typography.button)
                        .foregroundStyle(DS.Palette.ink)
                    Text("From Photos or Files")
                        .font(DS.Typography.detail)
                        .foregroundStyle(DS.Palette.mute)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isImporting {
                    // DESIGN-GAP: Figma has no loading state while a picked video is copied.
                    ProgressView()
                } else {
                    Image("icon-chevron")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconLink, height: DS.Size.iconLink)
                        .foregroundStyle(DS.Palette.mute)
                }
            }
            .padding(.leading, DS.Spacing.row)
            .padding(.trailing, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.row)
            .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.row))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isImporting)
    }

    // MARK: Actions

    /// Looks for a web link on the clipboard with pattern detection, then reads it.
    /// iOS may ask the user to allow the paste; if they decline, no suggestion shows.
    private func readClipboard() {
        let board = UIPasteboard.general
        guard board.hasURLs || board.hasStrings else { return }
        Task {
            guard let text = try? await board.detectedValues(for: [\.probableWebURL]).probableWebURL
            else { return }
            clipboardLink = VideoLink.isRecognized(text) ? VideoLink.display(text) : nil
        }
    }

    private func breakItDown() {
        guard usesResolver else { return open(DemoLibrary.video(forLink: link)?.videoURL ?? VideoLink.demoVideoURL) }
        guard case .resolved(let video) = linkState else { return }
        linkState = .downloading(video)
        Task {
            do {
                let file = try await resolver.download(video)
                open(file)
            } catch let error as LinkImportError {
                linkState = .failed(error)
            } catch {
                linkState = .resolved(video)
            }
        }
    }

    /// Asks the resolver to fetch the video behind `text`. Ignores the answer if the
    /// field changed meanwhile.
    private func resolveLink(_ text: String) async {
        linkState = .resolving
        do {
            let video = try await resolver.resolve(text)
            guard text == link else { return }
            linkState = .resolved(video)
        } catch let error as LinkImportError {
            guard text == link else { return }
            linkState = .failed(error)
        } catch {
            // Cancelled because the link changed: the next task takes over.
        }
    }

    private func importVideo(_ item: PhotosPickerItem) async {
        isImporting = true
        defer { isImporting = false; pickedItem = nil }
        // DESIGN-GAP: Figma has no error state for a video that cannot be loaded;
        // the sheet stays open and nothing happens.
        guard let movie = try? await item.loadTransferable(type: PickedMovie.self) else { return }
        open(movie.url)
    }

    private func open(_ url: URL) {
        router.isMimicSheetPresented = false
        router.open(.reading(videoURL: url))
    }
}

// MARK: - Rows

/// Signal-soft banner offering the link found on the clipboard.
private struct ClipboardSuggestion: View {
    let link: String
    let onPaste: () -> Void

    var body: some View {
        Button(action: onPaste) {
            HStack(spacing: DS.Spacing.sPlus) {
                Image("icon-link")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                    .foregroundStyle(DS.Palette.signal)
                VStack(alignment: .leading, spacing: DS.Size.hairline) {
                    Text("From clipboard")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.mute)
                    Text(link)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("Paste")
                    .font(DS.Typography.action)
                    .foregroundStyle(DS.Palette.signal)
            }
            .padding(.leading, DS.Spacing.row)
            .padding(.trailing, DS.Spacing.m)
            .padding(.vertical, DS.Spacing.sPlus)
            .background(DS.Palette.signalSoft, in: RoundedRectangle(cornerRadius: DS.Radius.suggestion))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Where a pasted link is on its way to a video file.
enum LinkState: Equatable {
    case idle
    case demo
    case resolving
    case resolved(ResolvedLinkVideo)
    case downloading(ResolvedLinkVideo)
    case failed(LinkImportError)

    var isReady: Bool {
        if case .resolved = self { return true }
        return false
    }
}

/// The video behind a recognized link: thumbnail, title, length and shot count.
/// In DemoMode a link in DemoLibrary shows its pre-analyzed video; any other recognized
/// link is the bundled demo video, so the row shows the demo's cached analysis. Otherwise it shows what the resolver found; the shot count
/// is unknown until Gemini has read the video, so only the length shows.
private struct DetectedVideoRow: View {
    let state: LinkState
    /// The pasted link, used in DemoMode to find its pre-analyzed video.
    var link: String = ""
    @State private var demoThumbnail: UIImage?
    @State private var analysis = MockData.analysis

    private var video: ResolvedLinkVideo? {
        switch state {
        case .resolved(let v), .downloading(let v): return v
        default: return nil
        }
    }

    private var title: String {
        if state == .demo { return analysis.title }
        // DESIGN-GAP: Figma has no loading state while the link is looked up.
        return video?.title ?? "Getting the video…"
    }

    private var detail: String {
        if state == .demo { return "\(Self.time(analysis.duration)) · \(analysis.shots.count) shots found" }
        guard let video else { return "This can take a few seconds" }
        return video.duration.map { Self.time($0) } ?? "Ready"
    }

    var body: some View {
        HStack(spacing: DS.Spacing.row) {
            thumbnail
                .frame(width: DS.Size.detectedThumb.width, height: DS.Size.detectedThumb.height)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))

            VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                Text(title)
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.ink)
                    .lineLimit(2)
                Text(detail)
                    .font(DS.Typography.detail)
                    .foregroundStyle(DS.Palette.mute)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if state == .demo || video != nil {
                Image("icon-check")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconCheckSmall, height: DS.Size.iconCheckSmall)
                    .foregroundStyle(DS.Palette.paper)
                    .frame(width: DS.Size.marker, height: DS.Size.marker)
                    .background(DS.Palette.ink, in: Circle())
                    .accessibilityHidden(true)
            } else {
                ProgressView()
                    .frame(width: DS.Size.marker, height: DS.Size.marker)
            }
        }
        .accessibilityElement(children: .combine)
        .task(id: state == .demo ? link : nil) {
            guard state == .demo else { return }
            let demo = DemoLibrary.video(forLink: link)
            analysis = (try? demo?.analysis()) ?? MockData.analysis
            demoThumbnail = await Self.firstFrame(of: demo?.videoURL ?? VideoLink.demoVideoURL)
        }
    }

    @ViewBuilder private var thumbnail: some View {
        if state == .demo {
            if let demoThumbnail {
                Image(uiImage: demoThumbnail).resizable().scaledToFill()
            } else {
                DS.Palette.mist
            }
        } else {
            AsyncImage(url: video?.thumbnailURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                DS.Palette.mist
            }
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    static func firstFrame(of url: URL) async -> UIImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        guard let image = try? await generator.image(at: .zero).image else { return nil }
        return UIImage(cgImage: image)
    }
}

// MARK: - Helpers

enum VideoLink {
    private static let hosts = ["tiktok.com", "instagram.com", "youtube.com", "youtu.be"]

    /// True for TikTok, Instagram and YouTube links, with or without https:// and www.
    static func isRecognized(_ text: String) -> Bool {
        guard let host = url(from: text)?.host()?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The link as the sheet shows it: no scheme, no www.
    static func display(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "www."] where s.lowercased().hasPrefix(prefix) {
            s.removeFirst(prefix.count)
        }
        return s
    }

    /// Bundled demo video (Resources/Mocks/demo_candle.mp4, added by P5).
    static var demoVideoURL: URL {
        Bundle.main.url(forResource: "demo_candle", withExtension: "mp4")
            ?? Bundle.main.bundleURL.appendingPathComponent("demo_candle.mp4")
    }

    private static func url(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        return URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed)
    }
}

/// A video picked in Photos, copied into the app's temporary folder.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

#Preview("Mimic a shot sheet") {
    @Previewable @State var router = AppRouter()
    Color.clear
        .sheet(isPresented: .constant(true)) { MimicSheet() }
        .environment(router)
        .environment(\.services, .mock)
}
