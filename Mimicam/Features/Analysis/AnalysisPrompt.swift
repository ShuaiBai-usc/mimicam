// The analysis prompt and the response schema Gemini must follow.
// Owner: P2. Task cards: Docs/tasks/P2-01.md, P2-02.md
//
// Keep this file and Docs/prompts/analyze.md in step: the Markdown copy is
// what the team reviews, this file is what the app sends.

import Foundation

enum AnalysisPrompt {
    static let version = "analyze-v2"

    static let text = """
    You are a director of photography. Watch this reference video and break it into shots, \
    then write a shooting plan for each shot that a beginner with a phone can follow at home.

    SHOTS
    - A shot ends at every hard cut or clear change of framing. Return 1 to 8 shots, in order.
    - start and end are seconds from the beginning of the video. Shots must not overlap and \
    together should cover the whole video.
    - summary: what the viewer reads in the shot list, so keep it short. If someone speaks in \
    the shot, the summary is only their words in quotes, cut to at most 10 words, for example \
    "Okay, unboxing the candle everyone asked about." If nobody speaks, describe the action in \
    at most 8 words, for example "The lid comes off with a soft pop". Never describe what \
    people look like or wear.
    - title: a 2 to 4 word name for the whole video, for example "Candle unboxing".

    SURFACE
    - surface is "table" if the main subject rests on a table, desk, counter or shelf at about \
    table height. Otherwise it is "none": a car seat, a bed, a sofa, the floor, a person standing, \
    something held in the hand, or outdoors.
    - When surface is "none", add the thing the subject sits or lies on (for example "Car seat" or \
    "Bed") as a prop with removable false, if there is one.

    COORDINATES (very important)
    - Units are meters, degrees and seconds.
    - When surface is "table", the origin is the center of the table top. When surface is "none", \
    the origin is a point 0.75 m above the floor at the main subject, where a table top would be, \
    so the floor is still at y = -0.75.
    - x points to the right as seen from the camera, y points up, z points toward the camera.
    - The floor is at y = -0.75. A phone 30 cm in front of the subject and 14 cm above the \
    table is position {x: 0, y: 0.14, z: 0.30}.
    - tiltDeg is negative when the phone points down. A straight top-down shot is about -88. \
    A level shot is 0.
    - Keep everything inside a normal room: x and z between -2 and 2, y between -0.75 and 1.6.

    PLAN FOR EACH SHOT
    - shotType: one of close-up, medium, wide, top-down.
    - lensMM: 35 mm equivalent focal length. A phone's main camera is 24 to 26, its 2x is about 48.
    - camera: where the phone starts and its tilt.
    - move: the camera move during the shot. type is one of staticShot, pushIn, pullOut, pan, \
    orbit, tilt. distance is how far the phone travels in meters (0 for staticShot). duration is \
    the shot length in seconds. end is where the phone finishes (same as camera for staticShot).
    - lights: exactly three lights with roles key, fill and rim, in that order. You may add one \
    practical light if a lamp or candle visible in the frame lights the scene. For each light give \
    the gear that would recreate it (softbox, ledPanel, reflector, lamp, ringLight or window), its \
    position, intensity from 0 to 1, and a note: one plain-language sentence with direction and \
    distance in centimeters and warm or cool, for example "Softbox at 45° camera-left, about 80 cm \
    from the box, warm". Use window only if daylight from a window clearly lights the scene.
    - subjects: every person and important prop. kind is person or prop. label is short and \
    written for the user, for example "Your hands" or "Candle box". removable is true for props \
    that are decoration and the shot works without them, false for the main subject.
    - setupSteps: 3 to 6 short steps to set up the scene before recording, in order, with \
    distances in centimeters, for example "Place the box in the center of the table".

    If you are unsure, give your best estimate. Never leave a field out.
    """

    // MARK: - Response schema (Gemini OpenAPI subset)

    static let schema: [String: Any] = object([
        ("title", string()),
        ("duration", number()),
        ("shots", array(object([
            ("index", integer()),
            ("start", number()),
            ("end", number()),
            ("summary", string()),
            ("surface", string(oneOf: ["table", "none"])),
            ("plan", planSchema),
        ]))),
    ])

    static let planSchema: [String: Any] = object([
        ("shotType", string(oneOf: ["close-up", "medium", "wide", "top-down"])),
        ("lensMM", integer()),
        ("camera", cameraSpec),
        ("move", object([
            ("type", string(oneOf: MoveType.allCases.map(\.rawValue))),
            ("distance", number()),
            ("duration", number()),
            ("end", cameraSpec),
        ])),
        ("lights", array(object([
            ("role", string(oneOf: ["key", "fill", "rim", "practical", "window"])),
            ("gear", string(oneOf: ["softbox", "ledPanel", "reflector", "lamp", "ringLight", "window"])),
            ("position", vec3),
            ("intensity", number()),
            ("note", string()),
        ]))),
        ("subjects", array(object([
            ("kind", string(oneOf: ["person", "prop"])),
            ("label", string()),
            ("position", vec3),
            ("removable", boolean()),
        ]))),
        ("setupSteps", array(string())),
    ])

    private static let vec3: [String: Any] = object([
        ("x", number()), ("y", number()), ("z", number()),
    ])

    private static let cameraSpec: [String: Any] = object([
        ("position", vec3),
        ("tiltDeg", number()),
    ])

    // MARK: - Schema helpers

    /// An object whose properties are all required, kept in the given order.
    private static func object(_ properties: [(String, [String: Any])]) -> [String: Any] {
        var props: [String: Any] = [:]
        for (name, value) in properties { props[name] = value }
        let names = properties.map(\.0)
        return ["type": "OBJECT", "properties": props, "required": names, "propertyOrdering": names]
    }

    private static func array(_ items: [String: Any]) -> [String: Any] {
        ["type": "ARRAY", "items": items]
    }

    private static func string(oneOf values: [String]? = nil) -> [String: Any] {
        var result: [String: Any] = ["type": "STRING"]
        if let values { result["enum"] = values }
        return result
    }

    private static func number() -> [String: Any] { ["type": "NUMBER"] }
    private static func integer() -> [String: Any] { ["type": "INTEGER"] }
    private static func boolean() -> [String: Any] { ["type": "BOOLEAN"] }
}
