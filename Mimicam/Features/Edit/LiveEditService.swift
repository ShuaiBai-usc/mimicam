// Builds the user's version and saves it to Photos.
// Owner: P5. Task cards: Docs/tasks/P5-05.md (build), P5-06.md (export)
//
// The edit follows the reference's cut points: each shot plays for exactly its length
// in the original, from the kept take when there is one, and from the original clip
// otherwise. The edit has the original's shape (portrait, landscape or square, 1080 on
// the short side). Every piece is first rendered to that size, so clips from different
// phones and orientations line up, then the pieces are joined in shot order. Each piece
// carries the original's sound from the same moment, so a project made from only some
// of the shots still has its sound in sync.

import AVFoundation
import CoreImage
import Photos

final class LiveEditService: EditService {
    /// Without any video to take the shape from: portrait 1080p, the shape of the Figma player.
    static let defaultRenderSize = CGSize(width: 1080, height: 1920)
    /// Short side of the edit.
    static let shortSide: CGFloat = 1080

    enum EditError: Error {
        case nothingToEdit
        case exportFailed
        case photosAccessDenied
    }

    func build(project: Project) async throws -> URL {
        let reference = project.referenceVideoPath.map { URL(fileURLWithPath: $0) }
            .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        let folder = try Self.workFolder(for: project.id)
        let firstTake = project.analysis.shots.lazy.compactMap { Self.keptTake(for: $0, in: project) }.first
        let size = await Self.renderSize(for: reference ?? firstTake.map { URL(fileURLWithPath: $0.videoPath) })

        /// Each piece with the second of the original its sound starts at.
        var pieces: [(url: URL, soundFrom: Double)] = []
        for shot in project.analysis.shots {
            if let take = Self.keptTake(for: shot, in: project) {
                let url = URL(fileURLWithPath: take.videoPath)
                let length = min(shot.duration, await Self.duration(of: url))
                if length > 0 {
                    pieces.append((try await Self.renderPiece(of: url, from: 0, length: length,
                                                              to: folder.appendingPathComponent("\(shot.index)-take.mp4"), size: size),
                                   shot.start))
                }
                // A take shorter than its shot: the original fills the rest, so the cuts stay put.
                if let reference, shot.duration - length > 0.05 {
                    pieces.append((try await Self.renderPiece(of: reference, from: shot.start + length,
                                                              length: shot.duration - length,
                                                              to: folder.appendingPathComponent("\(shot.index)-rest.mp4"), size: size),
                                   shot.start + length))
                }
            } else if let reference {
                pieces.append((try await Self.renderPiece(of: reference, from: shot.start, length: shot.duration,
                                                          to: folder.appendingPathComponent("\(shot.index)-original.mp4"), size: size),
                               shot.start))
            }
            // DESIGN-GAP: no take and no reference video (the demo video is not bundled yet):
            // the shot is left out rather than shown as black.
        }
        guard !pieces.isEmpty else { throw EditError.nothingToEdit }
        return try await Self.join(pieces, sound: reference,
                                   to: folder.appendingPathComponent("edit-\(Int(Date().timeIntervalSince1970)).mp4"))
    }

    func exportToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw EditError.photosAccessDenied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    // MARK: Pieces

    static func keptTake(for shot: Shot, in project: Project) -> Take? {
        project.takes.last { $0.shotID == shot.id && $0.isKept }
    }

    static func duration(of url: URL) async -> Double {
        let seconds = (try? await AVURLAsset(url: url).load(.duration))?.seconds ?? 0
        return seconds.isFinite ? max(0, seconds) : 0
    }

    /// The edit's size: the shape of `source` as it is shown (rotation applied), 1080 on the short side.
    static func renderSize(for source: URL?) async -> CGSize {
        guard let source, let track = try? await AVURLAsset(url: source).loadTracks(withMediaType: .video).first,
              let natural = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform)
        else { return defaultRenderSize }
        let shown = natural.applying(transform)
        let width = abs(shown.width), height = abs(shown.height)
        guard width > 0, height > 0 else { return defaultRenderSize }
        let scale = shortSide / min(width, height)
        func even(_ v: CGFloat) -> CGFloat { (v * scale / 2).rounded() * 2 }
        return CGSize(width: even(width), height: even(height))
    }

    /// One shot's clip at `size`, without sound. A clip close to the edit's shape fills it
    /// (cropping the edges a little); a clip of a very different shape, such as a portrait
    /// take for a landscape original, fits inside it on black instead of losing most of the picture.
    static func renderPiece(of source: URL, from start: Double, length: Double, to output: URL,
                            size: CGSize) async throws -> URL {
        let asset = AVURLAsset(url: source)
        let composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            let image = request.sourceImage
            let extent = image.extent
            let clipShape = extent.width / extent.height, editShape = size.width / size.height
            let similar = max(clipShape, editShape) / min(clipShape, editShape) < 1.3
            let scale = similar ? max(size.width / extent.width, size.height / extent.height)
                                : min(size.width / extent.width, size.height / extent.height)
            let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let dx = (size.width - scaled.extent.width) / 2 - scaled.extent.minX
            let dy = (size.height - scaled.extent.height) / 2 - scaled.extent.minY
            let frame = CGRect(origin: .zero, size: size)
            let filled = scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy))
                .composited(over: CIImage(color: .black).cropped(to: frame))
                .cropped(to: frame)
            request.finish(with: filled, context: nil)
        }
        composition.renderSize = size
        composition.frameDuration = CMTime(value: 1, timescale: 30)

        let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                duration: CMTime(seconds: length, preferredTimescale: 600))
        return try await export(asset, videoComposition: composition, timeRange: range, withSound: false, to: output)
    }

    /// Joins the pieces in order. Under each piece runs the original's sound from `soundFrom`
    /// for the piece's length; for a project with every shot this is the original's sound unbroken.
    static func join(_ pieces: [(url: URL, soundFrom: Double)], sound: URL?, to output: URL) async throws -> URL {
        let composition = AVMutableComposition()
        guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw EditError.exportFailed }
        // The source assets must outlive the export: a composition only points into them.
        var sources: [AVURLAsset] = []
        var cursor = CMTime.zero
        /// Where each piece sits in the edit, and where its sound starts in the original.
        var placed: [(at: CMTime, length: CMTime, soundFrom: CMTime)] = []
        for piece in pieces {
            let asset = AVURLAsset(url: piece.url)
            sources.append(asset)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { continue }
            let length = try await asset.load(.duration)
            try video.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: track, at: cursor)
            placed.append((cursor, length, CMTime(seconds: piece.soundFrom, preferredTimescale: 600)))
            cursor = cursor + length
        }
        if let sound {
            let asset = AVURLAsset(url: sound)
            sources.append(asset)
            if let track = try? await asset.loadTracks(withMediaType: .audio).first,
               let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let available = try await asset.load(.duration)
                var inserted = false
                for piece in placed where piece.soundFrom < available {
                    let length = CMTimeMinimum(piece.length, available - piece.soundFrom)
                    if (try? audio.insertTimeRange(CMTimeRange(start: piece.soundFrom, duration: length),
                                                   of: track, at: piece.at)) != nil {
                        inserted = true
                    }
                }
                if !inserted { composition.removeTrack(audio) }
            }
        }
        let url = try await export(composition, videoComposition: nil, timeRange: nil, withSound: true, to: output)
        withExtendedLifetime(sources) {}
        return url
    }

    static func export(_ asset: AVAsset, videoComposition: AVVideoComposition?, timeRange: CMTimeRange?,
                       withSound: Bool, to output: URL) async throws -> URL {
        try? FileManager.default.removeItem(at: output)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality)
        else { throw EditError.exportFailed }
        session.videoComposition = videoComposition
        if let timeRange { session.timeRange = timeRange }
        if !withSound { session.audioMix = nil }
        if #available(iOS 18, *) {
            try await session.export(to: output, as: .mp4)
        } else {
            session.outputURL = output
            session.outputFileType = .mp4
            await session.export()
            guard session.status == .completed else { throw session.error ?? EditError.exportFailed }
        }
        return output
    }

    static func workFolder(for projectID: UUID) throws -> URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("edits/\(projectID.uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
