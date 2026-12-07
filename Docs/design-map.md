# Design map

Where each piece of the Figma prototype lives in code. Owner: P1. P1-00 completes and checks this page; every agent reads it before building UI.

Figma file: `579` (key `Wh4Txt5A0Tl2r2v4zBdXwV`). Link to any node with
`https://www.figma.com/design/Wh4Txt5A0Tl2r2v4zBdXwV/579?node-id=<id with - instead of :>`.

## Pages

| Page | Node | Use |
|---|---|---|
| v4 · Hi-fi prototype | `50:2` | **The spec.** Every screen and state |
| Design system | `110:1030` (section `51:2`) | Tokens and components. Predates the rebrand: where it differs from v4, v4 wins (`Tokens.swift` already follows v4) |
| mimicam · Brand trial | `137:2` | Wordmark, tagline, system copy map (`137:76`) |
| mimicam · App icon | `109:2` | App icon, option C |
| Image library | `110:1031` | Photos used in mock content |

## Tokens

| Figma | Code |
|---|---|
| Swatches Ink, Graphite, Mute, Line, Mist, Paper, Signal, Signal soft | `DS.Palette` |
| Colors used in v4 but missing from the swatches: `#141416` dark cards, `#E4E4E7` score track, `#D4D4D8` sheet grabber | `DS.Palette.night`, `.track`, `.grabber` |
| Display 34 Bold, Body 16 Regular, Label 13 Medium, Caption 11 Semi Bold | `DS.Typography` |
| Sheet titles are Sora **Bold** 22 in v4 (the Design system page says Semi Bold) | `DS.Typography.title` |
| Styles used in v4 but not on the type page: wordmark Sora Extra Bold 30, hero Sora Bold 24, section Inter Semi Bold 20, nav title Inter Semi Bold 17, button Inter Semi Bold 16 | `DS.Typography.wordmark`, `.hero`, `.section`, `.navTitle`, `.button` |
| Letter spacing: Sora titles -3%, wordmark -1.2, section -0.2, caption +0.66 | `DS.Tracking` |
| Corner radii 10 / 12 / 17 / 16 / 20 / 24 / 28 / 34 | `DS.Radius` |
| 24 pt screen margin, 345 pt content width | `DS.Spacing.screen` |

## Components

| Figma component (Design system page) | Node | SwiftUI | Status |
|---|---|---|---|
| Button (Primary, Secondary, Signal, Disabled) | `51:295` | `.buttonStyle(MimicamButtonStyle(kind:))`; Disabled is `.disabled(true)` | Done (P1-02). Secondary is a Mist fill with no border, as in v4 |
| Chip (On, Off) | `51:300` | `Chip(label:isOn:action:)` | Done (P1-02) |
| Checklist row (Todo, Done) | `51:318` | `ChecklistRow(number:title:detail:isDone:onToggle:)` | Done (P1-02) |
| Toggle (On, Off) | `102:1090` | `Toggle(...).toggleStyle(.mimicam)` | Done (P1-02) |
| Gear tile (On, Off) | `177:2989` | `GearTile(icon:label:isOn:action:)` | Done (P1-02) |
| Icon button (34 sheet close, 40 nav) | v4 frames | `IconButton(icon:label:size:action:)` with `.sheet` / `.nav` | Done (P1-02) |
| Segmented control | v4 My shots `55:479` | `SegmentedControl(selection:options:)` | Done (P1-02) |
| Bottom sheet (grabber, title, close) | v4 sheets, e.g. `151:1095` | `.mimicamSheet(isPresented:height:)` + `SheetHeader(title:onClose:)` | Done (P1-02) |
| Tab bar | `51:286` | `MimicTabBar` in `App/RootView.swift` | Done (P1-03). Icons only, as in v4; the names Home, Discover, My shots, Profile are VoiceOver labels (the Figma variants still say Community and Projects) |
| Icons (41 icons, 24 pt) | `51:34` | Asset catalog `Icons/`: `Image("icon-plus")` for `icon/plus`, template rendering so `.foregroundStyle` tints them | Done (P1-00) |
| Status bar, Home indicator | `51:212`, `51:217` | System | Not built |

## Screens (v4 page)

| Section | Frames (node IDs) | Screen in code | Task |
|---|---|---|---|
| 00 Onboarding `125:1030` | Welcome `125:1032` and the steps after it | `OnboardingView` | P1-05 |
| 01 Create `52:34` | Home `52:35`; Mimic a shot sheet `151:1095`, `151:1223` | `HomeView`, `MimicSheet` | P1-04 |
| | Reading `165:1279`, `165:1369`, `165:1459`, `165:1548` | `ReadingView` | P2-03 |
| | Project · shots `52:110` | `ShotListView` | P2-04 |
| | Analyzing `52:196`, `171:1460`, `171:1613`, `171:1766`; Analyzed `52:346` | `AnalyzingView` | P2-04 |
| 01b Scan your space `193:2333` | `193:2196`, `193:2335`, `193:2459`, `193:2583`, `193:2707`, `193:2831`; Your space `193:2966` | `ScanView` | P4-01 |
| 02 Shooting plan `53:119` | Gear check `53:120` | `GearCheckView` | P3-04 |
| | Scene `53:302`, Lights `53:447`, Move `53:585`; tab × view `177:1512`, `177:1734`, `177:1950`, `177:2087`, `177:2210`, `177:2330`; Top view `185:2079`, `185:2305`, `185:2438` | `PlanView` | P3-02, P3-03 |
| | Move playing `74:1527`, `177:2442`, `177:2562`, `185:2554` | `PlanView` | P3-06 |
| | Item selected `53:722`, Item removed `95:1319`, Ready `53:883` | `PlanView` | P3-05, P3-03 |
| 03 Mimic & edit `54:386` | AR sequence `54:387`, `169:1376`, `169:1428`, `169:1480`, `169:1532`, `169:1584`, `169:1636`; Countdown `169:1711` | `CaptureView` | P4-03 to P4-05 |
| | Review intro `169:1776`, Take review `54:518` | `TakeReviewView` | P5-04 |
| | Share take `74:1084` (Take review with the share sheet) | `TakeReviewView` | P5-04 |
| | Project progress `54:586`, Project more `74:893`, Project delete confirm `95:1433` | `EditView` | P5-03 |
| | Auto edit `54:671`, Edit playing `74:1403` | `EditView` | P5-05 |
| | AI enhance `74:1254`, Exported `74:1176` | `EditView` | P5-06 |
| 04 My shots & discover `55:478` | My shots by project `55:479`, by shot `55:559` | `MyShotsView` | P1-06 |
| | Shot detail `55:659`, Shot detail playing `74:1450` | `MyShotsView` | P1-06 |
| | Discover `55:734` (layer is still named "iPhone · Community"), Video detail `74:1813`, Video detail playing `75:1317`, Search `74:1762` | `DiscoverView` | P1-07 |
| | Profile `74:1659`, Profile with My gear sheet `177:2992` | `ProfileView` | P1-07 |
| 05 IA & user flows `92:1147` | Flow diagrams | Reference only | |

Every iPhone frame has a 393 x 852 screen inside it (the outer node is the bezel). For section 03 and 04 frames the screen node is the frame ID + 5, for example `55:734` → `55:739`; `get_design_context` on the outer node works too. Reference PNGs of every frame above are in `Docs/frames/`.

## Copy

System copy follows the map on the brand page (`137:76`): "Mimic a shot", "Paste a video link", "Break it down", "Reading the video", "Plan shot 3", "Mimic", "64% match", "Original / Yours", "Keep take", "Build my version", "Export · Saved to Photos", tabs "Discover" and "My shots", onboarding CTA "Mimic my first shot". When a frame and the map disagree, the frame wins.
