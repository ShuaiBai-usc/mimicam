// AI enhance: pulls each kept take's color and light toward the same shot in the original.
// Owner: P5. Task card: Docs/tasks/P5-06.md
// Figma: AI enhance (74:1254)
//
// For every shot with a kept take, the average color of the take and of the original
// shot are measured (Core Image area average over a few frames). Match color moves the
// take's color balance toward the original, Balance light its brightness. The result
// is a video composition: Edit plays the enhanced version at once, and Export renders it.

import AVFoundation
import CoreImage

struct EnhanceOptions: Equatable {
    var matchColor = true
    var balanceLight = true

    var isOn: Bool { matchColor || balanceLight }
    static let off = EnhanceOptions(matchColor: false, balanceLight: false)
}

struct EditEnhance {
    /// One correction per kept take, for the seconds it covers in the built edit.
    struct Segment {
        let range: ClosedRange<Double>
        /// Per-channel gain that moves the take's average color to the original's (luminance kept).
        let color: SIMD3<Double>
        /// Brightness gain that moves the take's average light to the original's.
        let light: Double
    }

    let segments: [Segment]

    /// Gains are kept within this range so one odd frame cannot wreck a shot.
    static let gainLimit = 0.6...1.6

    /// Measures every shot with a kept take. Without the original video there is nothing to match.
    static func measure(project: Project) async -> EditEnhance {
        guard let path = project.referenceVideoPath, FileManager.default.fileExists(atPath: path) else {
            return EditEnhance(segments: [])
        }
        let reference = URL(fileURLWithPath: path)
        var segments: [Segment] = []
        var cursor = 0.0
        for shot in project.analysis.shots {
            defer { cursor += shot.duration }
            guard let take = LiveEditService.keptTake(for: shot, in: project) else { continue }
            let takeURL = URL(fileURLWithPath: take.videoPath)
            let length = min(shot.duration, await LiveEditService.duration(of: takeURL))
            guard length > 0,
                  let original = await averageColor(of: reference, from: shot.start, to: shot.end),
                  let mine = await averageColor(of: takeURL, from: 0, to: length)
            else { continue }
            segments.append(gains(range: cursor...(cursor + length), take: mine, original: original))
        }
        return EditEnhance(segments: segments)
    }

    static func gains(range: ClosedRange<Double>, take: SIMD3<Double>, original: SIMD3<Double>) -> Segment {
        func luma(_ c: SIMD3<Double>) -> Double { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }
        func clamp(_ v: Double) -> Double { min(gainLimit.upperBound, max(gainLimit.lowerBound, v)) }
        let takeLuma = max(luma(take), 0.01), originalLuma = max(luma(original), 0.01)
        // Color: match each channel relative to its own brightness, so color and light stay separate.
        let color = SIMD3(clamp((original.x / originalLuma) / max(take.x / takeLuma, 0.01)),
                          clamp((original.y / originalLuma) / max(take.y / takeLuma, 0.01)),
                          clamp((original.z / originalLuma) / max(take.z / takeLuma, 0.01)))
        return Segment(range: range, color: color, light: clamp(originalLuma / takeLuma))
    }

    /// The edit with `options` applied, for playback and for export.
    func videoComposition(for asset: AVAsset, options: EnhanceOptions) async throws -> AVVideoComposition? {
        guard options.isOn, !segments.isEmpty else { return nil }
        let segments = segments
        return try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            let seconds = request.compositionTime.seconds
            guard let segment = segments.first(where: { $0.range.contains(seconds) }) else {
                request.finish(with: request.sourceImage, context: nil)
                return
            }
            var gain = SIMD3<Double>(repeating: 1)
            if options.matchColor { gain *= segment.color }
            if options.balanceLight { gain *= segment.light }
            let filter = CIFilter(name: "CIColorMatrix")!
            filter.setValue(request.sourceImage, forKey: kCIInputImageKey)
            filter.setValue(CIVector(x: gain.x, y: 0, z: 0, w: 0), forKey: "inputRVector")
            filter.setValue(CIVector(x: 0, y: gain.y, z: 0, w: 0), forKey: "inputGVector")
            filter.setValue(CIVector(x: 0, y: 0, z: gain.z, w: 0), forKey: "inputBVector")
            request.finish(with: filter.outputImage ?? request.sourceImage, context: nil)
        }
    }

    // MARK: Average color

    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    /// Average RGB (0 to 1) of three frames spread over [start, end].
    static func averageColor(of url: URL, from start: Double, to end: Double) async -> SIMD3<Double>? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 256, height: 256)
        var sum = SIMD3<Double>(repeating: 0)
        var count = 0.0
        for fraction in [0.25, 0.5, 0.75] {
            let time = CMTime(seconds: start + fraction * (end - start), preferredTimescale: 600)
            guard let image = try? await generator.image(at: time).image else { continue }
            let input = CIImage(cgImage: image)
            guard let average = CIFilter(name: "CIAreaAverage",
                                         parameters: [kCIInputImageKey: input,
                                                      kCIInputExtentKey: CIVector(cgRect: input.extent)])?.outputImage
            else { continue }
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: nil)
            sum += SIMD3(Double(pixel[0]), Double(pixel[1]), Double(pixel[2])) / 255
            count += 1
        }
        return count > 0 ? sum / count : nil
    }
}
