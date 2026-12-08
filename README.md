# mimicam

**See it. Mimic it.**

mimicam helps anyone who films their own content recreate a video they admire, in their own room, with the gear they own, without a crew. Upload a reference video and mimicam splits it into shots, builds a 3D shooting plan for each shot, scans your space so the plan fits it, adapts the plan to your gear, and guides you with an AR overlay while you record. Your takes drop into an automatic edit that follows the original cuts.

Built for USC IDSN 579 (Social Media Incubator), final presentation on December 10, 2026.

## Demo path

```
+  →  Mimic a shot  →  Reading the video  →  Project · shots  →  Plan shot 3
   →  Analyzing  →  Scan your space  →  Your space  →  Gear check
   →  Shooting plan (Scene · Lights · Move)  →  Mimic (AR guide + record)
   →  Take review  →  Project progress  →  Build my version  →  Export
```

| Step | What does the real work |
|---|---|
| Shot split and per-shot plan | Gemini video understanding, structured JSON |
| Scan your space | RoomPlan on LiDAR iPhones, ARKit plane detection otherwise |
| 3D shooting plan | SceneKit, built from the plan data |
| AR guidance | ARKit height and tilt against the plan, Vision similarity for the match % |
| Take score | Vision feature prints |
| Auto edit and export | AVFoundation, Core Image, PhotoKit |

Link import, auto-record, stabilization and the Sound and Look panels are designed in Figma but not built for the presentation.

## Requirements

- Mac with **Xcode 16** or later (the project uses synchronized folders, which need Xcode 16).
- iPhone on **iOS 17** or later for camera, AR and scan features. A **LiDAR** iPhone (12 Pro or later Pro model) for RoomPlan; other iPhones use the plane-detection fallback.
- A Gemini API key for live analysis. Not needed in DemoMode.

## Getting started

```bash
git clone https://github.com/ShuaiBai-usc/mimicam.git
cd mimicam
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # then paste your Gemini key
open Mimicam.xcodeproj
```

1. In Xcode, select the **Mimicam** target, open **Signing & Capabilities** and choose your team. If the bundle id is taken, set `MIMICAM_BUNDLE_ID` in your `Secrets.xcconfig`.
2. Pick the **iPhone 16** simulator (same size as the Figma frames) or your iPhone, then Run. No iPhone 16 in your Xcode: pick iPhone 17 or another standard-size iPhone (see `Docs/local-setup.md` step 2).

Step-by-step setup, simulator and iPhone runs, and fixes for common failures: [`Docs/local-setup.md`](Docs/local-setup.md).

Build from the command line:

```bash
xcodebuild -project Mimicam.xcodeproj -scheme Mimicam \
  -destination 'platform=iOS Simulator,name=iPhone 16' build
# no iPhone 16? use name=iPhone 17, or the $SIM picker in Docs/local-setup.md
```

### DemoMode

DemoMode replays the bundled demo video, a cached Gemini response and a cached room scan, so the whole demo runs without a network. It is on by default in Debug builds. Turn it off with the launch argument `-demoMode NO` (Edit Scheme → Run → Arguments) or, once P1-07 lands, from Profile.

## Repository layout

```
mimicam/
├── AGENTS.md                 Rules every coding agent reads first
├── CLAUDE.md                 Points Claude Code to AGENTS.md
├── Config/                   Base.xcconfig, Secrets.example.xcconfig, Info.plist
├── Docs/
│   ├── contract.md           Data contract notes (types live in Shared/Models)
│   ├── agent-workflow.md     What every agent does each session, before and after coding
│   ├── local-setup.md        Install, build, run in the simulator and on an iPhone
│   ├── review.md             How P5's agent reviews and merges a PR
│   ├── evidence/             Screenshots from each PR, per task ID
│   ├── design-map.md         Figma frames and components → SwiftUI
│   ├── frames/               Reference PNGs exported from Figma
│   ├── prompts/              Gemini prompts
│   └── tasks/                One task card per task (P1-00 … P5-08)
├── Mimicam.xcodeproj
└── Mimicam/                  Synchronized folder: every file here is in the app
    ├── App/                  Entry point, router, tab bar               P1
    ├── DesignSystem/         Tokens and components                      P1
    ├── Shared/
    │   ├── Models/           Contract.swift                             P5
    │   ├── Services/         Protocols, Services container, Mocks       P5
    │   └── Utilities/        AppConfig (DemoMode, keys), JSON loading   P5
    ├── Features/
    │   ├── Home, Onboarding, Library, Discover, Profile                 P1
    │   ├── Import, Analysis                                             P2
    │   ├── Plan, GearCheck                                              P3
    │   ├── Scan, Capture                                                P4
    │   └── Review, Edit                                                 P5
    └── Resources/            Assets, mock JSON, demo video
```

Every screen exists as a placeholder that names its task card and Figma frame, so the app runs end to end from the first commit and each owner replaces their screens.

## Team and workflow

| Role | Owns |
|---|---|
| P1 · App shell and UI | Project, design system, tab bar, Home and Mimic a shot sheet, onboarding, My shots, Discover, Profile |
| P2 · AI pipeline | Gemini client and prompt, shot split, Analyzing, plan adaptation, DemoMode cache |
| P3 · 3D plan | SceneKit plan, views, checklists, gear check, long-press remove, move playback |
| P4 · Scan and AR capture | RoomPlan scan, ARKit guidance, match %, recording |
| P5 · PM and integration | Contract, agent rules, task cards, store, take review, auto edit, export, merges, demo |

Each person works with a coding agent, one task card per agent session:

1. Pick your next card in `Docs/tasks/` and paste it into a fresh agent session.
2. Branch `p<n>/<task-id>-<short-name>`, commit with the task ID, open a PR with the template.
3. Before opening the PR, make sure your agent followed `Docs/agent-workflow.md` (it starts there on its own: AGENTS.md points to it) and put the results in the PR. Run anything camera, AR or scan related on a real iPhone.
4. P5 reviews against `Docs/review.md`, merges at the checkpoints and runs the demo path after each merge.

| Checkpoint | Must land |
|---|---|
| Mon 11:00 | Contract, AGENTS.md, task cards, project builds (P5-01, P5-02, P1-01), Figma handoff (P1-00) |
| Mon 21:00 | Merge 1: design system, tab bar, Gemini client, plan scene |
| Tue 13:00 | Merge 2: Home and sheet, prompt, plan views, scan, ARKit height |
| Tue 21:00 | Merge 3: **demo path runs end to end** |
| Wed 13:00 | Merge 4: remaining screens, offline demo |
| Wed 18:00 | Code freeze |
| Wed 22:00 | Backup recording and rehearsal |
| Thu 12/10 | Final presentation |

## Links

- PRD: [mimicam PRD](https://docs.google.com/document/d/1LSko6j_p9BpQDfH1JwtRMXPvTRBfAzF25XBIDIPdx8c/edit)
- Design: [Figma file 579, page v4 · Hi-fi prototype](https://www.figma.com/design/Wh4Txt5A0Tl2r2v4zBdXwV/579?node-id=50-2)
- Build plan: [mimicam · 4-Day Build Plan](https://claude.ai/artifact/RB89JFx5NBHrctKJQFthj7)
- Usability testing: [Usability Test Tracker](https://docs.google.com/spreadsheets/d/1yznW_iHksUJkZGrz_BaHJb3CBoTx0IaDCbMKIyIPbok)
