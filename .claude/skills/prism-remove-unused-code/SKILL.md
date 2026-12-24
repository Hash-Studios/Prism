---
name: prism-remove-unused-code
description: Find and delete unused code (unreachable files, dead public symbols) from the Prism Flutter app, then refresh tool/find_unused_allowlist.json and its notes file so make find-unused-ci stays green. Use when asked to clean up, prune or remove dead code in a Prism area or the whole app. Not for general refactoring, generated files, or investigating dead code without deleting (use make find-unused-html).
---

# prism-remove-unused-code

Drives `tool/find_unused_code.dart`. **Delete what is genuinely dead. Allowlist what is load-bearing but
statically invisible** (implicit extension use, DI or router registration, test-only interfaces). Afterwards the
allowlist entries for the area are only real false positives, and `tool/find_unused_allowlist.md` says why each is
kept and who owns it.

An area is one `lib/features/<name>` folder, or the shared top-level `lib/` folders (`core`, `data`, `auth`, and
so on) grouped as one. `packages/cloud_functions` is vendored third-party code, never a target.

The tool reports two things. It does not check pubspec dependencies.
1. **Unreachable files**: `.dart` files no import, export or part chain reaches from `lib/main.dart`.
2. **Unused public symbols**: top-level classes, mixins, enums, extensions, typedefs, simple functions and getters
   that no other file references by name. No transitivity, and it only links a `part` back to its parent. Treat
   findings as leads, not proof.

## Single area

Repo root is the worktree you were given.

### 1. Raw findings

Bypass the allowlist with `--json`. The `dart run` output can print lines before the JSON, so slice from the first
`{` to the last `}` instead of piping to `jq`:
```bash
fvm dart run tool/find_unused_code.dart --json > /tmp/prism_dead.json 2>&1
python3 - <<'PY'
import json
AREA = '<area>'  # e.g. 'lib/features/wallpaper_upload'
s = open('/tmp/prism_dead.json').read()
d = json.loads(s[s.find('{'):s.rfind('}') + 1])
for f in d['unreachable_files']:
    if f.startswith(AREA): print('FILE', f)
for f, syms in sorted(d['unused_symbols'].items()):
    if f.startswith(AREA): print('SYMS', f, syms)
PY
```

### 2. Unreachable files: grep before you delete

The scan only follows the primary URI of conditional imports and can miss a late-bound `part`.
```bash
grep -rln "\bMainPublicSymbolName\b" lib test --include='*.dart'
grep -rln "package:Prism/<rel-path-after-lib>" lib test --include='*.dart'
```
- One-line re-export shim: delete.
- No outside reference: delete.
- Referenced only from `test/`: the graph starts at `lib/main.dart`, so it is dead app code. Delete the file and
  its orphaned test.
- Referenced from `lib/`: investigate (likely a missed `part` pair or conditional import). Do not delete blindly.
- `@RoutePage` screens and DI-registered classes look unused because registration is annotation and codegen.
  Grep the router config and `*.gr.dart` before deleting a screen.

Remove directories this empties, under `lib/` and the mirror under `test/`.

### 3. Unused symbols

If every public symbol in a flagged file is dead, delete the file (after the grep above). Otherwise remove only
the dead declarations.
- Leave imports alone until all removals are done, then let `fvm flutter analyze` show the newly unused ones.
- Do not chase the transitive cascade in one pass. Removing a symbol may kill a helper it called: the next pass
  finds it.
- Known false-positive shapes (see `tool/find_unused_allowlist.md`): extension members used implicitly
  (`value.someGetter`), test-only interfaces such as `MixpanelClient`, analytics enum extensions generated for
  completeness. Allowlist these unless you prove zero call sites, including in generated analytics code.

### 4. Allowlist

`tool/find_unused_allowlist.json` is hand-maintained (no seed command). After deleting:
1. Re-run the scan for the area.
2. Add each remaining real false positive under `unreachable_files` (array of paths) or `unused_symbols` (map of
   file to symbol names), matching the existing shape.
3. Remove entries that no longer appear in the report (code already deleted or renamed), including any entry for
   something you deleted.
4. Add a one-line reason and an owner to `tool/find_unused_allowlist.md` for every new entry.

### 5. Verify

```bash
make ci-static          # includes format-check, analyze, find-unused-ci
fvm flutter test
```
`find-unused-ci` must exit 0 with no "New dead code not in allowlist" and no "now stale" section. If your own
deletions exposed new findings, repeat from step 1. Two passes is usually enough.

### 6. Report

Files deleted (count), symbols removed (qualified names), allowlist entries added or removed with reasons, and
judgment calls.

## All areas

Do not loop sequentially. List areas with `ls lib/features` and `ls lib | grep -v features`: each feature is one
area, and the remaining top-level folders are one more. Spawn one `fast-worker` subagent per area **in one
message** so they run in parallel. Each prompt is self-contained:

```
Run the prism-remove-unused-code skill's single-area workflow for <area> only, in <worktree>.
- Touch only files under <area>/ and its mirror under test/.
- Do NOT edit tool/find_unused_allowlist.json or tool/find_unused_allowlist.md (the orchestrator
  reconciles them once, to avoid write races).
- Do NOT re-run the full-repo scan after your deletions.
- Run `fvm flutter analyze --no-pub --no-fatal-infos` after your edits and remove imports your deletions orphaned.
Report (under 200 words): files deleted, symbols removed, allowlist entries still needed and why, judgment calls.
```

Then the orchestrator applies all allowlist changes in one edit, runs step 5, and reports grand totals plus one
line per area, flagging any "judgment needed". If `find-unused-ci` still finds something, it is a cross-area
cascade: run a second round for those areas or leave it for the next sweep.

## Rules

- Never hand-edit or delete generated files. They regenerate from `build_runner` or
  `dart run tool/generate_analytics_schema.dart`.
- Conservative bias: when in doubt, allowlist instead of delete, and say so.
- `make find-unused-ci` is the gate. Its purpose is an accurate allowlist, not zero findings.
- One PR per cleanup pass. Do not bundle unrelated changes.
