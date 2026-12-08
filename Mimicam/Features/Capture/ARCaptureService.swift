// Live CaptureService: one ARKit world-tracking session that measures the
// phone against the table, scores the match, reads the light and records takes.
// Owner: P4. Task cards: Docs/tasks/P4-02.md to P4-07.md
//
// Height and tilt (P4-02)
//   The table is the largest horizontal plane at least 40 cm above the lowest one
//   (or a plane ARKit classifies as a table). Height = camera y - table y. Tilt is
//   the pitch of the camera's forward axis; negative points down, as in the contract.
//   With no table found, the origin sits 0.75 m above the floor (P2's no-table rule).
//   Readings are smoothed with a 0.25 s time constant (about a 0.5 s window).
// Outdoors (P4-07) the session uses .gravityAndHeading, so -z is true north and the
// camera heading comes straight from the camera's forward axis.

import ARKit
import Observation
import UIKit

struct PoseReading: Equatable {
    /// Meters from the table top (the contract's origin) up to the phone.
    var heightAboveTable: Double
    /// Horizontal meters from the phone to the table's center. Nil without a table.
    var distanceToTable: Double?
    /// Degrees; negative points the camera down.
    var tiltDeg: Double
    /// Compass degrees the camera points at. Outdoors only.
    var headingDeg: Double?
    var tableFound: Bool
    /// Table top width (x), thickness and depth (z) in meters, when found.
    var tableSize: Vec3?
}

@Observable
final class ARCaptureService: NSObject, CaptureService, ARSessionDelegate {
    static let shared = ARCaptureService()
    static var isSupported: Bool { ARWorldTrackingConfiguration.isSupported }

    /// Latest readings for the UI, updated on the main thread at about 20 Hz.
    private(set) var pose: PoseReading?
    private(set) var light: LightReading?
    private(set) var match: Double = 0
    private(set) var isOutdoor = false

    let session = ARSession()

    // Everything below is touched only on `queue`, the session's delegate queue.
    private let queue = DispatchQueue(label: "mimicam.capture.session")
    private let matchQueue = DispatchQueue(label: "mimicam.capture.match")
    private let scorer = MatchScorer()
    private let recorder = TakeRecorder()
    @ObservationIgnored private var planes: [UUID: ARPlaneAnchor] = [:]
    @ObservationIgnored private var target: CameraSpec?
    @ObservationIgnored private var continuations: [UUID: AsyncStream<Guidance>.Continuation] = [:]
    @ObservationIgnored private var outdoorOnQueue = false
    @ObservationIgnored private var lastFrameTime: TimeInterval?
    @ObservationIgnored private var lastPublish: TimeInterval = 0
    @ObservationIgnored private var lastMatch: TimeInterval = 0
    @ObservationIgnored private var matchBusy = false
    @ObservationIgnored private var currentMatch: Double = 0
    @ObservationIgnored private var height = Smoother()
    @ObservationIgnored private var tilt = Smoother()
    @ObservationIgnored private var distance = Smoother()
    @ObservationIgnored private var headingSin = Smoother()
    @ObservationIgnored private var headingCos = Smoother()
    @ObservationIgnored private var lumens = Smoother()
    @ObservationIgnored private var kelvin = Smoother()

    // MARK: Session

    func start(outdoor: Bool) {
        isOutdoor = outdoor
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]
        configuration.isLightEstimationEnabled = true
        configuration.providesAudioData = true
        configuration.worldAlignment = outdoor ? .gravityAndHeading : .gravity
        queue.async {
            self.outdoorOnQueue = outdoor
            self.resetReadings()
        }
        session.delegate = self
        session.delegateQueue = queue
        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() {
        session.pause()
        pose = nil
    }

    private func resetReadings() {
        planes = [:]
        lastFrameTime = nil
        height = Smoother()
        tilt = Smoother()
        distance = Smoother()
        headingSin = Smoother()
        headingCos = Smoother()
        lumens = Smoother()
        kelvin = Smoother()
    }

    // MARK: CaptureService

    func guidance(target: CameraSpec, referenceFrame: URL?) -> AsyncStream<Guidance> {
        let id = UUID()
        matchQueue.async { self.scorer.setReference(imageAt: referenceFrame) }
        return AsyncStream { continuation in
            queue.async {
                self.target = target
                self.currentMatch = 0
                self.continuations[id] = continuation
            }
            continuation.onTermination = { [weak self] _ in
                self?.queue.async { self?.continuations[id] = nil }
            }
        }
    }

    func record(duration: Double) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("take-\(UUID().uuidString).mov")
        queue.async { self.recorder.begin(url: url) }
        try await Task.sleep(nanoseconds: UInt64(max(0.5, duration) * 1_000_000_000))
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.recorder.finish { result in continuation.resume(with: result) }
            }
        }
    }

    // MARK: ARSessionDelegate (on `queue`)

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        for case let plane as ARPlaneAnchor in anchors where plane.alignment == .horizontal {
            planes[plane.identifier] = plane
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        for case let plane as ARPlaneAnchor in anchors where plane.alignment == .horizontal {
            planes[plane.identifier] = plane
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        for anchor in anchors { planes[anchor.identifier] = nil }
    }

    func session(_ session: ARSession, didOutputAudioSampleBuffer audioSampleBuffer: CMSampleBuffer) {
        recorder.append(audio: audioSampleBuffer)
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        recorder.append(frame: frame)
        let now = frame.timestamp
        let dt = lastFrameTime.map { now - $0 } ?? 0
        lastFrameTime = now

        updateLight(frame, dt: dt)
        scoreMatchIfDue(frame, now: now)

        guard case .normal = frame.camera.trackingState, let table = tableEstimate() else { return }
        let transform = frame.camera.transform
        let position = SIMD3<Double>(Double(transform.columns.3.x), Double(transform.columns.3.y), Double(transform.columns.3.z))
        let forward = -SIMD3<Double>(Double(transform.columns.2.x), Double(transform.columns.2.y), Double(transform.columns.2.z))

        let smoothHeight = height.update(position.y - table.y, dt: dt, tau: 0.25)
        let smoothTilt = tilt.update(asin(min(1, max(-1, forward.y))) * 180 / .pi, dt: dt, tau: 0.25)
        var smoothDistance: Double?
        if let center = table.center {
            smoothDistance = distance.update(hypot(position.x - center.x, position.z - center.z), dt: dt, tau: 0.25)
        }
        var heading: Double?
        if outdoorOnQueue, hypot(forward.x, forward.z) > 0.2 {
            // .gravityAndHeading: -z is north and +x is east.
            let radians = atan2(forward.x, -forward.z)
            let s = headingSin.update(sin(radians), dt: dt, tau: 0.25)
            let c = headingCos.update(cos(radians), dt: dt, tau: 0.25)
            heading = (atan2(s, c) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        }

        guard now - lastPublish >= 0.05 else { return }
        lastPublish = now
        let reading = PoseReading(heightAboveTable: smoothHeight, distanceToTable: smoothDistance, tiltDeg: smoothTilt,
                                  headingDeg: heading, tableFound: table.found, tableSize: table.size)
        let matchNow = currentMatch
        if let target {
            let guidance = Guidance(heightDelta: target.position.y - reading.heightAboveTable,
                                    tiltDelta: target.tiltDeg - reading.tiltDeg,
                                    lateralDelta: 0,
                                    match: matchNow)
            for continuation in continuations.values { continuation.yield(guidance) }
        }
        let lightNow = lumens.value.flatMap { l in kelvin.value.map { LightReading(lumens: l, kelvin: $0) } }
        DispatchQueue.main.async {
            self.pose = reading
            self.light = lightNow
            self.match = matchNow
        }
    }

    // MARK: Readings

    private func updateLight(_ frame: ARFrame, dt: Double) {
        guard let estimate = frame.lightEstimate else { return }
        _ = lumens.update(Double(estimate.ambientIntensity), dt: dt, tau: 1.0)
        _ = kelvin.update(Double(estimate.ambientColorTemperature), dt: dt, tau: 1.0)
    }

    /// About 10 times a second, one request in flight, off the session queue.
    private func scoreMatchIfDue(_ frame: ARFrame, now: TimeInterval) {
        guard target != nil, !matchBusy, now - lastMatch >= 0.1 else { return }
        lastMatch = now
        matchBusy = true
        let buffer = frame.capturedImage
        matchQueue.async {
            let score = self.scorer.score(buffer)
            self.queue.async {
                self.matchBusy = false
                if let score {
                    // Light smoothing so the number does not flicker.
                    self.currentMatch = self.currentMatch * 0.6 + score * 0.4
                }
            }
        }
    }

    private struct TableEstimate {
        var y: Double
        var center: SIMD3<Double>?
        var size: Vec3?
        var found: Bool
    }

    private func tableEstimate() -> TableEstimate? {
        let horizontal = Array(planes.values)
        guard !horizontal.isEmpty else { return nil }

        func center(_ plane: ARPlaneAnchor) -> SIMD3<Double> {
            let p = plane.transform * SIMD4<Float>(plane.center, 1)
            return SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
        }
        func area(_ plane: ARPlaneAnchor) -> Float { plane.planeExtent.width * plane.planeExtent.height }
        func estimate(_ plane: ARPlaneAnchor) -> TableEstimate {
            let c = center(plane)
            return TableEstimate(y: c.y, center: c,
                                 size: Vec3(x: Double(plane.planeExtent.width), y: 0.03, z: Double(plane.planeExtent.height)),
                                 found: true)
        }

        if ARPlaneAnchor.isClassificationSupported {
            let tables = horizontal.filter { plane in
                if case .table = plane.classification { return true }
                return false
            }
            if let table = tables.max(by: { area($0) < area($1) }) { return estimate(table) }
        }
        let floorY = horizontal.map { center($0).y }.min() ?? 0
        let raised = horizontal.filter { center($0).y - floorY > 0.4 }
        if let table = raised.max(by: { area($0) < area($1) }) { return estimate(table) }
        return TableEstimate(y: floorY + 0.75, center: nil, size: nil, found: false)
    }
}

/// Exponential smoothing that adapts to the frame interval.
private struct Smoother {
    private(set) var value: Double?

    mutating func update(_ x: Double, dt: Double, tau: Double) -> Double {
        guard let current = value else {
            value = x
            return x
        }
        let alpha = 1 - exp(-max(0, dt) / tau)
        let next = current + alpha * (x - current)
        value = next
        return next
    }
}
