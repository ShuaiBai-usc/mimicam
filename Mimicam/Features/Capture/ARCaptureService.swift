// Live CaptureService: one ARKit world-tracking session that measures the
// phone against the table, scores the match, reads the light and records takes.
// Owner: P4. Task cards: Docs/tasks/P4-02.md to P4-07.md
//
// Plan frame (v2, branch p4/v2-capture)
//   There is no room scan step. The user taps where the subject goes (setSpot): a
//   table top becomes the plan's origin; a spot on the floor is where the person
//   stands, with the origin 0.75 m above it (P2's no-table rule). A room scan made
//   earlier in the same session still wins when there is one (SceneLink). The scan's
//   plane fallback still finds the table itself (start(findsTable: true)): the table
//   is the largest horizontal plane at least 40 cm above the lowest one.
// Height and tilt (P4-02)
//   Height = camera y - origin y. Tilt is the pitch of the camera's forward axis;
//   negative points down, as in the contract. Readings are smoothed with a 0.25 s
//   time constant (about a 0.5 s window).
// People and stillness (v2)
//   While on, Vision looks for people about 5 times a second; the solo flow compares
//   them with the AR stand-in. `isStill` tells when the phone is on a stand.
// Outdoors (P4-07) the session uses .gravityAndHeading, so -z is true north and the
// camera heading comes straight from the camera's forward axis.

import ARKit
import Observation
import UIKit
import Vision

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
// @unchecked: mutable state is confined to `queue` (see below); UI state is set on main.
final class ARCaptureService: NSObject, CaptureService, ARSessionDelegate, @unchecked Sendable {
    static let shared = ARCaptureService()
    static var isSupported: Bool { ARWorldTrackingConfiguration.isSupported }

    /// Latest readings for the UI, updated on the main thread at about 20 Hz.
    private(set) var pose: PoseReading?
    private(set) var light: LightReading?
    private(set) var match: Double = 0
    private(set) var isOutdoor = false
    /// Plan-to-world transform: the contract's origin (table top center, x along the
    /// table's long side, +z toward the plan's camera side) placed in the AR world.
    private(set) var planFrame: simd_float4x4?
    /// Floor height in plan coordinates (negative: below the table top).
    private(set) var floorOffset: Float = -0.75
    /// The room scan this session is using, if any (see SceneLink).
    private(set) var sceneLink: SceneLink?
    /// Where the session is with the room scan.
    private(set) var sceneState: SceneState = .none
    /// Digital zoom the plan's lens needs on this phone's camera (1 = none).
    private(set) var lensZoom: Double = 1
    /// v2: the user has marked where the subject goes (see setSpot). Without a room
    /// scan, the plan frame comes only from that spot.
    private(set) var hasSpot = false
    /// People Vision found in the latest checked frame, while people detection is on.
    /// Normalized rects in the captured image, Vision's convention (origin bottom left).
    private(set) var people: [CGRect] = []
    /// The phone has stayed put for about a second (it is on a stand).
    private(set) var isStill = false

    enum SceneState: Equatable {
        /// No scan, or the scan could not be found again: plane detection only.
        case none
        /// Looking for the scanned room in the camera view.
        case relocalizing
        /// The plan frame, floor and walls come from the scan.
        case linked
    }

    /// Replaced by a fresh session for every room scan (see newScanSession).
    private(set) var session = ARSession()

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
    /// Which way round the table is: chosen once per table so the frame never flips.
    @ObservationIgnored private var frameTableID: UUID?
    @ObservationIgnored private var frameFlip: Float = 0
    /// Without a table: a frame placed once in front of the user.
    @ObservationIgnored private var fallbackFrame: simd_float4x4?
    /// The room scan's plane fallback finds the table itself instead of waiting for a spot.
    @ObservationIgnored private var findsTableOnQueue = false
    /// The plan camera's horizontal direction from the subject, for choosing the table's way round.
    @ObservationIgnored private var planCameraDirection = SIMD2<Float>(0, 1)
    /// Using the room scan: its origin anchor gives the plan frame.
    @ObservationIgnored private var sceneActive = false
    @ObservationIgnored private var sceneFloor: Float = -0.75
    @ObservationIgnored private var sceneHasTable = true
    @ObservationIgnored private var sceneStarted: TimeInterval?
    @ObservationIgnored private var sceneGaveUp = false
    @ObservationIgnored private var lastSceneState: SceneState = .none
    /// The plan's lens (35 mm equivalent), for the digital zoom.
    @ObservationIgnored private var targetLensMM: Double?
    @ObservationIgnored private var zoomOnQueue: Double = 1
    /// The floor and walls of the room scanned in this session (main thread). Nil when
    /// the session's world is not the scan's (no scan yet, outdoors, plane fallback).
    @ObservationIgnored private var scanLink: SceneLink?
    /// Bumped on every start and stop, so late callbacks cannot act on a newer run.
    @ObservationIgnored private var runGeneration = 0
    /// v2 spot: plan frame and floor (plan coordinates) from the marked spot.
    @ObservationIgnored private var spotFrame: simd_float4x4?
    @ObservationIgnored private var spotFloor: Float = -0.75
    @ObservationIgnored private var detectsPeopleOnQueue = false
    @ObservationIgnored private var peopleBusy = false
    @ObservationIgnored private var lastPeople: TimeInterval = 0
    @ObservationIgnored private var recentPoses: [(time: TimeInterval, position: SIMD3<Float>, forward: SIMD3<Float>)] = []
    @ObservationIgnored private var stillOnQueue = false
    @ObservationIgnored private var frameCleared = false
    /// Seconds to find the scanned room before falling back to plane detection.
    private let relocalizeTimeout: TimeInterval = 12

    // MARK: Session

    /// `findsTable`: the room scan's plane fallback, which finds the table on its own
    /// (the pre-v2 behavior) instead of waiting for the user to mark a spot.
    func start(outdoor: Bool, findsTable: Bool = false) {
        isOutdoor = outdoor
        let configuration = Self.configuration(outdoor: outdoor)
        runGeneration += 1
        // Indoors right after a room scan, carry on in the scan's world. Every visit
        // to a room starts with a scan, so there is no saved map to reload.
        let link = outdoor ? nil : scanLink
        if link == nil { scanLink = nil }
        sceneLink = link
        sceneState = link == nil ? .none : .relocalizing
        // v2: coming back from Take review, carry on in the same world so the marked
        // spot (and the phone on its stand) still line up. Otherwise mark it again.
        let resume = link == nil && !outdoor && hasSpot
        if !resume {
            hasSpot = false
            planFrame = nil
        }
        people = []
        isStill = false
        queue.async {
            self.outdoorOnQueue = outdoor
            self.resetReadings()
            if !resume { self.spotFrame = nil }
            self.findsTableOnQueue = findsTable
            self.detectsPeopleOnQueue = false
            self.sceneActive = link != nil
            self.sceneFloor = link?.floorY ?? -0.75
            self.sceneHasTable = link?.hasTable ?? true
            self.sceneStarted = nil
            self.sceneGaveUp = false
            self.lastSceneState = link == nil ? .none : .relocalizing
        }
        session.delegate = self
        session.delegateQueue = queue
        if link != nil {
            // Backstop in case no frames arrive to run the frame-based timeout.
            let generation = runGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + relocalizeTimeout + 3) {
                guard self.runGeneration == generation, self.sceneState == .relocalizing else { return }
                self.queue.async { self.sceneGaveUp = true }
                self.dropScene()
            }
            session.run(configuration, options: [])
        } else if resume {
            session.run(configuration, options: [])
        } else {
            session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        }
    }

    /// A fresh ARSession for a room scan. RoomPlan scans in it and leaves it running,
    /// and Capture then carries on in the same world (see linkScan).
    func newScanSession() -> ARSession {
        runGeneration += 1
        session.pause()
        scanLink = nil
        sceneLink = nil
        sceneState = .none
        pose = nil
        session = ARSession()
        return session
    }

    /// Forget the scanned room (plane fallback, outdoors).
    func forgetScan() {
        scanLink = nil
    }

    private static func configuration(outdoor: Bool) -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]
        configuration.isLightEstimationEnabled = true
        configuration.providesAudioData = true
        configuration.worldAlignment = outdoor ? .gravityAndHeading : .gravity
        return configuration
    }

    /// After a room scan in this session: anchor the plan's origin where the scan put
    /// it. The session keeps running for Capture.
    func linkScan(planFrame: simd_float4x4, link: SceneLink) {
        for anchor in session.currentFrame?.anchors ?? [] where anchor.name == SceneLinkStore.anchorName {
            session.remove(anchor: anchor)
        }
        session.add(anchor: ARAnchor(name: SceneLinkStore.anchorName, transform: planFrame))
        scanLink = link
    }

    // MARK: v2 spot and people

    /// The user tapped where the subject goes. `hit` is the world transform of the
    /// raycast hit on a horizontal surface; `subjectOffset` is the main person's x/z in
    /// plan coordinates (zero when the spot is the subject itself).
    ///
    /// A hit well above the floor is a table top: the plan's origin goes there. A hit
    /// on the floor is where the person stands: the origin goes 0.75 m above the floor
    /// (the prompt's no-table rule), moved so the plan's person lands on the spot.
    /// Either way the frame turns so the plan's camera side faces the user.
    func setSpot(hit: simd_float4x4, subjectOffset: SIMD2<Float>) {
        guard let camera = session.currentFrame?.camera.transform else { return }
        hasSpot = true
        queue.async {
            let hitPoint = SIMD3<Float>(hit.columns.3.x, hit.columns.3.y, hit.columns.3.z)
            let user = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
            let floorY = self.knownFloorY(cameraY: Double(user.y)).map(Float.init)
            let isTable: Bool
            if let floorY { isTable = hitPoint.y - floorY > 0.4 } else { isTable = user.y - hitPoint.y < 1.0 }
            // Yaw that turns the plan's camera direction toward the user.
            var toUser = SIMD3<Float>(user.x - hitPoint.x, 0, user.z - hitPoint.z)
            toUser = simd_length(toUser) > 0.1 ? simd_normalize(toUser) : SIMD3(0, 0, 1)
            let wanted = atan2(toUser.x, toUser.z)
            let have = atan2(self.planCameraDirection.x, self.planCameraDirection.y)
            let rotation = simd_quatf(angle: wanted - have, axis: SIMD3(0, 1, 0))
            var origin = hitPoint
            let floor: Float
            if isTable {
                floor = (floorY ?? hitPoint.y - 0.75) - hitPoint.y
            } else {
                let offset = rotation.act(SIMD3(subjectOffset.x, 0, subjectOffset.y))
                origin = SIMD3(hitPoint.x - offset.x, hitPoint.y + 0.75, hitPoint.z - offset.z)
                floor = -0.75
            }
            var frame = simd_float4x4(rotation)
            frame.columns.3 = SIMD4(origin, 1)
            self.spotFrame = frame
            self.spotFloor = floor
        }
    }

    /// Forget the marked spot (the user wants to mark it again).
    func clearSpot() {
        hasSpot = false
        planFrame = nil
        queue.async { self.spotFrame = nil }
    }

    /// Look for people in the camera view (about 5 times a second) while on.
    func setDetectsPeople(_ on: Bool) {
        if !on { people = [] }
        queue.async { self.detectsPeopleOnQueue = on }
    }

    /// The floor's world height, when a plane looks like the floor.
    private func knownFloorY(cameraY: Double) -> Double? {
        let floors = planes.values.filter { plane in
            if ARPlaneAnchor.isClassificationSupported, case .floor = plane.classification { return true }
            return cameraY - Double(plane.transform.columns.3.y) > 1.0
        }
        return floors.map { Double($0.transform.columns.3.y) }.min()
    }

    /// Still = over the last second the phone moved under 1 cm and turned under 1.5°.
    private func updateStillness(_ transform: simd_float4x4, now: TimeInterval) {
        let position = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        let forward = -SIMD3<Float>(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
        recentPoses.append((now, position, forward))
        recentPoses.removeAll { now - $0.time > 1.0 }
        var still = false
        if let first = recentPoses.first, now - first.time > 0.8 {
            still = recentPoses.allSatisfy { pose in
                simd_distance(pose.position, position) < 0.01
                    && simd_dot(simd_normalize(pose.forward), simd_normalize(forward)) > cos(1.5 * Float.pi / 180)
            }
        }
        guard still != stillOnQueue else { return }
        stillOnQueue = still
        DispatchQueue.main.async { self.isStill = still }
    }

    /// About 5 times a second, one request in flight, off the session queue.
    private func detectPeopleIfDue(_ frame: ARFrame, now: TimeInterval) {
        guard detectsPeopleOnQueue, !peopleBusy, now - lastPeople >= 0.2 else { return }
        lastPeople = now
        peopleBusy = true
        let buffer = frame.capturedImage
        matchQueue.async {
            let request = VNDetectHumanRectanglesRequest()
            request.upperBodyOnly = false
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up)
            try? handler.perform([request])
            let rects = (request.results ?? []).filter { $0.confidence > 0.5 }.map(\.boundingBox)
            self.queue.async {
                self.peopleBusy = false
                guard self.detectsPeopleOnQueue else { return }
                DispatchQueue.main.async { self.people = rects }
            }
        }
    }

    /// The plan's lens, so takes and the preview are cropped to its field of view.
    func setLens(mm: Int?) {
        queue.async { self.targetLensMM = mm.map(Double.init) }
    }

    /// The scan could not be found again: start over with plane detection.
    private func dropScene() {
        sceneState = .none
        let configuration = Self.configuration(outdoor: false)
        queue.async {
            self.resetReadings()
            self.sceneActive = false
            self.lastSceneState = .none
        }
        scanLink = nil
        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() {
        runGeneration += 1
        session.pause()
        pose = nil
    }

    private func resetReadings() {
        planes = [:]
        frameTableID = nil
        fallbackFrame = nil
        lastFrameTime = nil
        height = Smoother()
        tilt = Smoother()
        distance = Smoother()
        headingSin = Smoother()
        headingCos = Smoother()
        lumens = Smoother()
        kelvin = Smoother()
        recentPoses = []
        stillOnQueue = false
        frameCleared = false
    }

    // MARK: CaptureService

    func guidance(target: CameraSpec, referenceFrame: URL?) -> AsyncStream<Guidance> {
        let id = UUID()
        matchQueue.async { self.scorer.setReference(imageAt: referenceFrame) }
        return AsyncStream { continuation in
            queue.async {
                self.target = target
                let flat = SIMD2(Float(target.position.x), Float(target.position.z))
                self.planCameraDirection = simd_length(flat) > 0.05 ? simd_normalize(flat) : SIMD2(0, 1)
                self.frameTableID = nil
                self.fallbackFrame = nil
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
        recorder.append(frame: frame, zoom: zoomOnQueue)
        let now = frame.timestamp
        let dt = lastFrameTime.map { now - $0 } ?? 0
        lastFrameTime = now

        updateLight(frame, dt: dt)
        scoreMatchIfDue(frame, now: now)
        detectPeopleIfDue(frame, now: now)

        let transform = frame.camera.transform
        updateStillness(transform, now: now)
        updateZoom(frame)
        var tracking = false
        if case .normal = frame.camera.trackingState { tracking = true }

        // The room scan's origin anchor, once the session has found the scanned room.
        var sceneFrame: simd_float4x4?
        if sceneActive {
            sceneFrame = frame.anchors.first { $0.name == SceneLinkStore.anchorName }?.transform
            if sceneStarted == nil { sceneStarted = now }
            let state: SceneState = tracking && sceneFrame != nil ? .linked : .relocalizing
            if state != lastSceneState {
                lastSceneState = state
                DispatchQueue.main.async { self.sceneState = state }
            }
            if state == .relocalizing, !sceneGaveUp, let started = sceneStarted, now - started > relocalizeTimeout {
                sceneGaveUp = true
                DispatchQueue.main.async { self.dropScene() }
                return
            }
        }

        guard tracking else { return }
        let table: TableEstimate
        let planFrameNow: simd_float4x4
        let floorNow: Float
        if let sceneFrame {
            let c = sceneFrame.columns.3
            table = TableEstimate(y: Double(c.y), center: SIMD3(Double(c.x), Double(c.y), Double(c.z)),
                                  size: nil, found: sceneHasTable)
            planFrameNow = sceneFrame
            floorNow = sceneFloor
        } else if sceneActive {
            return
        } else if let spotFrame {
            let c = spotFrame.columns.3
            table = TableEstimate(y: Double(c.y), center: SIMD3(Double(c.x), Double(c.y), Double(c.z)),
                                  size: nil, found: true)
            planFrameNow = spotFrame
            floorNow = spotFloor
            frameCleared = false
        } else if findsTableOnQueue {
            guard let estimate = tableEstimate(cameraY: Double(transform.columns.3.y)) else { return }
            table = estimate
            planFrameNow = updatePlanFrame(table: estimate, camera: transform)
            floorNow = Float(estimate.floorY - estimate.y)
        } else {
            // v2: no plan frame until the user marks the spot.
            if !frameCleared {
                frameCleared = true
                DispatchQueue.main.async { self.planFrame = nil }
            }
            return
        }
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
            self.planFrame = planFrameNow
            self.floorOffset = floorNow
            self.pose = reading
            self.light = lightNow
            self.match = matchNow
        }
    }

    // MARK: Readings

    /// Digital zoom = plan lens / this camera's 35 mm equivalent focal length, 1x to 3x.
    /// Fixed while a take records so the framing does not jump.
    private func updateZoom(_ frame: ARFrame) {
        guard !recorder.isRecording else { return }
        var zoom = 1.0
        if let lens = targetLensMM {
            let size = frame.camera.imageResolution
            let diagonal = hypot(Double(size.width), Double(size.height))
            let focal = Double(frame.camera.intrinsics.columns.0.x)
            // 43.27 mm is the diagonal of a 36 x 24 mm frame.
            let equivalent = focal / diagonal * 43.27
            if equivalent > 1 { zoom = min(3, max(1, lens / equivalent)) }
        }
        guard abs(zoom - zoomOnQueue) > 0.01 else { return }
        zoomOnQueue = zoom
        DispatchQueue.main.async { self.lensZoom = zoom }
    }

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
        var floorY: Double = 0
        var anchor: ARPlaneAnchor?
    }

    /// The contract's frame in the world. With a table: its center, x along its long
    /// side, turned whichever way puts the plan's camera on the user's side. Without
    /// one: 1 m in front of the user at table height (0.75 m), facing them.
    private func updatePlanFrame(table: TableEstimate, camera: simd_float4x4) -> simd_float4x4 {
        let user = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
        if let anchor = table.anchor, let c = table.center {
            let center = SIMD3<Float>(Float(c.x), Float(c.y), Float(c.z))
            let local = simd_float4x4(simd_quatf(angle: anchor.planeExtent.rotationOnYAxis, axis: SIMD3(0, 1, 0)))
            let world = anchor.transform * local
            var x = SIMD3<Float>(world.columns.0.x, 0, world.columns.0.z)
            if anchor.planeExtent.height > anchor.planeExtent.width {
                x = SIMD3<Float>(world.columns.2.x, 0, world.columns.2.z)
            }
            let yaw = atan2(-x.z, x.x)
            if frameTableID != anchor.identifier {
                frameTableID = anchor.identifier
                // Pick the way round that puts the plan's camera nearer the user.
                func cameraSpot(_ flip: Float) -> SIMD2<Float> {
                    let r = simd_quatf(angle: yaw + flip, axis: SIMD3(0, 1, 0))
                    let p = center + r.act(SIMD3(planCameraDirection.x, 0, planCameraDirection.y))
                    return SIMD2(p.x, p.z)
                }
                let me = SIMD2(user.x, user.z)
                frameFlip = simd_distance(cameraSpot(0), me) <= simd_distance(cameraSpot(.pi), me) ? 0 : .pi
            }
            var frame = simd_float4x4(simd_quatf(angle: yaw + frameFlip, axis: SIMD3(0, 1, 0)))
            frame.columns.3 = SIMD4(center, 1)
            return frame
        }
        if var frame = fallbackFrame {
            frame.columns.3.y = Float(table.y)
            return frame
        }
        var forward = SIMD3<Float>(-camera.columns.2.x, 0, -camera.columns.2.z)
        forward = simd_length(forward) > 0.1 ? simd_normalize(forward) : SIMD3(0, 0, -1)
        let origin = SIMD3<Float>(user.x + forward.x, Float(table.y), user.z + forward.z)
        // Turn the frame so the plan's camera direction points back at the user.
        let toUser = -forward
        let wanted = atan2(toUser.x, toUser.z)
        let have = atan2(planCameraDirection.x, planCameraDirection.y)
        var frame = simd_float4x4(simd_quatf(angle: wanted - have, axis: SIMD3(0, 1, 0)))
        frame.columns.3 = SIMD4(origin, 1)
        fallbackFrame = frame
        return frame
    }


    /// The table and the floor from the horizontal planes ARKit has found. The phone is
    /// usually pointed at the table and may never see the floor, so the lowest plane only
    /// counts as the floor when it is well below the phone (more than 1 m); otherwise
    /// the floor is assumed to be 0.75 m under the table.
    private func tableEstimate(cameraY: Double) -> TableEstimate? {
        let horizontal = Array(planes.values)
        guard !horizontal.isEmpty else { return nil }

        func center(_ plane: ARPlaneAnchor) -> SIMD3<Double> {
            let p = plane.transform * SIMD4<Float>(plane.center, 1)
            return SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
        }
        func area(_ plane: ARPlaneAnchor) -> Float { plane.planeExtent.width * plane.planeExtent.height }
        func isFloor(_ plane: ARPlaneAnchor) -> Bool {
            if ARPlaneAnchor.isClassificationSupported, case .floor = plane.classification { return true }
            return cameraY - center(plane).y > 1.0
        }

        let floorY: Double? = horizontal.filter(isFloor).map { center($0).y }.min()
        func estimate(_ plane: ARPlaneAnchor) -> TableEstimate {
            let c = center(plane)
            return TableEstimate(y: c.y, center: c,
                                 size: Vec3(x: Double(plane.planeExtent.width), y: 0.03, z: Double(plane.planeExtent.height)),
                                 found: true, floorY: floorY ?? c.y - 0.75, anchor: plane)
        }

        if ARPlaneAnchor.isClassificationSupported {
            let tables = horizontal.filter { plane in
                if case .table = plane.classification { return true }
                return false
            }
            if let table = tables.max(by: { area($0) < area($1) }) { return estimate(table) }
        }
        // A raised surface: above the floor if we know it, else within reach below the phone.
        let raised = horizontal.filter { plane in
            let y = center(plane).y
            if let floorY { return y - floorY > 0.4 && cameraY - y > 0.1 }
            return !isFloor(plane) && cameraY - y > 0.1
        }
        if let table = raised.max(by: { area($0) < area($1) }) { return estimate(table) }
        let floor = floorY ?? cameraY - 1.4
        return TableEstimate(y: floor + 0.75, center: nil, size: nil, found: false, floorY: floor)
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
