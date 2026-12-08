// Scores a take against the reference shot.
// Owner: P5. Task card: Docs/tasks/P5-04.md
//
// - Framing: how alike the two clips look, frame by frame (start, middle, end, ...).
// - Move: whether the picture changes over time in the same way (a push-in against
//   a static shot scores low), compared as the size and the shape of the change.
// - Timing: how close the take's length is to the shot's length.
// - Total: 50 % framing, 30 % move, 20 % timing.
//
// Frames are compared with Vision image feature prints on an iPhone. The simulator
// cannot run that request (it fails, or returns the same print for every frame), so
// there frames are compared as small grayscale pictures instead. Simulator scores are
// for development; the demo runs on an iPhone.

import AVFoundation
import UIKit
import Vision

final class LiveScoringService: ScoringService {
    /// Frames sampled from each clip.
    static let sampleCount = 6

    func score(take: Take, reference: Shot, referenceVideo: URL?) async -> TakeScore {
        let takeURL = URL(fileURLWithPath: take.videoPath)
        let takeDuration = await Self.duration(of: takeURL) ?? reference.duration
        let timing = Self.timingScore(take: takeDuration, shot: reference.duration)

        let takeFrames = await Self.signatures(of: takeURL, from: 0, to: takeDuration)
        var referenceFrames: [FrameSignature] = []
        if let referenceVideo {
            referenceFrames = await Self.signatures(of: referenceVideo, from: reference.start, to: reference.end)
        }

        let framing: Int
        let move: Int
        if referenceFrames.count == takeFrames.count, !takeFrames.isEmpty {
            framing = Self.framingScore(takeFrames, referenceFrames)
            move = Self.moveScore(takeFrames, referenceFrames)
        } else if let still = FrameSignature(imageAt: reference.thumbnailPath), let middle = takeFrames.middle {
            // DESIGN-GAP: no reference video (the demo video is not bundled yet). Framing
            // compares the take's middle frame with the shot thumbnail; Move follows Framing.
            framing = middle.similarity(to: still)
            move = framing
        } else {
            // Nothing to compare with: only Timing is known.
            framing = 0
            move = 0
        }

        let total = Int((0.5 * Double(framing) + 0.3 * Double(move) + 0.2 * Double(timing)).rounded())
        return TakeScore(framing: framing, move: move, timing: timing, total: total)
    }

    // MARK: Scores

    static func timingScore(take: Double, shot: Double) -> Int {
        guard take > 0, shot > 0 else { return 0 }
        return Int((100 * min(take, shot) / max(take, shot)).rounded())
    }

    /// Mean similarity of frames at the same relative position in both clips.
    static func framingScore(_ take: [FrameSignature], _ reference: [FrameSignature]) -> Int {
        let scores = zip(take, reference).map { $0.similarity(to: $1) }
        return Int((Double(scores.reduce(0, +)) / Double(scores.count)).rounded())
    }

    /// Compares how much each clip changes between neighbouring frames.
    static func moveScore(_ take: [FrameSignature], _ reference: [FrameSignature]) -> Int {
        let a = changes(take), b = changes(reference)
        guard !a.isEmpty, a.count == b.count else { return 100 }
        let meanA = a.reduce(0, +) / Float(a.count), meanB = b.reduce(0, +) / Float(b.count)
        // Both close to still: the moves match.
        if meanA < FrameSignature.stillChange && meanB < FrameSignature.stillChange { return 100 }
        // Size of the change: a big move against a small one scores low.
        let size = min(meanA, meanB) / max(meanA, meanB)
        // Shape of the change over time (where in the clip it moves), as distributions.
        let sumA = a.reduce(0, +), sumB = b.reduce(0, +)
        let shapeDistance = zip(a, b).map { abs($0 / sumA - $1 / sumB) }.reduce(0, +) / 2
        let shape = 1 - shapeDistance
        return Int((100 * (0.6 * size + 0.4 * shape)).rounded())
    }

    private static func changes(_ frames: [FrameSignature]) -> [Float] {
        zip(frames, frames.dropFirst()).compactMap { $0.distance(to: $1) }
    }

    // MARK: Frames

    static func duration(of url: URL) async -> Double? {
        guard let time = try? await AVURLAsset(url: url).load(.duration) else { return nil }
        let seconds = time.seconds
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    /// Signatures of `sampleCount` frames spread evenly over [start, end]. Empty if any frame fails.
    static func signatures(of url: URL, from start: Double, to end: Double) async -> [FrameSignature] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 512, height: 512)
        // Without a tolerance the generator returns the nearest key frame, often the same one.
        let tolerance = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let length = max(0, end - start)
        var frames: [FrameSignature] = []
        for index in 0..<sampleCount {
            // Inset from both ends so the first and last frames are never black.
            let fraction = (Double(index) + 0.5) / Double(sampleCount)
            let time = CMTime(seconds: start + fraction * length, preferredTimescale: 600)
            guard let image = try? await generator.image(at: time).image,
                  let signature = FrameSignature(image)
            else { return [] }
            frames.append(signature)
        }
        return frames
    }
}

// MARK: - Frame signature

/// What one frame is compared by: a Vision feature print on an iPhone, a 32 × 32
/// grayscale picture in the simulator.
struct FrameSignature {
    #if targetEnvironment(simulator)
    private let pixels: [Float]
    /// Mean pixel difference (0 to 1) that maps to 100 and to 0. Read from test clips:
    /// about 0.04 for the same scene re-shot, about 0.37 for an unrelated one.
    static let perfectDistance: Float = 0.03
    static let unrelatedDistance: Float = 0.30
    /// Mean change between neighbouring frames below which a clip counts as still.
    static let stillChange: Float = 0.01
    private static let side = 32

    init?(_ image: CGImage) {
        let side = Self.side
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        self.pixels = pixels.map { Float($0) / 255 }
    }

    func distance(to other: FrameSignature) -> Float? {
        zip(pixels, other.pixels).map { abs($0 - $1) }.reduce(0, +) / Float(pixels.count)
    }
    #else
    private let print: VNFeaturePrintObservation
    /// The same distances as P4's live match % (MatchScorer), so the score after
    /// recording agrees with the % shown while recording. VERIFY on device.
    static let perfectDistance: Float = 0.35
    static let unrelatedDistance: Float = 1.1
    static let stillChange: Float = 0.08

    init?(_ image: CGImage) {
        let request = VNGenerateImageFeaturePrintRequest()
        do { try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request]) } catch { return nil }
        guard let print = request.results?.first as? VNFeaturePrintObservation else { return nil }
        self.print = print
    }

    func distance(to other: FrameSignature) -> Float? {
        var d: Float = 0
        do { try print.computeDistance(&d, to: other.print) } catch { return nil }
        return d
    }
    #endif

    init?(imageAt path: String?) {
        guard let path, let image = UIImage(contentsOfFile: path)?.cgImage else { return nil }
        self.init(image)
    }

    /// 0 to 100.
    func similarity(to other: FrameSignature) -> Int {
        guard let d = distance(to: other) else { return 0 }
        let t = (Self.unrelatedDistance - d) / (Self.unrelatedDistance - Self.perfectDistance)
        return Int((100 * min(1, max(0, t))).rounded())
    }
}

private extension Array {
    var middle: Element? { isEmpty ? nil : self[count / 2] }
}
