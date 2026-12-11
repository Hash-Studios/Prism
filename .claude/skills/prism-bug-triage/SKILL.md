---
name: prism-bug-triage
description: Sweep all open Prism bug signal (GitHub issues plus unresolved Sentry issues), dedupe and rank it, fan out one fix agent per confirmed bug, and close the loop with reporters. Use for "triage the bugs", "clear the bug backlog", "sweep Sentry and GitHub", or a bug digest with fixes dispatched. Not for feature work, releases, or App Store review triage.
---

# Prism bug triage

This skill owns the sweep, ranking, dispatch and reporting. Each fix is delegated to its own agent
(one bug = one worktree = one branch = one PR). Repo: `Hash-Studios/Prism`, default branch `master`.

## Preconditions

Stop and report which one broke, rather than run a half-blind sweep:
```sh
gh auth status
doppler secrets --project prism --config prd --only-names   # needs SENTRY_ORG, SENTRY_PROJECT, SENTRY_AUTH_TOKEN
```
Never print secret values.

## 1. Sweep

Use both sources. Users report what they see; Sentry reports silent crashes.

```sh
gh issue list --repo Hash-Studios/Prism --state open --label bug \
  --json number,title,body,author,createdAt,comments,labels --limit 100
gh issue list --repo Hash-Studios/Prism --state open \
  --json number,title,body,author,createdAt,labels --limit 100    # also unlabeled and mislabeled
doppler run --project prism --config prd -- sh -c \
  'sentry-cli issues list --org "$SENTRY_ORG" --project "$SENTRY_PROJECT" --query "is:unresolved" --max-rows 50'
```

Read each unlabeled or ambiguous issue and classify: defect (in scope) or feature request or question (leave
untouched: `enhancement/new feature`, `feature_request`, `question`, `v3`). When in doubt, treat as ambiguous.

Sentry covers the Flutter app only. Cloud Functions has no Sentry, so a Functions bug shows up only through a
GitHub report or `firebase functions:log`. `sentry-cli` gives titles, counts and tags (`events list
--show-tags`) but no stack frames: if a Sentry issue cannot be diagnosed from title, tags and code reading, mark it
ambiguous.

Issue roles are the five in `docs/agents/triage-labels.md`. Run `gh label list --repo Hash-Studios/Prism` before
applying one. Only `wontfix` is guaranteed to exist. Create a missing one with `gh label create` only if the doc
confirms it is one of the five. Otherwise write a plain comment stating the role.

## 2. Dedupe and cluster

A GitHub issue and a Sentry issue for the same crash are ONE bug: keep both references (the reporter gets the
confirmation ask, the Sentry issue gets resolved). Cluster by area (feed, wallpaper apply, coins/premium,
notifications, onboarding, web) so two hunts do not rediscover the same defect.

## 3. Rank

1. Crashes and data corruption.
2. Wrong coins, premium or subscription state (near-crash severity: real economy and paid tier).
3. Broken core flows (feed, apply/download, auth, notification routing).
4. Cosmetic and UI/UX.

Within a tier: Sentry event or affected-user count, then recency.

## 4. Split

**Dispatchable**: a nameable symptom plus enough signal for hunt-bug intake (repro, a `sourceTag` or stack
trace, or a clearly pointable screen or callable). Everything else (needs a product decision, undiagnosable,
might be intended) goes on the **ambiguous list for the user**. Never dispatch a guess. Label ambiguous GitHub
issues `needs-info` when you need more from the reporter.

## 5. Dispatch

For each dispatchable bug in ranked order, spawn a subagent (default type) with: fix this
ONE bug with a failing test first, open one PR, plus the full intake (issue number and body, Sentry title and tags, expected vs actual, repro, area
guess: `lib/`, `functions/`, `web/`). Run **at most 3 concurrently** (each has its own toolchain) and **at most
8 per invocation**. List the rest in the digest as queued. Label each dispatched issue `ready-for-agent` (or
comment, see step 1).

## 6. Close the loop per merged fix

- **GitHub bug**: only with explicit authorization (a reply reaches a real user). Comment, do not close:
  ```sh
  gh issue comment <N> --repo Hash-Studios/Prism --body "This should be fixed by #<PR> (<one-line what changed>). @<reporter> could you confirm this resolves it for you? It'll ship in the next release."
  ```
  The reporter's confirmation or the next release closes it.
- **Sentry bug**:
  ```sh
  doppler run --project prism --config prd -- sh -c \
    'sentry-cli issues resolve --org "$SENTRY_ORG" --project "$SENTRY_PROJECT" <ISSUE_ID>'
  ```
- A `functions/src/*` fix that is merged is not live: `make deploy-drift` shows master against production, and
  `make functions-deploy` is the deploy (human-gated, see `prism-release`). Say "merged, not deployed" in the
  digest.
- If a hunt escalates (CI red after its cap, needs a human), its worktree stays on disk.
  Carry that into the digest. Do not retry it.

## 7. Digest

One summary the user can read cold: date; swept counts and distinct bugs after dedupe; then lists for fixed and
merged (issue, PR, reporter pinged or Sentry resolved), merged but not deployed, PR open, escalated (why, worktree
path), ambiguous (what decision is needed), queued (run again).

## Guardrails

- One triage invocation at a time. Parallel hunts are the design; parallel sweeps double-dispatch.
- Defects only. Never touch feature requests or questions.
- Never resolve a Sentry issue or ping a reporter for a fix that is not merged.
- Never call a Functions fix live when only the PR is merged.
- Merge only when the owner asked.
