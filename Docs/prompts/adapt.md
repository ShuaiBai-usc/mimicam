# adapt.md · Plan adaptation prompt (P2-05)

Owner: P2. The app sends the copy in `Mimicam/Features/Analysis/GeminiPlanAdapter.swift` (`AdaptPrompt.text`); keep the two in step.

| | |
|---|---|
| Prompt version | `adapt-v1` |
| Model | same as analysis (`GeminiClient.defaultModel`) |
| Call | text-only `generateContent`, `responseSchema` = `AnalysisPrompt.planSchema` (a `ShotPlan` without IDs) |
| Input | the shot's `ShotPlan` as JSON, the `RoomScan` as JSON, the gear list in plain words |

## How the answer is used

1. Gemini's plan is decoded with the same mapping as the analysis (`RawPlan`).
2. `GeminiPlanAdapter.merge` keeps the original light and subject IDs and the subjects' kinds and labels, so P3's checklists and long-press remove keep working.
3. `PlanAdapterRules.adapt` always runs last, as a guard:
   - lights stay 15 cm and the camera 20 cm inside the walls (walls from the scan; size around the table if there are none); a setup step says so when something moved;
   - any light whose gear the user does not own is swapped: key prefers softbox → LED panel → window → ring light → desk lamp; fill prefers softbox → LED panel → reflector → window → desk lamp → ring light; rim prefers LED panel → desk lamp → ring light. A window is used once, placed 30 cm inside the opening, and the note says it replaces the missing light;
   - a push in, pull out or orbit without a slider or gimbal adds the step "No slider today: hold the phone with both hands and move it slowly and steadily."
4. If the call fails, or DemoMode is on, step 3 runs on its own.

## Prompt

See `AdaptPrompt.text` in `GeminiPlanAdapter.swift`. `{PLAN}`, `{ROOM}` and `{GEAR}` are filled in at run time.

## Test results

Run "Adapt shot 1: apartment room, tripod + desk lamp" in the Gemini check (candle shot 1 has a softbox key; the apartment scan has a window on the left).

| Run | Path | Key light | Inside room | Notes |
|---|---|---|---|---|
| Gemini, Dec 7 (iOS 27.2 simulator) | Gemini + rules, 5 s | softbox → **window**, note "No softbox today: the window works as your key light. Keep it on your left, about 120 cm from the subject." | yes | Fill and rim both became the desk lamp: fixed after this run, each owned light is now used once (rim is then marked skippable). |
| Rules only (DemoMode) | rules | | | to run |
