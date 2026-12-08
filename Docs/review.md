# How P5 reviews and merges

This is the standard every PR is merged against. It is written for the authors and their agents, so you know before you open a PR what passes.

P5 checks that your PR is safe to merge and that the app still works with it. P5 does not test your feature for you or fix your code: you own your task until it is accepted.

## When

P5 merges at the checkpoints: Mon 21:00, Tue 13:00, Tue 21:00, Wed 13:00. Code freeze Wed 18:00. A PR that is ready 1 hour before a checkpoint is in that merge. Later PRs wait for the next one.

## Step 1 · Is the PR complete?

Checked first, before reading any code. If one is missing, the PR goes back with a comment naming what is missing.

- [ ] Rebased on the latest `main`, or `Depends on #N` is stated
- [ ] Every template section is filled (or says "None")
- [ ] **Test evidence**: build log tail ending in `** BUILD SUCCEEDED **`, the simulator used, the device model or "Not tested on a device"
- [ ] A screenshot for every screen in the task, next to its Figma frame
- [ ] Every acceptance check on the task card is listed, with how it was checked or why not

## Step 2 · Is it safe to merge?

- [ ] Only files from the task card's "Files you may touch", or the owner agreed in the PR
- [ ] No changes to `Shared/Models` or `ServiceProtocols.swift` without P5's approval
- [ ] No `project.pbxproj` edits, secrets, keys, team IDs or large binaries
- [ ] P5 builds it merged with the current `main`: it builds with no new warnings in the author's files
- [ ] No duplicate file names in `Mimicam/` and no second version of a design system component

## Step 3 · Does the app still work?

P5 runs the demo path in the simulator up to and through the author's screens:

- [ ] The author's screens are reachable from Home and lead to the next step
- [ ] The screens before and after still work
- [ ] DemoMode still runs offline

From Tue 21:00, P5 also runs the demo path on a device after the merge.

## Verdicts

| Verdict | When | What happens |
|---|---|---|
| **Merge** | All three steps pass | Merged at the checkpoint |
| **Merge with follow-up** | Builds and does not break the demo path, but a device check or a small fix is still open | Merged so others are not blocked. P5 comments the open items with a due checkpoint; the author fixes them in a new PR |
| **Changes requested** | Step 1 incomplete, a file outside the author's folders, a contract change without approval, or the build fails | Not merged. The author fixes and pushes to the same branch; P5 looks again at the next checkpoint |
| **Blocked** | Breaks the demo path or another owner's screens | Not merged until fixed. P5 tells the author in the group chat the same evening |

Camera, AR and scan features can be merged with a follow-up for device testing until Tue 21:00. After that, they merge only with a device result in the PR.

## What P5 does not do

- Test your feature on a device for you. Find an iPhone, or ask in the group chat who has one.
- Fix bugs in your files. P5 only resolves merge conflicts, and tells you what changed.
- Decide between Figma and the PRD when they disagree. Ask P1 (design) or the group.
