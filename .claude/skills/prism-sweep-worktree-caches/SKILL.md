---
name: prism-sweep-worktree-caches
description: Reclaim disk from Prism git worktrees by deleting regenerable build and dependency caches while keeping the worktrees, branches and tracked files. Use when the disk is full (ENOSPC), node_modules or worktrees eat space, or the user asks to clean up worktrees. Prefer it over `git worktree remove` when the user wants space back but did not ask to lose the worktrees.
---

# Sweep Prism worktree caches

Each worktree that ran `pub get`, a build, or `npm ci` holds its own `build/`, `.dart_tool/`, `ios/Pods/`,
`android/.gradle/`, `functions/node_modules/`, `web/node_modules/`: hundreds of MB to GB each. Worktrees live under
`.claude/worktrees/*` of the main checkout, but also in `~/.t3/worktrees/...` and scratch dirs. `git worktree list`
from the main checkout is the source of truth.

`git worktree remove` also loses the branch checkout, any `.env`, and uncommitted work. This skill deletes only
what a build command recreates and leaves the worktree standing.

```bash
python3 .claude/skills/prism-sweep-worktree-caches/scripts/sweep_caches.py --repo /Users/codenameakshay/Development/codenameakshay/Prism
```

That reports and deletes nothing. Add `--apply` to delete. Flags: `--help`.

## How to run it

1. **Report.** Run without `--apply`. Show the total, the worktree count, the top few entries.
2. **Get a yes.** Deleting many GB is worth one confirmation, because the cost lands later as slow rebuilds. If
   the user already said "just clean it up", skip to `--apply`.
3. **Apply.** Rerun with `--apply`, report what was freed.

**When testing this skill or the script, never pass `--apply`.** The dry-run report is the proof. The delete path
can destroy someone else's live build.

## Which worktrees

Default: branch merged into `master`, or upstream gone. Do not use an age filter as the main rule:
`git worktree add` stamps every file with the creation time, so on a machine running many agents everything reads
as fresh. `--days N` only works as an extra filter on `--all` (`--all` sweeps everything but main, so a worktree an
agent is mid-build in pays a refetch). A dirty worktree is still swept: only gitignored caches go.

## Safety

The script uses a fixed allowlist of cache paths, requires `git check-ignore` to agree per worktree, and requires
zero tracked files under the path (`git ls-files`). It never follows a symlink out of the worktree and never
touches `.env`, `.doppler.yaml`, `key.properties`, `key.jks`, `google-services.json`, `GoogleService-Info.plist`,
`AuthKey.p8`, `sentry.properties`, or `lib/firebase_options.dart`. Those are hand-copied from the main checkout and
cost human time to restore. If a target is allowlisted and ignored but tracked, the script leaves it and reports
it: do not loosen the gate, find out why tracked files sit under a cache path.

## Restoring

Only when someone works there again: `fvm flutter pub get`, `cd functions && npm ci`, `cd web && npm ci`. Builds,
Pods and Gradle caches rebuild on the next build.

## Reading the report

- "Left alone: N worktree(s) on branches still in flight": the default protecting live work. Mention `--all` if
  the user needs more space.
- "Allowlisted but not gitignored": a `.gitignore` gap. Surface it once; the fix is a repo rule.
