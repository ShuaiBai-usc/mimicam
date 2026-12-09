# Review procedure

For the agent P5 uses to review and merge a PR. Authors' agents: read this to know what your PR is checked against; Phase 3 of `Docs/agent-workflow.md` covers the same ground from your side.

You check that the PR is complete, safe to merge and does not break the app. You do not test the author's feature for them and you do not fix their code. Merging and posting comments are visible to the whole team: show your human the verdict and the comment first, and merge only after they confirm.

## Step 1 · Is the PR complete?

```bash
gh pr view <N> --json title,isDraft,headRefName,headRefOid,mergeable,body
```

- Draft: do not merge, and do not mark it ready yourself. Review it if asked, then tell your human it is still a draft.
- The body has every template section filled or "None".
- **Test evidence**: a build tail ending in `** BUILD SUCCEEDED **`, the simulator, the device model or "Not tested on a device".
- A screenshot for every screen on the task card.
- Every acceptance check from the card is listed with how it was checked or why not.

Anything missing: verdict **Changes requested**, naming what is missing. Stop here.

## Step 2 · Is it safe to merge?

```bash
git fetch origin pull/<N>/head:pr<N> -f
git diff --name-only origin/main...pr<N>
git log --oneline origin/main..pr<N>
```

- Every file is in the task card's "Files you may touch", or the PR names the owner who agreed. Exception: a feature owner may add their Live service to `Services.forLaunch()`.
- No changes to `Shared/Models` or `ServiceProtocols.swift` without P5's approval.
- No `project.pbxproj` edits, secrets, keys, team IDs, or binaries over 1 MB other than the demo video.
- The commits are this task's. If the branch contains another open PR's commits, note which; merging this one closes those too.

Build the PR merged with the current `main`, and compare warnings with `main` (same commands as `Docs/agent-workflow.md` Phase 1 step 3 and Phase 3 step 3):

```bash
git switch -c review-<N> origin/main && git merge --no-edit pr<N>
```

- Conflicts: see "Merge conflicts" below.
- Build fails: **Changes requested**, with the first error.
- New warnings in the author's files: list them with file and line.

## Step 3 · Does the app still work?

Install the build and run the demo path in the simulator from Home through the author's screens and one screen past them. Note where it stops and why. A screen that is unreachable or breaks the screen before it: **Blocked**.

From Tue 21:00, also ask your human to run the demo path on a device after the merge.

## Verdicts

| Verdict | When |
|---|---|
| **Merge** | Steps 1–3 pass |
| **Merge with follow-up** | Builds and does not break the demo path, but a device check or a small fix is open. Allowed for camera, AR and scan work until Tue 21:00; after that they need a device result |
| **Changes requested** | Step 1 incomplete, files outside the author's folders, a contract change without approval, or the build fails |
| **Blocked** | Breaks the demo path or another owner's screens |

## The comment

Post one comment per review, in this shape:

```
**<Verdict>.** <one line: what you verified and how, e.g. "Builds on iPhone 16 (iOS 18.2); demo path runs through <screen>.">

<only if you changed the branch: what you changed and why>

Open items, due <checkpoint> (new PR):
1. <item, with file and line where it applies>
```

## Merging

- Merge only after your human confirms.
- Use a merge commit (`gh pr merge <N> --merge --match-head-commit <full sha>`), never squash or rebase: stacked branches and the PRs they contain only close as merged with a merge commit.
- Exception: squash (`--squash`) a PR that no other open PR contains (`git merge-base --is-ancestor pr<N> pr<M>` is false for every open M) when its branch has commits that should not reach `main`'s history, such as a file added and then removed.
- After merging, in your next PR: set the task's status to `Merged (#N)` in `Docs/tasks/README.md` and on the card, and list anything still open under `## Open items` on the card, so the owner's agent picks it up in its next session.
- After merging, check whether other open PRs are now fully on `main` (`git cherry origin/main pr<M>` prints only `-` lines). Close those with a comment saying which PR brought them in.

## Merge conflicts

P5 may resolve merge conflicts in any file, and only conflicts.

1. Merge `origin/main` into the author's branch (do not rebase it, do not force-push).
2. When two owners added separate lines in the same place, keep both. When the conflict needs a choice between two behaviors, stop and ask your human, who asks both owners.
3. Build. Push to the author's branch with a normal push.
4. Say in the comment exactly what you changed.
