---
name: prism-coverage-fleet
description: Raise Prism line coverage for one or more app areas (lib/features/<name> or a top-level lib/ folder) with parallel per-area agents in separate worktrees, then fold them into one branch and one PR against master with a per-area delta table. Use for "get X to 100% coverage" or a coverage sweep across areas. Not for one quick test or a bug that lacks a test.
---

# Prism Coverage Fleet

One agent per area, each in its own git worktree, writing tests only. A coordinator then folds the branches into
one integration branch, runs the full suite once, and opens one PR against `master` on `Hash-Studios/Prism`.

## Measure

Use the repo targets, not hand-rolled lcov math (they count files no test loads, which awk over `lcov.info`
misses and so overstates coverage):

```bash
make test-coverage              # Flutter, whole app, gate 90 (tool/flutter_coverage.sh [dir] [min])
make test-functions-coverage    # Cloud Functions, gate 90
python3 tool/test_coverage.py report --help   # per-file numbers from an lcov file
```

Generated files (`*.g.dart`, `*.freezed.dart`, `*.gr.dart`) are not counted. Say so in the delta table footnote.

## Inputs

- **Areas**: an explicit list, `all`, or one path. For `all`, read `ls lib/features` and `ls lib`, plus one area for
  the remaining top-level `lib/` folders. Tests live at the mirrored path (`lib/core/coins` -> `test/core/coins`).
- **Target**: line coverage, default **100**. A line the agent can prove untestable (platform-channel glue,
  `Platform.isIOS` branches, `main.dart` bootstrap) may get `// coverage:ignore-line` or
  `coverage:ignore-start`/`-end` **only with the reason recorded in the PR body**, never silently.
- Never target `packages/cloud_functions` (vendored third-party code).

## Phase 1: Baseline (coordinator)

Measure each area. Record `<area> -> baseline%`. Skip areas already at target. If an area's tests are red at
baseline, stop and report: the fleet raises coverage on green code, it does not repair suites.

## Phase 2: Fleet (one agent per area, parallel, cap 3)

Each agent runs its own Flutter toolchain, so more than 3 thrashes the machine.
```bash
git fetch origin master
git worktree add .claude/worktrees/coverage-<area-slug> -b coverage/<area-slug> origin/master
```
`<area-slug>` is filesystem-safe (`lib/core/coins` -> `core-coins`). Agent brief (`subagent_type=fast-worker`):

1. Work ONLY in that worktree and touch ONLY `test/<mirrored-area-path>/**`. No product code under `lib/`. If a
   line cannot be covered without a product change, note it in the report instead.
2. `fvm flutter pub get` once.
3. Loop: measure, find the largest uncovered region, write focused tests that copy the patterns of sibling test
   files, re-measure.
4. If a test exposes a real product bug, do NOT fix it. Record file:line and symptom in the report.
5. Before committing: the area's tests green, `fvm flutter analyze --no-pub --no-fatal-infos` clean,
   `fvm dart format --line-length 120` on only the files it wrote (never repo-wide).
6. Commit explicit paths only, message `test(<area-slug>): raise line coverage <baseline>% -> <final>%`, push
   `coverage/<area-slug>`. No PR: the coordinator owns it.
7. Report: final %, tests added, untestable lines with why, bugs found.

## Phase 3: Reconcile (coordinator)

Area branches touch disjoint paths, so folding is conflict-free:
```bash
git fetch origin
git worktree add .claude/worktrees/coverage-fleet -b test/coverage-fleet origin/master
cd .claude/worktrees/coverage-fleet
git cherry-pick $(git rev-list --reverse origin/master..coverage/<area-slug>)   # per area branch
make format-check && fvm flutter analyze --no-pub --no-fatal-infos && fvm flutter test
```
Open one PR with `gh pr create --base master`. Title `test: coverage fleet, <n> areas to <target>%`. Body: the
delta table (`area | baseline | final | tests added`), the justified exclusions, and product bugs found (as a
checklist). Check `CONTRIBUTING.md` and branch protection for the merge method; never force-merge.

## Phase 4: Cleanup

After the PR merges, `git worktree remove .claude/worktrees/coverage-<area-slug>` for each and
`git branch -D coverage/<area-slug>`. Report any dirty worktree. Never force-remove.

## Guardrails

- Fleet agents write **tests only**. A coverage run that "fixes" product code has scope-crept.
- Every test asserts behavior. No assertion-free tests to chase the last fraction of a percent: if the only way
  to cover a line is a meaningless test, put that line on the justified-exclusion list.
- One fleet at a time. Leftover `coverage-*` worktrees mean the last run did not finish: reconcile or clean up
  first.
