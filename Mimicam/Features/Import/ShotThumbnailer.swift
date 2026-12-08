// Thumbnails and the saved reference video for a new project.
// Owner: P2. Task card: Docs/tasks/P2-03.md
//
// One JPEG per shot, cut at the shot's midpoint with AVAssetImageGenerator and
// written to Application Support, so `Shot.thumbnailPath` stays valid after
// the picked video's temporary file is gone.

import AVFoundation
import UIKit

enum ShotThumbnailer {
    /// Folder for one project's files: Application Support/Projects/<id>/.
    static func folder(for projectID: UUID) throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("Projects/\(projectID.uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Copies the picked video next to the project. Bundled videos are referenced in place.
    static func keepReference(_ videoURL: URL, projectID: UUID) throws -> URL {
        if videoURL.path.hasPrefix(Bundle.main.bundlePath) { return videoURL }
        let ext = videoURL.pathExtension.isEmpty ? "mov" : videoURL.pathExtension
        let target = try folder(for: projectID).appendingPathComponent("reference.\(ext)")
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: videoURL, to: target)
        return target
    }

    /// Fills `thumbnailPath` for every shot. A shot whose frame can't be read keeps nil.
    static func addThumbnails(to analysis: VideoAnalysis, videoURL: URL, projectID: UUID) async -> VideoAnalysis {
        var result = analysis
        guard let folder = try? folder(for: projectID) else { return result }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: videoURL))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 600, height: 600)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        for index in result.shots.indices {
            let shot = result.shots[index]
            let midpoint = CMTime(seconds: (shot.start + shot.end) / 2, preferredTimescale: 600)
            guard let cgImage = try? await generator.image(at: midpoint).image,
                  let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8) else { continue }
            let file = folder.appendingPathComponent("shot-\(shot.index).jpg")
            if (try? data.write(to: file, options: .atomic)) != nil {
                result.shots[index].thumbnailPath = file.path
            }
        }
        return result
    }

    /// The video's first frame, shown on the card while Gemini reads it.
    static func firstFrame(of videoURL: URL) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: videoURL))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        guard let cgImage = try? await generator.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
