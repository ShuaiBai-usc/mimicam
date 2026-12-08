// Apple's RoomPlan capture view inside SwiftUI.
// Owner: P4. Task card: Docs/tasks/P4-01.md
// Figma: Scanning (193:2459).
//
// Deviation from Figma: RoomPlan draws its own coaching (outlines, "Move closer",
// "Slow down") in place of the custom pills and percentage in 193:2459; RoomPlan
// has no progress value to show as a percentage.

import ARKit
import RoomPlan
import SwiftUI

struct RoomCaptureContainer: UIViewRepresentable {
    let controller: RoomCaptureController

    func makeUIView(context: Context) -> RoomCaptureView {
        controller.captureView
    }

    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

/// Owns the RoomCaptureView and reports the processed room.
/// RoomCaptureViewDelegate requires NSSecureCoding, hence the coder methods.
final class RoomCaptureController: NSObject, RoomCaptureViewDelegate {
    let captureView: RoomCaptureView
    /// Called on the main thread with the processed room (nil on failure) and the light at the end.
    var onResult: ((CapturedRoom?, LightReading?) -> Void)?
    private var lastLight: LightReading?

    override init() {
        captureView = RoomCaptureView(frame: .zero)
        super.init()
        captureView.delegate = self
    }

    required init?(coder: NSCoder) {
        captureView = RoomCaptureView(frame: .zero)
        super.init()
        captureView.delegate = self
    }

    static var supportsSecureCoding: Bool { true }

    func encode(with coder: NSCoder) {}

    func start() {
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    /// Ends the scan; RoomPlan then processes it and calls back with the room.
    func finish() {
        if let estimate = captureView.captureSession.arSession.currentFrame?.lightEstimate {
            lastLight = LightReading(lumens: Double(estimate.ambientIntensity),
                                     kelvin: Double(estimate.ambientColorTemperature))
        }
        captureView.captureSession.stop()
    }

    func cancel() {
        onResult = nil
        captureView.captureSession.stop()
    }

    // MARK: RoomCaptureViewDelegate

    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
        true
    }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        let callback = onResult
        onResult = nil
        callback?(error == nil ? processedResult : nil, lastLight)
    }
}
