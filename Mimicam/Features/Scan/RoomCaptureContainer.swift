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
    private var isRunning = false

    /// With `session`, RoomPlan scans in that ARSession and leaves it running when the
    /// scan ends, so the capture guide can reuse the scan's world (see SceneLink).
    init(session: ARSession? = nil) {
        if let session {
            captureView = RoomCaptureView(frame: .zero, arSession: session)
        } else {
            captureView = RoomCaptureView(frame: .zero)
        }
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
        isRunning = true
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    /// Ends the scan; RoomPlan then processes it and calls back with the room.
    func finish() {
        if let estimate = captureView.captureSession.arSession.currentFrame?.lightEstimate {
            lastLight = LightReading(lumens: Double(estimate.ambientIntensity),
                                     kelvin: Double(estimate.ambientColorTemperature))
        }
        isRunning = false
        captureView.captureSession.stop(pauseARSession: false)
    }

    /// Stops a scan still in progress. After `finish` the AR session belongs to Capture,
    /// so this must not stop it again (that froze the capture preview before).
    func cancel() {
        onResult = nil
        guard isRunning else { return }
        isRunning = false
        captureView.captureSession.stop()
    }

    // MARK: RoomCaptureViewDelegate

    /// Builds the room ourselves with RoomBuilder instead of waiting for the view's own
    /// result presentation, which never finished on device once Done was tapped.
    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
        guard error == nil else {
            deliver(nil)
            return false
        }
        Task {
            let room = try? await RoomBuilder(options: [.beautifyObjects]).capturedRoom(from: roomDataForProcessing)
            await MainActor.run { self.deliver(room) }
        }
        return false
    }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        deliver(error == nil ? processedResult : nil)
    }

    /// Calls `onResult` once, on the main thread.
    private func deliver(_ room: CapturedRoom?) {
        let send = { [self] in
            let callback = onResult
            onResult = nil
            callback?(room, lastLight)
        }
        if Thread.isMainThread { send() } else { DispatchQueue.main.async(execute: send) }
    }
}
