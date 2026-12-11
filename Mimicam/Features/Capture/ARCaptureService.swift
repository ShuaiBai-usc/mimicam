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
// Self-shoot mode: while on, Vision looks for people about 5 times a second, and
// `isStill` tells when the phone has been put on a stand (see CaptureView).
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
    /// Walls and tall furniture ARKit has found as vertical planes, in plan coordinates.
    /// The guide keeps the ghost phone clear of them (see GuideFit), with or without a scan.
    private(set) var seenWalls: [SceneLink.Wall] = []
    /// The room scan this session is using, if any (see SceneLink).
    private(set) var sceneLink: SceneLink?
    /// Where the session is with the room scan.
    private(set) var sceneState: SceneState = .none
    /// Digital zoom the plan's lens needs on this phone's camera (1 = none).
    private(set) var lensZoom: Double = 1
    /// Self-shoot mode: people Vision found in the latest checked frame, while people
    /// detection is on. Normalized rects in the captured image, Vision's convention
    /// (origin bottom left).
    private(set) var people: [CGRect] = []
    /// The phone has stayed put for about a second (it is on a stand).
    private(set) var isStill = false
    /// The saved space Capture is looking for, if the user picked one instead of scanning.
    private(set) var savedSpaceName: String?
    /// Its photo, shown while ARKit looks for it so the user knows where to point.
    private(set) var savedSpacePhoto: UIImage?
    /// ARKit could not find the saved space in time: the guide fell back to plane detection.
    private(set) var savedSpaceMissed = false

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
    @ObservationIgnored private var verticalPlanes: [UUID: ARPlaneAnchor] = [:]
    /// Vertical planes as floor-plan segments in world coordinates, refreshed twice a second.
    @ObservationIgnored private var worldWalls: [WorldWall] = []
    @ObservationIgnored private var lastWallRefresh: TimeInterval = 0
    @ObservationIgnored private var wallsChanged = false
    @ObservationIgnored private var wallsChangedForFlip = false
    /// The plan frame the published walls were turned into plan coordinates with.
    @ObservationIgnored private var wallsFrame: simd_float4x4?
    @ObservationIgnored private var publishedWalls: [SceneLink.Wall] = []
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
    /// The table's long side runs along its plane's z extent. Kept until the other side
    /// is clearly longer, so the frame does not turn 90° while ARKit grows the plane.
    @ObservationIgnored private var frameLongAxisZ = false
    /// Without a table: a frame placed once in front of the user.
    @ObservationIgnored private var fallbackFrame: simd_float4x4?
    /// The plan camera's horizontal direction from the subject, for choosing the table's way round.
    @ObservationIgnored private var planCameraDirection = SIMD2<Float>(0, 1)
    /// The plan camera's horizontal distance from the subject, meters.
    @ObservationIgnored private var planCameraRadius: Float = 1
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
    /// A saved space's world map, loaded into the next indoor run (see useSavedSpace).
    @ObservationIgnored private var pendingWorldMap: ARWorldMap?
    /// Seconds to find the scanned room before falling back to plane detection. Finding
    /// it again in a loaded world map takes longer than in the scan's own session.
    @ObservationIgnored private var relocalizeLimit: TimeInterval = 12
    private static let sameSessionTimeout: TimeInterval = 12
    // Self-shoot mode (see setDetectsPeople and updateStillness), on `queue`.
    @ObservationIgnored private var detectsPeopleOnQueue = false
    @ObservationIgnored private var peopleBusy = false
    @ObservationIgnored private var lastPeople: TimeInterval = 0
    @ObservationIgnored private var recentPoses: [(time: TimeInterval, position: SIMD3<Float>, forward: SIMD3<Float>)] = []
    @ObservationIgnored private var stillOnQueue = false
    private static let savedMapTimeout: TimeInterval = 30

    // MARK: Session

    func start(outdoor: Bool) {
        isOutdoor = outdoor
        let configuration = Self.configuration(outdoor: outdoor)
        runGeneration += 1
        // Indoors right after a room scan, carry on in the scan's world. With a saved
        // space, load its world map and let ARKit find the room again.
        let link = outdoor ? nil : scanLink
        if link == nil { scanLink = nil }
        let worldMap = outdoor ? nil : pendingWorldMap
        if worldMap != nil {
            configuration.initialWorldMap = worldMap
            pendingWorldMap = nil
            savedSpaceMissed = false
        }
        let timeout = worldMap != nil ? Self.savedMapTimeout : Self.sameSessionTimeout
        sceneLink = link
        sceneState = link == nil ? .none : .relocalizing
        people = []
        isStill = false
        queue.async {
            self.outdoorOnQueue = outdoor
            self.resetReadings()
            self.detectsPeopleOnQueue = false
            self.sceneActive = link != nil
            self.sceneFloor = link?.floorY ?? -0.75
            self.sceneHasTable = link?.hasTable ?? true
            self.sceneStarted = nil
            self.relocalizeLimit = timeout
            self.sceneGaveUp = false
            self.lastSceneState = link == nil ? .none : .relocalizing
        }
        session.delegate = self
        session.delegateQueue = queue
        if link != nil {
            // Backstop in case no frames arrive to run the frame-based timeout.
            let generation = runGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout + 3) {
                guard self.runGeneration == generation, self.sceneState == .relocalizing else { return }
                self.queue.async { self.sceneGaveUp = true }
                self.dropScene()
            }
            session.run(configuration, options: worldMap != nil ? [.resetTracking, .removeExistingAnchors] : [])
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
        clearSavedSpace()
        session = ARSession()
        return session
    }

    /// Forget the scanned room (plane fallback, outdoors).
    func forgetScan() {
        scanLink = nil
        clearSavedSpace()
    }

    /// Shoot in a saved space instead of scanning. With a world map, Capture's next
    /// indoor run loads it and ARKit looks for the room in the camera view; once found,
    /// the plan's origin anchor (saved in the map) places the guide where it was. Without
    /// one (plane-fallback rooms), the guide uses plane detection as before.
    func useSavedSpace(name: String, worldMap: ARWorldMap?, link: SceneLink?, photo: UIImage?) {
        runGeneration += 1
        session.pause()
        pose = nil
        guard let worldMap, let link,
              worldMap.anchors.contains(where: { $0.name == SceneLinkStore.anchorName }) else {
            forgetScan()
            return
        }
        pendingWorldMap = worldMap
        scanLink = link
        savedSpaceName = name
        savedSpacePhoto = photo
        savedSpaceMissed = false
    }

    private func clearSavedSpace() {
        pendingWorldMap = nil
        savedSpaceName = nil
        savedSpacePhoto = nil
        savedSpaceMissed = false
    }

    /// The running session's world map, with the plan's origin anchor in it, for saving
    /// the room just scanned. Nil when ARKit has not mapped enough yet.
    func currentWorldMap() async -> ARWorldMap? {
        await withCheckedContinuation { continuation in
            session.getCurrentWorldMap { map, _ in continuation.resume(returning: map) }
        }
    }

    /// A photo of what the camera sees now.
    func snapshot() -> UIImage? {
        SpacePhoto.make(from: session.currentFrame)
    }

    private static func configuration(outdoor: Bool) -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        // Vertical planes are walls and tall furniture the ghost phone must stay clear of.
        configuration.planeDetection = [.horizontal, .vertical]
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

    // MARK: Self-shoot mode

    /// Look for people in the camera view (about 5 times a second) while on.
    func setDetectsPeople(_ on: Bool) {
        if !on { people = [] }
        queue.async { self.detectsPeopleOnQueue = on }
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
        if savedSpaceName != nil { savedSpaceMissed = true }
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
        verticalPlanes = [:]
        worldWalls = []
        lastWallRefresh = 0
        wallsChanged = false
        wallsChangedForFlip = false
        wallsFrame = nil
        publishedWalls = []
        DispatchQueue.main.async { if !self.seenWalls.isEmpty { self.seenWalls = [] } }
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
                self.planCameraRadius = max(0.3, simd_length(flat))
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
        store(anchors)
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        store(anchors)
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        for anchor in anchors {
            planes[anchor.identifier] = nil
            verticalPlanes[anchor.identifier] = nil
        }
    }

    private func store(_ anchors: [ARAnchor]) {
        for case let plane as ARPlaneAnchor in anchors {
            if plane.alignment == .horizontal {
                planes[plane.identifier] = plane
            } else {
                verticalPlanes[plane.identifier] = plane
            }
        }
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
            if state == .relocalizing, !sceneGaveUp, let started = sceneStarted, now - started > relocalizeLimit {
                sceneGaveUp = true
                DispatchQueue.main.async { self.dropScene() }
                return
            }
        }

        guard tracking else { return }
        if now - lastWallRefresh >= 0.5 {
            lastWallRefresh = now
            refreshWorldWalls()
        }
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
        } else {
            guard let estimate = tableEstimate(cameraY: Double(transform.columns.3.y)) else { return }
            table = estimate
            planFrameNow = updatePlanFrame(table: estimate, camera: transform)
            floorNow = Float(estimate.floorY - estimate.y)
        }
        if wallsChanged || Self.framesDiffer(wallsFrame, planFrameNow) {
            wallsChanged = false
            wallsFrame = planFrameNow
            let walls = planWalls(in: planFrameNow, floor: floorNow)
            if walls != publishedWalls {
                publishedWalls = walls
                DispatchQueue.main.async { self.seenWalls = walls }
            }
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
            let width = anchor.planeExtent.width, depth = anchor.planeExtent.height
            var chooseFlip = false
            if frameTableID != anchor.identifier {
                frameTableID = anchor.identifier
                frameLongAxisZ = depth > width
                chooseFlip = true
            } else if frameLongAxisZ ? width > depth * 1.25 : depth > width * 1.25 {
                // The plane has grown enough to show the other side is the long one.
                frameLongAxisZ.toggle()
                chooseFlip = true
            }
            let x = frameLongAxisZ ? SIMD3<Float>(world.columns.2.x, 0, world.columns.2.z)
                                   : SIMD3<Float>(world.columns.0.x, 0, world.columns.0.z)
            let yaw = atan2(-x.z, x.x)
            let walls = worldWalls.filter { $0.top > center.y + Self.obstacleAboveTable }
            // Where the plan's camera lands for each way round, and whether a wall is in the way.
            func cameraSpot(_ flip: Float) -> SIMD2<Float> {
                let r = simd_quatf(angle: yaw + flip, axis: SIMD3(0, 1, 0))
                let p = center + r.act(SIMD3(planCameraDirection.x, 0, planCameraDirection.y) * planCameraRadius)
                return SIMD2(p.x, p.z)
            }
            func blocked(_ flip: Float) -> Bool {
                let spot = cameraSpot(flip), from = SIMD2(center.x, center.z)
                return walls.contains { wall in
                    GuideFit.crosses(from, spot, wall.segment)
                        || GuideFit.distance(spot, wall.segment) < SceneFit.wallClearance
                }
            }
            if chooseFlip {
                // The way round whose camera spot is not behind a wall; if both or neither
                // are, the one that puts the plan's camera nearer the user.
                let me = SIMD2(user.x, user.z)
                let open0 = !blocked(0), openPi = !blocked(.pi)
                if open0 != openPi {
                    frameFlip = open0 ? 0 : .pi
                } else {
                    frameFlip = simd_distance(cameraSpot(0), me) <= simd_distance(cameraSpot(.pi), me) ? 0 : .pi
                }
            } else if wallsChangedForFlip {
                // A wall found later stands where the camera would go: turn round once
                // if the other side is open.
                let other: Float = frameFlip == 0 ? .pi : 0
                if blocked(frameFlip), !blocked(other) { frameFlip = other }
            }
            wallsChangedForFlip = false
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

    // MARK: Walls

    /// A vertical plane on the floor plan, world coordinates.
    private struct WorldWall: Equatable {
        var segment: SceneLink.Wall
        var bottom: Float
        var top: Float
    }

    private static func framesDiffer(_ a: simd_float4x4?, _ b: simd_float4x4) -> Bool {
        guard let a else { return true }
        let moved = simd_distance(SIMD3(a.columns.3.x, a.columns.3.y, a.columns.3.z),
                                  SIMD3(b.columns.3.x, b.columns.3.y, b.columns.3.z))
        // Cosine of the angle between the frames' x axes.
        let turn = simd_dot(SIMD3(a.columns.0.x, a.columns.0.y, a.columns.0.z),
                            SIMD3(b.columns.0.x, b.columns.0.y, b.columns.0.z))
        return moved > 0.05 || turn < 0.9994 // about 2°
    }

    /// A vertical plane only blocks the camera when it reaches this far above the table top.
    private static let obstacleAboveTable: Float = 0.3

    /// Turns ARKit's vertical planes into floor-plan segments. Small planes (a chair
    /// back, a picture frame) are left out.
    private func refreshWorldWalls() {
        var result: [WorldWall] = []
        for plane in verticalPlanes.values {
            let normal3 = plane.transform.columns.1
            var normal = SIMD2(normal3.x, normal3.z)
            guard simd_length(normal) > 0.7 else { continue }
            normal = simd_normalize(normal)
            let along = SIMD2(-normal.y, normal.x)
            let points = plane.geometry.boundaryVertices.map { plane.transform * SIMD4($0, 1) }
            guard !points.isEmpty else { continue }
            var low = Float.greatestFiniteMagnitude, high = -Float.greatestFiniteMagnitude
            var bottom = Float.greatestFiniteMagnitude, top = -Float.greatestFiniteMagnitude
            var depth: Float = 0
            for p in points {
                let flat = SIMD2(p.x, p.z)
                let t = simd_dot(flat, along)
                low = min(low, t); high = max(high, t)
                bottom = min(bottom, p.y); top = max(top, p.y)
                depth += simd_dot(flat, normal)
            }
            depth /= Float(points.count)
            guard high - low >= 0.4, top - bottom >= 0.5 else { continue }
            let a = along * low + normal * depth, b = along * high + normal * depth
            result.append(WorldWall(segment: SceneLink.Wall(a: a, b: b, height: top - bottom), bottom: bottom, top: top))
        }
        result.sort { ($0.segment.a.x, $0.segment.a.y) < ($1.segment.a.x, $1.segment.a.y) }
        let moved = result.count != worldWalls.count || zip(result, worldWalls).contains { new, old in
            simd_distance(new.segment.a, old.segment.a) > 0.05 || simd_distance(new.segment.b, old.segment.b) > 0.05
                || abs(new.top - old.top) > 0.05
        }
        if moved {
            worldWalls = result
            wallsChanged = true
            wallsChangedForFlip = true
        }
    }

    /// The vertical planes that rise above the table, in plan coordinates.
    private func planWalls(in frame: simd_float4x4, floor: Float) -> [SceneLink.Wall] {
        let inverse = frame.inverse
        let tableY = frame.columns.3.y
        return worldWalls.compactMap { wall in
            guard wall.top > tableY + Self.obstacleAboveTable else { return nil }
            func local(_ p: SIMD2<Float>) -> SIMD2<Float> {
                let q = inverse * SIMD4(p.x, tableY, p.y, 1)
                return SIMD2(q.x, q.z)
            }
            return SceneLink.Wall(a: local(wall.segment.a), b: local(wall.segment.b),
                                  height: wall.top - (tableY + floor))
        }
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
