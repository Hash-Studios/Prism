# Colour variants

## Decisions

- One wall has 2 to 5 colours. Each colour is a full wall with its own review, files, stats and favourites.
- Feed cells show no colour indicator. Detail screen only. `.impeccable.md` says chrome must not compete with wallpapers on grids.
- Firestore rules accept `variantOf` only after the server can check it. Clients cannot write `variantGroupId`, `variantIndex`, `variantLink`. `wallVariantGroups` has no rule.
- A failed server check removes `variantOf` and keeps the upload as a normal wall in review.
- Submission counts only live, approved members, so a pending removal trigger cannot make a set look full.
- Existing membership stays valid after the original `variantOf` target is gone. Siblings are not compared with each other for shape.

## Deploy order (dated claim 2026-11, nothing deployed then, not re-verified)

1. Functions: `onWallVariantWritten` (new), `onWallSubmitted` (changed).
2. Firestore rules.
3. The app release.

- An old app never writes the new fields.
- Use `docs/features/backend-deploy.md` for commands. Do not deploy without the owner's yes.

## Studio plan (plan only, nothing generated)

- A paid run needs the owner's OK.
- Plan: pick approved Studio walls with `studioCandidateId`. Build 2 prompts per wall from the series palettes without the wall's own palette, same subject. Queue one run with `variantOf` set to the original wall id. Generate, run gates, publish with `review: false`, `origin: studio`. Admin approval joins the wall to the set via `onWallVariantWritten`. `planPaletteVariants` is a proposed name, not in the repo.
- Skip the `studioSubjectUse` write. The subject is not new.
- Variant candidates count toward `maxCandidatesPerDay` and share the daily budget with desktop companions.

### Cost

- GPT Image 2.5 `high`: $0.07 per image (default model). Seedream 5 Lite: $0.04.
- Vision: 3 features per image, about $0.0045. The depth series adds 2 Vision units and one BiRefNet call. The BiRefNet price is not in the repo. Measure it on the fal invoice.
- Retries are unknown. Measure how many candidates fail after the fal call. A failure after the call keeps the charge.

| Item | Cost |
|---|---|
| One GPT variant | $0.0745 |
| One wall, 2 GPT variants | $0.149 |
| One Seedream variant | $0.0445 |
| One wall, 2 Seedream variants | $0.089 |

- The worker budget counts image cost only. `STUDIO_DAILY_BUDGET_USD` is 2 (28 GPT images, the 29th returns 429 `budget_exhausted`). `STUDIO_MONTHLY_BUDGET_USD` is 60 (857 images). Both are in `infra/cloudflare/worker/wrangler.toml`.
- The default daily plan uses 10 images ($0.70), leaving $1.30. That covers 9 walls with 2 GPT variants each ($1.26).

### Same-creator check

- Studio walls carry the Studio account email and no user email. `sameCreator` (`functions/src/wallVariants.ts`) compares emails, so two Studio walls pass.
- `wallRecord` sets no initial `creatorUid` on Studio walls. `onWallAuthoredContentWritten` assigns it later, so ownership checks must work before and after.
- A user wall still gets `not_owner`, because its email differs. Confirm this before you write a Studio rule.
- Option A: require `origin: "studio"` on both walls and the same `studioRunId` (a variant run reuses the original run id). Option B: require `origin: "studio"` on both only. Recommended: B, no change to run ids.
