// Auto edit: the user's version on the original's cuts, AI enhance, Export.
// Owner: P5. Task cards: Docs/tasks/P5-05.md, P5-06.md
// Figma: Auto edit (54:671), Edit playing (74:1403), AI enhance (74:1254), Exported (74:1176)

import AVFoundation
import AVKit
import SwiftUI

struct AutoEditView: View {
    let projectID: UUID
    /// Back to Project progress.
    let onBack: () -> Void

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var project: Project?
    @State private var editURL: URL?
    @State private var buildFailed = false
    @State private var player = AVPlayer()
    @State private var isPlaying = false
    @State private var time: Double = 0
    @State private var duration: Double = 0
    @State private var enhance = EditEnhance(segments: [])
    @State private var options = EnhanceOptions.off
    @State private var draftOptions = EnhanceOptions()
    @State private var isEnhancePresented = false
    @State private var isExporting = false
    @State private var exportedURL: URL?
    @State private var isExportedPresented = false
    @State private var exportError: String?
    @State private var timeObserver: Any?
    /// One frame from the middle of each shot in the built edit, for the timeline.
    @State private var tiles: [UIImage] = []
    @State private var isMeasuring = true
    /// Size of the built edit; the player takes its shape.
    @State private var editSize = LiveEditService.defaultRenderSize

    private var shots: [Shot] { project?.analysis.shots ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let editURL {
                content(editURL)
            } else if buildFailed {
                // DESIGN-GAP: no error state in Figma.
                Spacer()
                Text("Nothing to edit yet: film a shot first.")
                    .font(DS.Typography.subtitle)
                    .foregroundStyle(DS.Palette.paperMuted)
                Spacer()
            } else {
                // DESIGN-GAP: no loading state in Figma while the edit builds.
                Spacer()
                ProgressView().tint(DS.Palette.paper)
                Spacer()
            }
        }
        .background(DS.Palette.ink.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .onDisappear { stopObserving() }
        .mimicamSheet(isPresented: $isEnhancePresented, height: Layout.enhanceSheetHeight) {
            EnhanceSheet(options: $draftOptions, canMatch: !enhance.segments.isEmpty,
                         onClose: { isEnhancePresented = false },
                         onApply: {
                             isEnhancePresented = false
                             Task { await apply(draftOptions) }
                         })
        }
        .mimicamSheet(isPresented: $isExportedPresented, height: Layout.exportedSheetHeight) {
            if let exportedURL {
                ExportedSheet(url: exportedURL, duration: duration,
                              resolution: "\(Int(min(editSize.width, editSize.height)))p") { isExportedPresented = false }
            }
        }
        .alert("Couldn't save to Photos", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
    }

    // MARK: Nav bar

    private var navBar: some View {
        HStack {
            DarkIconButton(icon: "icon-back", label: "Back", action: onBack)
            Spacer()
            if let editURL {
                ShareLink(item: editURL) { DarkIconButton.label(icon: "icon-share") }
                    .accessibilityLabel("Share")
            }
        }
        .overlay {
            Text("Edit").font(DS.Typography.navTitle).foregroundStyle(DS.Palette.paper)
        }
        .frame(height: DS.Size.navBarHeight)
        .padding(.horizontal, DS.Spacing.screen)
    }

    // MARK: Player, scrubber, timeline

    private func content(_ url: URL) -> some View {
        VStack(spacing: 0) {
            ZStack {
                VideoPlayerLayer(player: player)
                Button { togglePlay() } label: {
                    Image(isPlaying ? "icon-pause" : "icon-play")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.icon, height: DS.Size.icon)
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: Layout.playButton, height: Layout.playButton)
                        .background(DS.Palette.scrimSoft, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
            }
            .frame(width: playerSize.width, height: playerSize.height)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
            .padding(.top, DS.Spacing.s)

            scrubber.padding(.top, DS.Spacing.m)
            timeline.padding(.top, DS.Spacing.sm)

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    draftOptions = options.isOn ? options : EnhanceOptions()
                    isEnhancePresented = true
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Image("icon-sparkle").renderingMode(.template).resizable()
                            .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                        Text("AI enhance").font(DS.Typography.action)
                    }
                    .foregroundStyle(DS.Palette.signal)
                    .padding(.horizontal, DS.Spacing.m)
                    .frame(height: Layout.pillHeight)
                    .background(DS.Palette.signal.opacity(0.18), in: Capsule())
                }
                .buttonStyle(.plain)
                // Enabled once each take's color is measured against the original.
                .disabled(isMeasuring)
                .opacity(isMeasuring ? 0.5 : 1)
                // Undo: back to the edit without enhance.
                DarkIconButton(icon: "icon-undo", label: "Undo enhance") { Task { await apply(.off) } }
                    .disabled(!options.isOn)
                    .opacity(options.isOn ? 1 : 0.5)
            }
            .padding(.top, DS.Spacing.m)

            Spacer(minLength: 0)
            Button(isExporting ? "Exporting…" : "Export") { Task { await export() } }
                .buttonStyle(MimicamButtonStyle(kind: .signal))
                .disabled(isExporting)
                .padding(.horizontal, DS.Spacing.screen)
            Button("Save to project") { saveToProject() }
                .font(DS.Typography.action)
                .foregroundStyle(DS.Palette.paper)
                .frame(height: Layout.textButtonHeight)
                .padding(.bottom, DS.Spacing.xs)
        }
    }

    private var scrubber: some View {
        HStack(spacing: DS.Spacing.sm) {
            Text(Self.clock(time)).monospacedDigit()
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.Palette.paperFaded)
                    Capsule().fill(DS.Palette.paper)
                        .frame(width: duration > 0 ? proxy.size.width * min(1, time / duration) : 0)
                }
                .frame(height: Layout.scrubberHeight)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    seek(to: max(0, min(1, value.location.x / proxy.size.width)) * duration)
                })
            }
            .frame(height: Layout.scrubberTouch)
            Text(Self.clock(duration)).monospacedDigit()
        }
        .font(DS.Typography.detail)
        .foregroundStyle(DS.Palette.paperMuted)
        .padding(.horizontal, DS.Spacing.screen)
    }

    /// One tile per shot in shot order; the shot under the playhead has the white frame.
    private var timeline: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                Button { seek(to: startTime(of: index)) } label: {
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: Layout.tileHeight)
                        .overlay {
                            if index < tiles.count {
                                Image(uiImage: tiles[index]).resizable().scaledToFill()
                            } else {
                                ShotThumbnail(path: shot.thumbnailPath)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous))
                        .overlay {
                            if index == currentShotIndex {
                                RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous)
                                    .strokeBorder(DS.Palette.paper, lineWidth: Layout.tileBorder)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shot \(shot.index)")
                .accessibilityAddTraits(index == currentShotIndex ? .isSelected : [])
            }
        }
        .padding(.horizontal, DS.Spacing.screen)
    }

    /// Figma's 9:16 player for a portrait edit; a wider edit uses the screen width at its own shape.
    private var playerSize: CGSize {
        guard editSize.width > editSize.height * 0.8 else { return Layout.player }
        let width = Layout.wideWidth
        return CGSize(width: width, height: width * editSize.height / editSize.width)
    }

    // MARK: Timing

    private func startTime(of index: Int) -> Double {
        shots.prefix(index).map(\.duration).reduce(0, +)
    }

    private var currentShotIndex: Int {
        var end = 0.0
        for (index, shot) in shots.enumerated() {
            end += shot.duration
            if time < end { return index }
        }
        return max(0, shots.count - 1)
    }

    /// A frame from the middle of every shot, as it appears in the built edit.
    static func tiles(of url: URL, shots: [Shot]) async -> [UIImage] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 200, height: 200)
        var start = 0.0
        var images: [UIImage] = []
        for shot in shots {
            let time = CMTime(seconds: start + shot.duration / 2, preferredTimescale: 600)
            start += shot.duration
            guard let image = try? await generator.image(at: time).image else { return images }
            images.append(UIImage(cgImage: image))
        }
        return images
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Actions

    private func load() async {
        project = await services.store.loadAll().first { $0.id == projectID }
        guard let project else { buildFailed = true; return }
        do {
            let url = try await services.edit.build(project: project)
            editURL = url
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            duration = await LiveEditService.duration(of: url)
            editSize = await LiveEditService.renderSize(for: url)
            observe()
            tiles = await Self.tiles(of: url, shots: project.analysis.shots)
            enhance = await EditEnhance.measure(project: project)
            isMeasuring = false
        } catch {
            buildFailed = true
        }
    }

    private func apply(_ newOptions: EnhanceOptions) async {
        guard let editURL else { return }
        options = newOptions
        let asset = AVURLAsset(url: editURL)
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = try? await enhance.videoComposition(for: asset, options: newOptions)
        let resume = player.currentTime()
        player.replaceCurrentItem(with: item)
        await player.seek(to: resume, toleranceBefore: .zero, toleranceAfter: .zero)
        if isPlaying { player.play() }
    }

    private func export() async {
        guard let editURL else { return }
        isExporting = true
        defer { isExporting = false }
        do {
            var output = editURL
            let asset = AVURLAsset(url: editURL)
            if let composition = try await enhance.videoComposition(for: asset, options: options) {
                output = try await LiveEditService.export(asset, videoComposition: composition, timeRange: nil, withSound: true,
                                                          to: editURL.deletingLastPathComponent()
                                                              .appendingPathComponent("enhanced-\(Int(Date().timeIntervalSince1970)).mp4"))
            }
            try await services.edit.exportToPhotos(output)
            exportedURL = output
            isExportedPresented = true
        } catch {
            exportError = "Check that mimicam may add to Photos in Settings, then try again."
        }
    }

    /// The project already holds every kept take; Save to project returns to Home with it saved.
    private func saveToProject() {
        guard var updated = project else { return }
        updated.updatedAt = Date()
        let saved = updated
        Task {
            await services.store.save(saved)
            router.popToRoot()
        }
    }

    private func togglePlay() {
        if isPlaying {
            player.pause()
        } else {
            if duration > 0, time >= duration - 0.05 { player.seek(to: .zero) }
            player.play()
        }
        isPlaying.toggle()
    }

    private func seek(to seconds: Double) {
        time = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func observe() {
        stopObserving()
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
                                                      queue: .main) { current in
            let seconds = current.seconds
            Task { @MainActor in
                time = seconds.isFinite ? seconds : 0
                if duration > 0, time >= duration - 0.05, isPlaying { isPlaying = false }
            }
        }
    }

    private func stopObserving() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.pause()
    }

    // TOKEN-REQUEST (P1): read from 54:671.
    private enum Layout {
        static let player = CGSize(width: 222, height: 394)
        static let wideWidth: CGFloat = 345
        static let playButton: CGFloat = 52
        static let scrubberHeight: CGFloat = 3
        static let scrubberTouch: CGFloat = 24
        static let tileHeight: CGFloat = 62
        static let tileBorder: CGFloat = 2
        static let pillHeight: CGFloat = 44
        static let textButtonHeight: CGFloat = 46
        static let enhanceSheetHeight: CGFloat = 470
        static let exportedSheetHeight: CGFloat = 380
    }
}

// MARK: - Player layer

private struct VideoPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - Dark icon button (54:671)

/// The round nav and undo buttons on the dark Edit screen: white icon on a dark gray circle.
/// DesignSystem's IconButton is the light (Mist) version.
private struct DarkIconButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Self.label(icon: icon) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }

    static func label(icon: String) -> some View {
        Image(icon)
            .renderingMode(.template)
            .resizable()
            .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
            .foregroundStyle(DS.Palette.paper)
            .frame(width: DS.Size.navButton, height: DS.Size.navButton)
            .background(DS.Palette.night, in: Circle())
            .overlay(Circle().strokeBorder(DS.Palette.paperFaded.opacity(0.4), lineWidth: DS.Size.hairline))
    }
}
