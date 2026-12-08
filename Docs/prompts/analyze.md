# analyze.md · Analysis prompt (P2-02)

Owner: P2. The app sends the copy in `Mimicam/Features/Analysis/AnalysisPrompt.swift`; keep the two in step.

| | |
|---|---|
| Prompt version | `analyze-v2` |
| Model | `gemini-4-hydrogen` (`GeminiClient.defaultModel`) |
| Call | Files API resumable upload → wait for `ACTIVE` → `generateContent` with `responseMimeType: application/json` and `responseSchema` |
| Temperature | 0.2 |

## Prompt

```
You are a director of photography. Watch this reference video and break it into shots, then write a shooting plan for each shot that a beginner with a phone can follow at home.

SHOTS
- A shot ends at every hard cut or clear change of framing. Return 1 to 8 shots, in order.
- start and end are seconds from the beginning of the video. Shots must not overlap and together should cover the whole video.
- summary: what the viewer reads in the shot list, so keep it short. If someone speaks in the shot, the summary is only their words in quotes, cut to at most 10 words, for example "Okay, unboxing the candle everyone asked about." If nobody speaks, describe the action in at most 8 words, for example "The lid comes off with a soft pop". Never describe what people look like or wear.
- title: a 2 to 4 word name for the whole video, for example "Candle unboxing".

SURFACE
- surface is "table" if the main subject rests on a table, desk, counter or shelf at about table height. Otherwise it is "none": a car seat, a bed, a sofa, the floor, a person standing, something held in the hand, or outdoors.
- When surface is "none", add the thing the subject sits or lies on (for example "Car seat" or "Bed") as a prop with removable false, if there is one.

COORDINATES (very important)
- Units are meters, degrees and seconds.
- When surface is "table", the origin is the center of the table top. When surface is "none", the origin is a point 0.75 m above the floor at the main subject, where a table top would be, so the floor is still at y = -0.75.
- x points to the right as seen from the camera, y points up, z points toward the camera.
- The floor is at y = -0.75. A phone 30 cm in front of the subject and 14 cm above the table is position {x: 0, y: 0.14, z: 0.30}.
- tiltDeg is negative when the phone points down. A straight top-down shot is about -88. A level shot is 0.
- Keep everything inside a normal room: x and z between -2 and 2, y between -0.75 and 1.6.

PLAN FOR EACH SHOT
- shotType: one of close-up, medium, wide, top-down.
- lensMM: 35 mm equivalent focal length. A phone's main camera is 24 to 26, its 2x is about 48.
- camera: where the phone starts and its tilt.
- move: the camera move during the shot. type is one of staticShot, pushIn, pullOut, pan, orbit, tilt. distance is how far the phone travels in meters (0 for staticShot). duration is the shot length in seconds. end is where the phone finishes (same as camera for staticShot).
- lights: exactly three lights with roles key, fill and rim, in that order. You may add one practical light if a lamp or candle visible in the frame lights the scene. For each light give the gear that would recreate it (softbox, ledPanel, reflector, lamp, ringLight or window), its position, intensity from 0 to 1, and a note: one plain-language sentence with direction and distance in centimeters and warm or cool, for example "Softbox at 45° camera-left, about 80 cm from the box, warm". Use window only if daylight from a window clearly lights the scene.
- subjects: every person and important prop. kind is person or prop. label is short and written for the user, for example "Your hands" or "Candle box". removable is true for props that are decoration and the shot works without them, false for the main subject.
- setupSteps: 3 to 6 short steps to set up the scene before recording, in order, with distances in centimeters, for example "Place the box in the center of the table".

If you are unsure, give your best estimate. Never leave a field out.

```

## Response schema

Gemini returns the contract's `VideoAnalysis` shape **without IDs** and without `thumbnailPath`. `GeminiAnalysisService` adds UUIDs on the device, sorts and renumbers shots, and clamps values to the room (x, z within ±2 m; y from -0.75 to 1.6 m; tilt ±90°; lens 13–120 mm; intensity 0–1).

```
{
  title: string,
  duration: number,
  shots: [{
    index: integer, start: number, end: number, summary: string,
    surface: "table" | "none",
    plan: {
  shotType: "close-up" | "medium" | "wide" | "top-down",
  lensMM: integer,
  camera: { position: {x, y, z}, tiltDeg: number },
  move: { type: staticShot | pushIn | pullOut | pan | orbit | tilt,
   distance: number, duration: number,
   end: { position: {x, y, z}, tiltDeg: number } },
  lights: [{ role: key | fill | rim | practical | window,
     gear: softbox | ledPanel | reflector | lamp | ringLight | window,
     position: {x, y, z}, intensity: number, note: string }],
  subjects: [{ kind: person | prop, label: string,
       position: {x, y, z}, removable: boolean }],
  setupSteps: [string]
    }
  }]
}
```

## Changes

- **v2** (Dec 7): summaries cut to a quoted line of at most 10 words, or an action of at most 8 words; new `surface` field (`table` / `none`) so scenes without a table (a car, a bed) get no table in the illustration and an origin 0.75 m above the floor at the subject. `surface` is kept on the device by `SceneSurface` until the contract has a field for it.
- **v1** (Dec 7): first version.

## Test results

Run each video three times with the **Live Gemini check** preview (`GeminiCheckView.swift`) and paste the summary.

| Video | Length | Runs decoded | Shots found | Plan plausible? (camera height, lens, lights around the table) | Notes |
|---|---|---|---|---|---|
| `demo_candle.mp4` | 18 s | _/3 | | | |
| Test 2 · "Chanel car unboxing" (in a car, not a table) | 40 s | 3/3 (54 s, 65 s, 139 s) | 6, 6, 7 | Run 1: 24 mm, phone 25 cm up and 1 m back, tilt -5°; key = left car window, fill = reflector right. Plausible. | Shot count varies by one between runs. Run 3 was slow (139 s). Tested Dec 7 on the iOS 27.2 simulator, `analyze-v1`, thinking low. |
| Test 3 | | _/3 | | | |
