# Data contract

The types are code, not prose: `Mimicam/Shared/Models/Contract.swift` and `Mimicam/Shared/Services/ServiceProtocols.swift`. This page explains the conventions behind them. Owner: P5. Frozen Monday 11:00.

## Units and coordinates

- Meters, degrees, seconds.
- Origin at the **center of the table top**. x to the right (as seen from the camera), y up, z toward the camera.
- So a phone 30 cm in front of the box and 14 cm above the table is `position: {x: 0, y: 0.14, z: 0.30}`.
- `tiltDeg` is negative when the phone points down. Top-down shots are about `-88`.
- The floor is at `y = -(table height)`, about `-0.75`.

## Who fills what

| Field | Filled by |
|---|---|
| `VideoAnalysis`, `Shot` (except `thumbnailPath`), `ShotPlan` | Gemini (P2), through `AnalysisService` |
| `Shot.thumbnailPath` | AVFoundation after analysis (P2-03) |
| Adjusted `ShotPlan` after scan and gear check | `PlanAdapter` (P2-05) |
| `RoomScan` | `RoomScanner` and the scan screen (P4) |
| `Take`, `TakeScore` | Capture (P4) and `ScoringService` (P5) |
| `Project` | Created after analysis, saved by `ProjectStore` (P5) |

## Changes after the freeze

- **Dec 8 (P5-03):** `VideoAnalysis.title` is `var` instead of `let`, so a project can be renamed. Decoding and saved data are unchanged.

## JSON rules

The mocks in `Mimicam/Resources/Mocks/` decode with a plain `JSONDecoder()`, and so must the Gemini output after P2 maps it.

- IDs are UUID strings, for example `"6F1E2D3C-0000-4000-8000-000000000064"`. Gemini will not produce valid UUIDs reliably: P2 generates them on the device when mapping the response.
- Enums use their raw value: `"staticShot"`, `"pushIn"`, `"ledPanel"`, `"key"`.
- Optional fields (`thumbnailPath`, `room`, `table`, `score`, `referenceVideoPath`) may be missing.
- Fields with a default value in Swift (`Take.isKept`, `Project.updatedAt`) are still **required** when decoding JSON. Only the app creates these types, so this matters for saved data, not for Gemini.

## Services

Every protocol has a Mock in `Shared/Services/Mocks/MockServices.swift` that returns the candle demo data. Features build against the protocol and the Mock first; nobody waits for anybody.

| Protocol | Live version by | Main call |
|---|---|---|
| `AnalysisService` | P2 | `analyze(videoURL:) async throws -> VideoAnalysis` |
| `PlanAdapter` | P2 | `adapt(plan:room:gear:) async throws -> ShotPlan` |
| `RoomScanner` | P4 | `supportsLiDAR`, `savedScan()`, `save(_:)`; the scan UI lives in `Features/Scan` |
| `CaptureService` | P4 | `guidance(target:referenceFrame:) -> AsyncStream<Guidance>`, `record(duration:) async throws -> URL` |
| `ScoringService` | P5 | `score(take:reference:referenceVideo:) async -> TakeScore` |
| `EditService` | P5 | `build(project:) async throws -> URL`, `exportToPhotos(_:)` |
| `ProjectStore` | P5 | `loadAll()`, `save(_:)`, `delete(id:)` |

Views read `@Environment(\.services)`. The app launches with `Services.forLaunch()`; owners switch their Live version on there.

## Changing the contract

After Monday 11:00: post the change in the group chat with the reason, P5 updates `Contract.swift`, the mocks and this page in one PR, everyone pulls. Agents never edit contract types in a feature branch.
