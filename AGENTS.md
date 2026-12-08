# AGENTS.md

Rules for every coding agent (Claude Code, Codex, Cursor, Copilot or any other) working in this repo. Read this file in full before you touch anything, then read your task card in `Docs/tasks/`.

## Every session: follow `Docs/agent-workflow.md`

Before you write any code, open `Docs/agent-workflow.md` and work through it phase by phase: start from the latest `main`, check that `main` builds, check your inputs exist, list the files you will touch, and tell your human your plan. Then code, verify in the running app, and open the PR with the results. Its "Stop and ask your human" list overrides anything that would let you work around a problem.

How to set up the machine, build, run in the simulator and on an iPhone, and fix common failures: `Docs/local-setup.md`. A session that only builds, runs or demos the app, with no task card, follows `Docs/local-setup.md` alone.

If you are reviewing or merging a PR for P5, follow `Docs/review.md` instead.

## What we are building

mimicam is a native iPhone app: paste or upload a reference video, get it split into shots with a 3D shooting plan for each, scan your own room, check your gear, follow an AR guide to record each shot, then get an automatic edit that follows the original cuts. Tagline: "See it. Mimic it."

Sources of truth, in this order:

1. **Your task card** in `Docs/tasks/<ID>.md`: what to build, which files you may touch, how it is accepted.
2. **The data contract**: `Mimicam/Shared/Models/Contract.swift` and the protocols in `Mimicam/Shared/Services/ServiceProtocols.swift` (explained in `Docs/contract.md`).
3. **Figma** file `579`, page `v4 · Hi-fi prototype`, for every visual decision (see "Figma is the spec" below).
4. **The PRD** (linked in `README.md`) for product behavior that Figma cannot show.

If two of these disagree, stop and ask your human. Do not pick one yourself.

## Stack

- Swift 5.10+, SwiftUI, iOS 17.0, iPhone only, portrait, light mode.
- Apple frameworks only: SceneKit, ARKit, RoomPlan, AVFoundation, Vision, PhotosUI, PhotoKit, SwiftData, Core Image.
- No third-party packages unless your task card names one.
- Gemini is called over HTTPS with `URLSession`. The key comes from `AppConfig.geminiAPIKey`.

## Repo map and ownership

Edit only the folders your task card lists. Anything else goes through a PR that its owner approves.

| Path | Owner | What lives there |
|---|---|---|
| `AGENTS.md`, `Docs/`, `.github/` | P5 | Agent rules, contract notes, task cards, PR template |
| `Mimicam/Shared/` | P5 | Models, service protocols, mocks, utilities |
| `Mimicam/Resources/Mocks/` | P5 | Mock JSON, demo video |
| `Mimicam/App/`, `Mimicam/DesignSystem/` | P1 | App entry, router, tab bar, tokens, components |
| `Mimicam/Features/Home`, `Onboarding`, `Library`, `Discover`, `Profile` | P1 | |
| `Mimicam/Features/Import`, `Analysis` | P2 | Gemini analysis, Reading, shot list, Analyzing |
| `Mimicam/Features/Plan`, `GearCheck` | P3 | 3D plan, gear check |
| `Mimicam/Features/Scan`, `Capture` | P4 | Room scan, AR guidance, recording |
| `Mimicam/Features/Review`, `Edit` | P5 | Take review, scoring, auto edit, export |
| `Mimicam.xcodeproj`, `Config/` | P1 | Project settings |

Live service implementations go in the owner's feature folder (for example `Features/Analysis/GeminiAnalysisService.swift`), then the owner switches it on in `Services.forLaunch()`.

## Figma is the spec

The Figma prototype is not inspiration. Build what it shows.

1. Before you write a screen, read its frame. Use the Figma MCP (`get_design_context` and `get_screenshot` on the node ID from your task card). If the MCP is not available, use the PNG in `Docs/frames/<node-id>.png`. If neither exists, stop and ask.
2. Colors, type, spacing, radii and sizes come only from `DS` in `Mimicam/DesignSystem/Tokens.swift`. If the frame uses a value that `DS` does not have, do not hardcode it: note it in your PR and ask P1 to add the token.
3. Use the components in `Mimicam/DesignSystem/` and the mapping in `Docs/design-map.md`. Do not build a second version of a component that exists.
4. Copy every piece of text exactly as it is in the frame: titles, buttons, hints, units.
5. Add nothing the frame does not show: no extra buttons, hints, badges, icons or dividers.
6. If the frame does not cover a state you need (loading, empty, error, permission denied), do not design one. Use the plainest system control, mark it `// DESIGN-GAP:` in code and list it in your PR.
7. The 3D plan and AR screens in Figma are illustrations. Match their look (colors, line style, labels); take geometry from the plan data.
8. Figma cannot show motion. Durations and easing come from your task card. If the card is silent, use `.smooth(duration: 0.35)`.
9. Every difference from Figma goes in the PR under "Deviations from Figma". An undisclosed difference is a bug.
10. The v4 page is frozen at Monday 11:00. Design changes after that go through P1, who updates Figma, `Docs/frames/` and the group chat together.

Frames are 393 x 852 pt. Compare against the iPhone 16 simulator, which has the same size. Without one, use the simulator `Docs/local-setup.md` step 2 picks and compare layout, text and components rather than pixel positions.

## Code rules

- Use only the types in `Shared/Models`. Never redefine or extend a contract type locally. If the contract is missing something, stop and ask: P5 changes it for everyone.
- Call services only through `@Environment(\.services)`. Never instantiate a Live service inside a view.
- Every view has a `#Preview` that runs on mock data (`.environment(\.services, .mock)`).
- File names must be unique across the whole `Mimicam/` folder, and do not put `README.md` or other docs inside `Mimicam/`. Xcode's synchronized folder copies every non-code file into the app bundle, and two files with the same name break the build.
- Do not edit `Mimicam.xcodeproj/project.pbxproj` by hand. New files are picked up automatically because `Mimicam/` is a synchronized folder. Build settings change only through P1.
- Keep the type names of the placeholder screens (`PlanView`, `CaptureView` and so on). The router uses them.
- Async work uses `async`/`await`. Update UI state on the main actor.
- Never commit `Config/Secrets.xcconfig`, API keys, personal team IDs or large binaries other than the demo video.

## Workflow

1. One task per agent session. Start a fresh session for the next task so context stays clean.
2. Branch from `main`: `p<person>/<task-id>-<short-name>`, for example `p3/P3-02-view-presets`.
3. Small commits with clear messages that start with the task ID: `P3-02: animate camera between view presets`.
4. Before you open a PR, finish Phase 3 of `Docs/agent-workflow.md` and put the results in the PR. This is not optional: P5 sends back a PR without them before reading its code.
5. Open a PR into `main` using the template. P5 reviews against `Docs/review.md` and merges at the checkpoints: Mon 21:00, Tue 13:00, Tue 21:00, Wed 13:00. Code freeze Wed 18:00.
6. Contract changes after Monday 11:00: post in the group chat, P5 updates the models and mocks, everyone pulls.

## Done means

All of these, checked by you, not assumed. `Docs/agent-workflow.md` has the commands.

- Rebased on the latest `main`; the PR contains only your task's commits.
- The app builds for the simulator with no warnings beyond the baseline you saved from `main`.
- Your screens are reachable in the running app from Home, not only in `#Preview`, and the screens next to them still work.
- Every acceptance check on your task card passes, and the PR says how each was checked. Camera, AR, scan, recording, location and Photos checks count only on a real iPhone; the simulator cannot run them.
- The PR has a screenshot of each screen next to its Figma frame.

Never write that something works if you did not run it. "Not verified" is an acceptable answer; a wrong "verified" is not.

## Report at the end of every session

Tell your human, in this order:

1. What you changed (files).
2. Which acceptance checks you verified and how.
3. What you could not verify (for example, needs a LiDAR device).
4. Deviations from Figma and `DESIGN-GAP` items.
5. Anything you need from another owner.
