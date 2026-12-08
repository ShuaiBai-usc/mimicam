<!-- Fill this from Phase 3 of Docs/agent-workflow.md. P5 reviews against Docs/review.md.
     Fill every section; write "None" where there is nothing. -->

## Task

<!-- Task ID and title, e.g. P3-02 · View presets. If this needs an unmerged PR: "Depends on #N" and why. -->

## What changed

-

## Test evidence

<!-- Required. A PR without this goes back before code review. -->

- Rebased on `main` at: <!-- commit hash from `git rev-parse --short origin/main` -->
- Build (last 3 lines of `build/pr-build.log`):

```
```

- New warnings vs the baseline from `main`: <!-- None, or list them -->
- Simulator: <!-- e.g. iPhone 16, iOS 18.2 -->
- Device: <!-- model and iOS version, or "Not tested on a device" -->
- Reached my screens in the running app from Home: <!-- yes, and the taps that get there -->
- Gemini live call (if this task calls Gemini): <!-- shot count and one summary it returned, or "Not applicable" -->

## Screens vs Figma

<!-- One row per screen. Drag the simulator screenshot (build/evidence/<TASK-ID>/) into the right column. Do not commit screenshots. -->

| Figma frame | This PR |
|---|---|
| | |

## Deviations from Figma

<!-- Every difference, however small. "None" only if there are none. Include DESIGN-GAP items. -->

## Acceptance checks

<!-- Every check from the task card. [x] + how: simulator, preview, or device (which iPhone). [ ] + why not.
     Camera, AR, scan, recording, location and Photos checks count only on a device. -->

- [ ]

## Mocked or not verified

<!-- What still runs on a Mock, and what you could not check. -->

## Outside my folders

<!-- Files outside your task card's list, and the owner who agreed. "None" if none. -->

## Contract

- [ ] No changes to `Shared/Models` or `ServiceProtocols.swift` (or P5 has approved them)
- [ ] No secrets, no edits to `project.pbxproj`
