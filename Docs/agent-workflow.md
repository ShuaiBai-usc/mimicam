# Agent workflow

You are a coding agent working on one task card. Follow these phases in order, every session. Do not skip a phase because the task looks small. Keep notes of each result: you report them in the PR and to your human.

## Stop and ask your human when

Do not work around any of these. In Phase 1, finish the remaining Phase 1 checks first, then put every question in the one message of step 7, so your human answers once. Later, stop as soon as you hit one, say what you found, and wait.

- `main` does not build before you have changed anything.
- Your task needs a file outside your card's "Files you may touch". Name the file and its owner (table in `AGENTS.md`).
- Your task needs a type, field or service method that is not in `Shared/Models` or `ServiceProtocols.swift`.
- Your task needs work from another task that is not on `main` yet.
- The task card, the contract, Figma and the PRD disagree.
- The Figma frame for a screen is missing, or does not show a state you need (use `// DESIGN-GAP:` only for small states such as loading, empty, error).
- A check needs a real iPhone and you cannot run one.

## Phase 1 · Before you write any code

1. **Read.** `AGENTS.md` in full, your task card, and `Docs/contract.md` if your task touches models or services. If your card has `## Open items`, those come first: they are what P5 found missing in your merged work.

2. **Start from the latest `main`.**

   ```bash
   git fetch origin
   git switch -c p<n>/<TASK-ID>-<short-name> origin/main
   # branch exists already: git switch <branch> && git rebase origin/main
   ```

   Do not branch from someone else's branch. If you need their unmerged work, stop and ask.

3. **Check that `main` builds, and save its warnings as your baseline.**

   First make sure the machine can build: work through `Docs/local-setup.md` steps 1–3 (Xcode, a simulator, `$SIM`, secrets file). Then:

   ```bash
   mkdir -p build
   xcodebuild -project Mimicam.xcodeproj -scheme Mimicam \
     -destination "platform=iOS Simulator,id=$SIM" \
     -derivedDataPath build/dd build > build/baseline.log 2>&1
   tail -n 3 build/baseline.log
   grep -E "\.swift:[0-9]+:[0-9]+: (warning|error):" build/baseline.log | sort -u > build/baseline-warnings.txt
   ```

   If the log does not end in `** BUILD SUCCEEDED **`, check the table in `Docs/local-setup.md` step 8 for machine problems; if it is not one of those, stop and ask.

4. **Check your inputs exist.** For every type, service and screen your card's "Inputs and outputs" mentions, find it on `main` (`grep -rn "<Name>" Mimicam`). Missing: stop and ask. If it exists only as a Mock, build against the Mock and say so in the PR.

5. **Read every Figma frame** on your card (Figma MCP `get_design_context` and `get_screenshot`, or `Docs/frames/<node-id>.png`). Write down the exact text on each screen.

6. **List the files you will create or edit.** Check each one against "Files you may touch". Anything outside: stop and ask.

7. **Tell your human your plan and wait for an OK**, in one message: the screens you will build, the files from step 6, what you will verify in the simulator, what needs a device, and every stop-and-ask question you collected in steps 1–6, each with the options you see and the one you recommend. Do not write code until they answer.

## Phase 2 · While you code

- Build after each change that compiles on its own. Do not stack up changes on a broken build.
- Stay inside the files from Phase 1 step 6. If you find you need another file, stop and ask.
- Never redefine or extend a contract type. Never hand-edit `project.pbxproj`.
- Do not fake progress: no hardcoded values posing as real results in the app's own code paths, no buttons that do nothing without a `// TODO(<TASK-ID>):` and a line in the PR.
- When an upstream task is not merged yet, build against its Mock. To verify, you may seed test data through the Mock or a `#Preview`; say so under "Mocked or not verified" and keep the acceptance check `[ ]` until it passes with the real upstream work.
- Commit in small steps, each message starting with the task ID.

## Phase 3 · Verify

1. **Rebase again** (`git fetch origin && git rebase origin/main`) so you verify against what you will merge into. Fix conflicts in your files; a conflict in someone else's file: stop and ask.

2. **Scope.**

   ```bash
   git diff --name-only origin/main...HEAD
   ```

   Every file is in your step 6 list. None of: `project.pbxproj`, `Config/Secrets.xcconfig`, keys, team IDs, large binaries.

3. **Build and compare warnings with the baseline.**

   ```bash
   xcodebuild -project Mimicam.xcodeproj -scheme Mimicam \
     -destination "platform=iOS Simulator,id=$SIM" \
     -derivedDataPath build/dd build > build/pr-build.log 2>&1
   tail -n 3 build/pr-build.log
   grep -E "\.swift:[0-9]+:[0-9]+: (warning|error):" build/pr-build.log | sort -u > build/pr-warnings.txt
   comm -13 build/baseline-warnings.txt build/pr-warnings.txt
   ```

   The build succeeds and `comm` prints nothing (no new warnings). New warnings in your files: fix them. Tool lines without `.swift` (for example `appintentsmetadataprocessor`) are not yours.

4. **Run the app and reach your screens from Home**, the way the demo path does. Commands, tapping and the current demo path: `Docs/local-setup.md` steps 5–6. If you cannot tap the simulator yourself, ask your human to tap through and tell you when each screen is up. A screen that only works in `#Preview` is not done. Check the screen before and after yours still work. If your task changed a Live service, also check the demo path with DemoMode on.

5. **Screenshots** of each screen, next to its Figma frame:

   ```bash
   mkdir -p build/evidence/<TASK-ID>
   xcrun simctl io "$SIM" screenshot build/evidence/<TASK-ID>/<node-id>.png
   sips -Z 1000 build/evidence/<TASK-ID>/<node-id>.png
   ```

   Compare each with `Docs/frames/<node-id>.png`. If your simulator is not 393 × 852 pt, compare layout, text and components, not pixel positions, and name the simulator in the PR. Every difference goes under "Deviations from Figma". **Never commit screenshots**: `build/` is gitignored on purpose. Images go only into the PR description (Phase 4).

6. **Acceptance checks.** For every check on your card: `[x]` with how you checked it (simulator, preview, or device model and iOS version), or `[ ]` with why not.
   - Camera, AR, scan, recording, location and Photos checks count only on a real iPhone (`Docs/local-setup.md` step 7).
   - Gemini: at least one live call with DemoMode off; record the shot count and one summary it returned. Never write the key anywhere.
   - Never mark a check you did not run. "Not verified" is acceptable; a wrong "verified" is not.

## Phase 4 · Open the PR

Fill every section of `.github/pull_request_template.md` with the results from Phase 3; write "None" where there is nothing. Agents cannot upload images to a PR, so in the "Screens vs Figma" table write each screenshot's file name (for example `build/evidence/P3-03/53-302.png`) where the image goes, and ask your human to drag the files from `build/evidence/<TASK-ID>/` into those spots in the PR description on GitHub. If anything from Phase 3 is not done, open the PR as a draft and say what is missing at the top.

P5's review follows `Docs/review.md`. Read it: a PR that fails its step 1 goes back without a code review.

## Phase 5 · Report to your human

In this order: files changed; checks verified and how; the screenshot folder to drag into the PR; what you could not verify; deviations from Figma and `DESIGN-GAP` items; what you need from another owner.
