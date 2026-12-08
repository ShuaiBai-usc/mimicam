// Shared data contract. Frozen Monday 11:00.
// Owner: P5. Do not change these types in a feature branch: post the change
// in the group chat, P5 updates this file and Docs/contract.md, everyone pulls.
//
// Units: meters, degrees, seconds.
// Coordinates: origin at the center of the table top, x to the right,
// y up, z toward the camera.

import Foundation

// MARK: - Analysis of the reference video

struct VideoAnalysis: Codable, Identifiable, Hashable {
    let id: UUID
    /// Editable: the user can rename a project (Project more 74:893).
    var title: String
    let duration: Double
    var shots: [Shot]
}

struct Shot: Codable, Identifiable, Hashable {
    let id: UUID
    let index: Int
    let start: Double
    let end: Double
    /// One line describing the action, e.g. "The lid comes off with a soft pop".
    let summary: String
    /// Filled by AVFoundation after analysis, never by Gemini.
    var thumbnailPath: String?
    var plan: ShotPlan

    var duration: Double { end - start }
}

struct ShotPlan: Codable, Hashable {
    /// close-up, medium, wide, top-down
    var shotType: String
    /// 35 mm equivalent focal length.
    var lensMM: Int
    /// Start pose of the phone.
    var camera: CameraSpec
    var move: CameraMove
    /// Usually key, fill and rim.
    var lights: [LightSpec]
    /// People and props. Each can be removed by long-press if `removable`.
    var subjects: [Subject]
    /// Scene tab checklist, in order.
    var setupSteps: [String]
}

struct Vec3: Codable, Hashable {
    var x: Double
    var y: Double
    var z: Double
}

struct CameraSpec: Codable, Hashable {
    var position: Vec3
    /// Negative tilts the phone down.
    var tiltDeg: Double
}

struct CameraMove: Codable, Hashable {
    var type: MoveType
    var distance: Double
    var duration: Double
    var end: CameraSpec
}

enum MoveType: String, Codable, CaseIterable, Hashable {
    case staticShot, pushIn, pullOut, pan, orbit, tilt
}

struct LightSpec: Codable, Identifiable, Hashable {
    let id: UUID
    var role: LightRole
    var gear: GearKind
    var position: Vec3
    /// 0 to 1.
    var intensity: Double
    /// Plain-language instruction or substitution, e.g. "Window works as key".
    var note: String
}

enum LightRole: String, Codable, CaseIterable, Hashable {
    case key, fill, rim, practical, window
}

struct Subject: Codable, Identifiable, Hashable {
    let id: UUID
    var kind: SubjectKind
    var label: String
    var position: Vec3
    var removable: Bool
}

enum SubjectKind: String, Codable, Hashable {
    case person, prop
}

// MARK: - Gear

enum GearKind: String, Codable, CaseIterable, Hashable {
    case softbox, ledPanel, reflector, tripod, gimbal, lamp, ringLight, slider, phoneOnly, window
}

// MARK: - The user's space

/// From RoomPlan, or from ARKit plane detection on devices without LiDAR.
struct RoomScan: Codable, Hashable {
    /// Width (x), height (y) and depth (z) of the room.
    var size: Vec3
    var windows: [Opening]
    var walls: [Plane]
    /// Center, size and height of the table top. Nil if no table was found.
    var table: Plane?
}

struct Opening: Codable, Hashable {
    var center: Vec3
    var width: Double
    var height: Double
    /// Unit vector pointing into the room.
    var facing: Vec3
}

struct Plane: Codable, Hashable {
    var center: Vec3
    var size: Vec3
}

// MARK: - Takes and projects

struct Take: Codable, Identifiable, Hashable {
    let id: UUID
    let shotID: UUID
    var videoPath: String
    var score: TakeScore?
    var isKept: Bool = false
}

/// Each value is 0 to 100.
struct TakeScore: Codable, Hashable {
    var framing: Int
    var move: Int
    var timing: Int
    var total: Int
}

struct Project: Codable, Identifiable, Hashable {
    let id: UUID
    var analysis: VideoAnalysis
    var room: RoomScan?
    var gear: [GearKind]
    var takes: [Take]
    /// File path of the reference video (bundled demo or picked from Photos).
    var referenceVideoPath: String?
    var updatedAt: Date = Date()
}
