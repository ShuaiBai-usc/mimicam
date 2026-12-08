// Turns raw alignment numbers into what the Capture screen shows: one
// instruction, which edge glows and how strongly, and whether the shot is
// locked. Also the light hints (P4-06) and the outdoor turn (P4-07).
// Pure functions, no ARKit, so they run in previews and on the simulator.
// Owner: P4. Task cards: Docs/tasks/P4-03.md, P4-06.md, P4-07.md

import Foundation

enum GlowEdge: Hashable {
    case top, bottom, leading, trailing
}

struct GuidanceState: Equatable {
    enum Arrow: Equatable {
        case up, down, left, right
    }

    var text: String
    var arrow: Arrow?
    var edge: GlowEdge?
    /// 0 to 1: how far off the phone is, for the edge glow.
    var strength: Double
    var isLocked: Bool

    static let locked = GuidanceState(text: "Locked", arrow: nil, edge: nil, strength: 1, isLocked: true)
}

enum GuidanceEngine {
    /// No instruction below these errors (task card P4-03: 3 cm or 3°).
    static let heightTolerance = 0.03     // m
    static let tiltTolerance = 3.0        // degrees
    static let distanceTolerance = 0.05   // m
    static let turnTolerance = 15.0       // degrees, outdoors

    /// One instruction at a time, in this order: turn (outdoors), height, distance, tilt.
    /// - Parameters:
    ///   - distanceDelta: meters, positive means move closer. Nil when unknown.
    ///   - turnDelta: degrees, positive means turn right. Nil indoors.
    ///   - sunPhrase: where the sun should end up, e.g. "behind your left shoulder".
    static func evaluate(_ guidance: Guidance,
                         distanceDelta: Double? = nil,
                         turnDelta: Double? = nil,
                         sunPhrase: String? = nil) -> GuidanceState {
        if let turn = turnDelta, abs(turn) > turnTolerance {
            let right = turn > 0
            var text = "Turn \(Int(abs(turn).rounded()))° \(right ? "right" : "left")"
            if let sunPhrase { text += " so the sun is \(sunPhrase)" }
            return GuidanceState(text: text, arrow: right ? .right : .left, edge: right ? .trailing : .leading,
                                 strength: strength(abs(turn), turnTolerance), isLocked: false)
        }
        if abs(guidance.heightDelta) > heightTolerance {
            let up = guidance.heightDelta > 0
            let cm = centimeters(guidance.heightDelta)
            return GuidanceState(text: up ? "Raise \(cm) cm" : "Lower \(cm) cm", arrow: up ? .up : .down,
                                 edge: up ? .top : .bottom,
                                 strength: strength(abs(guidance.heightDelta), heightTolerance), isLocked: false)
        }
        if let distance = distanceDelta, abs(distance) > distanceTolerance {
            let closer = distance > 0
            let cm = centimeters(distance)
            return GuidanceState(text: closer ? "Move closer \(cm) cm" : "Move back \(cm) cm",
                                 arrow: closer ? .up : .down, edge: closer ? .top : .bottom,
                                 strength: strength(abs(distance), distanceTolerance), isLocked: false)
        }
        if abs(guidance.tiltDelta) > tiltTolerance {
            let up = guidance.tiltDelta > 0
            let degrees = Int(abs(guidance.tiltDelta).rounded())
            return GuidanceState(text: up ? "Tilt up \(degrees)°" : "Tilt down \(degrees)°", arrow: up ? .up : .down,
                                 edge: up ? .top : .bottom,
                                 strength: strength(abs(guidance.tiltDelta), tiltTolerance), isLocked: false)
        }
        return .locked
    }

    /// Horizontal distance from the plan's camera to the origin (the subject).
    static func targetDistance(_ plan: ShotPlan) -> Double {
        hypot(plan.camera.position.x, plan.camera.position.z)
    }

    /// Shown during recording, from the plan's camera move (Figma 169:1532 "Lower slowly").
    static func moveHint(_ move: CameraMove) -> (text: String, arrow: GuidanceState.Arrow?) {
        switch move.type {
        case .staticShot:
            return ("Hold steady", nil)
        case .pushIn:
            return ("Push in slowly", GuidanceState.Arrow.up)
        case .pullOut:
            return ("Pull back slowly", GuidanceState.Arrow.down)
        case .pan:
            return ("Pan slowly", GuidanceState.Arrow.right)
        case .orbit:
            return ("Circle slowly", GuidanceState.Arrow.right)
        case .tilt:
            let down = move.end.tiltDeg < 0
            return (down ? "Tilt down slowly" : "Tilt up slowly", down ? GuidanceState.Arrow.down : GuidanceState.Arrow.up)
        }
    }

    // MARK: Outdoor turn (P4-07)

    /// Bearing of a horizontal direction in plan coordinates, in degrees:
    /// 0 points at the camera's side of the subject (+z), 90 at the camera's right (+x).
    /// Seen from above this runs counterclockwise, the opposite of a compass.
    static func planBearing(x: Double, z: Double) -> Double {
        atan2(x, z) * 180 / .pi
    }

    /// How far to turn the whole setup so the sun falls where the plan's key light is.
    /// - Parameters:
    ///   - sunAzimuth: compass degrees, 0 north, 90 east.
    ///   - cameraHeading: compass degrees the phone's camera is pointing.
    /// - Returns: degrees to turn (positive is right) and where the sun ends up for the
    ///   person in the shot, who faces the camera. Nil if the plan has no lights.
    static func turnDelta(plan: ShotPlan, sunAzimuth: Double, cameraHeading: Double) -> (turn: Double, phrase: String)? {
        guard let key = plan.lights.first(where: { $0.role == .key }) ?? plan.lights.first else { return nil }
        var camera = (x: plan.camera.position.x, z: plan.camera.position.z)
        if hypot(camera.x, camera.z) < 0.01 { camera = (0, 1) }   // top-down shots: treat as straight in front
        // Key light angle around the subject, measured from the subject-to-camera direction.
        let keyAngle = normalize(planBearing(x: key.position.x, z: key.position.z) - planBearing(x: camera.x, z: camera.z))
        // Subject-to-camera has compass bearing heading + 180; plan angles run the other way round.
        // The key's compass bearing is (heading + 180) - keyAngle. Setting it equal to the sun:
        let wantedHeading = sunAzimuth - 180 + keyAngle
        let turn = normalize(wantedHeading - cameraHeading)
        return (turn, sunPhrase(keyAngle: keyAngle))
    }

    /// The camera's right is the subject's left, since the subject faces the camera.
    static func sunPhrase(keyAngle: Double) -> String {
        let side = keyAngle > 0 ? "left" : "right"
        let angle = abs(keyAngle)
        if angle > 110 { return "behind your \(side) shoulder" }
        if angle < 45 { return "in front of you" }
        return "on your \(side)"
    }

    /// Degrees in -180...180.
    static func normalize(_ degrees: Double) -> Double {
        var d = degrees.truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }

    private static func centimeters(_ meters: Double) -> Int {
        Int((abs(meters) * 100).rounded())
    }

    private static func strength(_ error: Double, _ tolerance: Double) -> Double {
        min(1, max(0.3, error / (tolerance * 5)))
    }
}

// MARK: - Light check (P4-06)

struct LightReading: Equatable {
    /// ARKit ambient intensity in lumens; about 1000 is a well-lit scene.
    var lumens: Double
    /// Kelvin; daylight is about 5500 to 6500, a warm lamp about 2700.
    var kelvin: Double
}

enum LightAdvisor {
    // VERIFY on device and write the readings you tuned them from (task card P4-06).
    static let darkLumens = 400.0
    static let warmKelvin = 4000.0
    static let daylightKelvin = 5000.0

    /// At most one hint. Only shown once the phone is in position.
    static func hint(_ light: LightReading, daylightPlan: Bool, outdoor: Bool) -> String? {
        if light.lumens < darkLumens {
            return outdoor ? "Too dark: wait for more light or move out of the shade"
                           : "Too dark: open the curtains or move closer to the window"
        }
        if daylightPlan, !outdoor, light.kelvin < warmKelvin {
            return "Warm light mixed with daylight: turn off the lamps"
        }
        return nil
    }

    /// "Bright · daylight", "Dim · warm" for the Light row in Your space.
    static func summary(_ light: LightReading) -> String {
        let brightness = light.lumens < darkLumens ? "Dim" : "Bright"
        let tone: String
        if light.kelvin < warmKelvin { tone = "warm" }
        else if light.kelvin < daylightKelvin { tone = "neutral" }
        else { tone = "daylight" }
        return "\(brightness) · \(tone)"
    }

    /// The plan counts as daylight when a window lights it, or when shooting outdoors.
    static func isDaylightPlan(_ plan: ShotPlan, outdoor: Bool) -> Bool {
        outdoor || plan.lights.contains { $0.gear == .window || $0.role == .window }
    }
}
