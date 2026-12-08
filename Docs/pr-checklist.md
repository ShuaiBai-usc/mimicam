# Before you open a PR

Every agent runs this checklist at the end of a task, before `gh pr create` or before the human opens the PR. P5 reviews against the results in the PR description. A PR without them goes back to its author without a code review (see `Docs/review.md`).

Do the steps in order. Write down each result as you go: you paste them into the PR.

## 1. Start from the latest `main`

```bash
git fetch origin
git rebase origin/main        # or: git merge origin/main
```

- Fix conflicts in your own files. A conflict in someone else's file: stop and ask your human, who asks that file's owner.
- Your PR shows only your task's commits. If your task needs another PR that is not merged yet, write `Depends on #<number>` at the top of the PR and say why. Do not branch from someone else's unmerged branch without saying so.

## 2. Check what you changed

```bash
git diff --name-only origin/main...HEAD
```

- Every file is in a folder your task card lists under "Files you may touch". Anything else: undo it, or name it in the PR under **Outside my folders** with the owner who agreed.
- None of these: `Mimicam.xcodeproj/project.pbxproj`, `Config/Secrets.xcconfig`, API keys, team IDs, large binaries.
- No edits to `Mimicam/Shared/Models/` or `ServiceProtocols.swift` unless P5 approved them in the group chat.

## 3. Build

Use the iPhone 16 simulator. If your Xcode does not have one, use the closest iPhone it has (`xcrun simctl list devices available`) and name it in the PR.

```bash
mkdir -p build
xcodebuild -project Mimicam.xcodeproj -scheme Mimicam \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -derivedDataPath build/dd build > build/pr-build.log 2>&1
tail -n 3 build/pr-build.log
grep -E "\.swift:[0-9]+:[0-9]+: (warning|error):" build/pr-build.log | sort -u
```

- The log ends in `** BUILD SUCCEEDED **`. If it fails, fix it. Never open a PR that does not build.
- No warnings in files you changed. Only `.swift` lines count; tool lines like `appintentsmetadataprocessor ... warning:` are not yours. Warnings in other people's files: list them in the PR, do not fix them.

## 4. Run the app and reach your screens

```bash
xcrun simctl boot "iPhone 16" 2>/dev/null
xcrun simctl install booted build/dd/Build/Products/Debug-iphonesimulator/Mimicam.app
xcrun simctl launch booted edu.usc.idsn579.mimicam
```

- Get to each of your screens through the real app, starting from Home, the way the demo path does. If you cannot tap the simulator yourself, ask your human to tap through and tell you when each screen is up.
- Your screens are reachable from the screen before them, and their buttons lead where the router says. A screen that only works in `#Preview` is not done.
- Then try the screens around yours (one before, one after) to check you did not break them.

## 5. Screenshots

For each screen, save a simulator screenshot next to the Figma frame's PNG:

```bash
mkdir -p Docs/evidence/<TASK-ID>
xcrun simctl io booted screenshot Docs/evidence/<TASK-ID>/<node-id>.png
sips -Z 1000 Docs/evidence/<TASK-ID>/<node-id>.png
```

Commit them with the PR. In the PR table, link each one as
`![](https://github.com/ShuaiBai-usc/mimicam/blob/<your-branch>/Docs/evidence/<TASK-ID>/<node-id>.png?raw=true)`
next to the Figma frame `Docs/frames/<node-id>.png`. Compare them yourself first: every difference goes under **Deviations from Figma**.

## 6. Acceptance checks

Go through every check on your task card. For each one write:

- `[x]` with **how** you checked it: simulator, preview, or device with the model (for example "iPhone 15 Pro, iOS 18.2").
- `[ ]` with **why not** if you could not check it.

Rules for what counts:

- Camera, AR, scan, recording, location and Photos export checks count only on a real iPhone. "Should work on device" is `[ ]`.
- Gemini checks: run at least one live call with your own key (DemoMode off) and paste the shot count and one shot summary it returned. Never paste the key.
- If you changed a Live service, also run the app with DemoMode on and check the demo path still works offline.

## 7. Fill in the PR

Use the template in `.github/pull_request_template.md`. Every section is filled; write "None" where there is nothing. The **Test evidence** section has the last 3 lines of the build log, the simulator name, and the device model or "Not tested on a device".

## 8. Tell your human

Before the human opens or merges anything, tell them: what you could not verify, what needs a device, and anything you need from another owner.
