// Match %: how close the live frame looks to the shot's reference frame,
// from the distance between two Vision image feature prints.
// Owner: P4. Task card: Docs/tasks/P4-04.md

import CoreVideo
import ImageIO
import UIKit
import Vision

final class MatchScorer {
    // Feature print distance that maps to 100% and to 0%.
    // VERIFY on device: point at the reference scene, then at something unrelated,
    // and write the distances you saw here.
    static let perfectDistance: Float = 0.35
    static let unrelatedDistance: Float = 1.1

    private var reference: VNFeaturePrintObservation?

    var hasReference: Bool { reference != nil }

    /// The reference is the shot's thumbnail (a JPEG cut at the shot's midpoint by P2).
    func setReference(imageAt url: URL?) {
        reference = nil
        guard let url, let image = UIImage(contentsOfFile: url.path), let cgImage = image.cgImage else { return }
        reference = Self.featurePrint(VNImageRequestHandler(cgImage: cgImage, orientation: .up))
    }

    /// 0 to 1, or nil without a reference. ARKit frames are landscape sensor images,
    /// so they are read with orientation `.right` to match a portrait reference.
    func score(_ pixelBuffer: CVPixelBuffer) -> Double? {
        guard let reference,
              let live = Self.featurePrint(VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right))
        else { return nil }
        var distance: Float = 0
        do {
            try live.computeDistance(&distance, to: reference)
        } catch {
            return nil
        }
        let t = (Self.unrelatedDistance - distance) / (Self.unrelatedDistance - Self.perfectDistance)
        return Double(min(1, max(0, t)))
    }

    private static func featurePrint(_ handler: VNImageRequestHandler) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        return request.results?.first as? VNFeaturePrintObservation
    }
}
