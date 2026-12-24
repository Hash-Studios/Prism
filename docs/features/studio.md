# Prism Studio

## Decisions

- Nothing goes live without admin approval. Approval publishes at once, so review time is go-live time.
- Studio walls send no push: no admin push, no "Your wallpaper is live" push, no follower push. Nobody uses the Studio account on a device.
- A wall counts as a Studio wall only when `origin` is `studio` and its candidate doc points back at the same wall id. Clients cannot write `studioRuns`, so a user cannot fake it. If the lookup fails, the hooks throw before owner sync or notifications.
- A verified Studio wall is not evidence for the `firstWallpaperUpload` coin award. A failed provenance lookup awards no coins.
- Duplicate check uses correlation of a 16x36 grey thumbnail (reject at 0.93 or higher). A 64-bit dHash was tried first and called different After Dark walls the same, because their black areas give the same bits. Near copies scored 0.97 or higher, different scenes 0.84 or lower.
- Winter Light has `startsOff: true`, so a deploy does not start Winter candidates. Enable it with `seriesWeights["winter-light"]` above 0. A manual run with `seriesId: "winter-light"` always works.
- Winter Light subjects show no person, ornaments, gift, or religious building or symbol.
- Weekly Drop reserve: the first passing Studio wall each UTC day gets `dropReserved: true`. A series with 3 waiting walls gets no reserve (`STUDIO_DROP_SERIES_CAP`), because all candidates start together and After Dark always publishes first. A Drop theme in `studioConfig/current.dropSeries` (key is the week key of the upcoming Drop) raises the cap to 10 and reserves only that series.
- Add subjects before you raise `dailyCandidates`. Subjects have a 21-day cooldown.
- Model: default GPT Image 2.5 Sunburst on fal at `high` quality, about $0.07 per image. Seedream 4.5 and Seedream 5 Lite are also approved ($0.04 reserved). Z-Image Turbo is consumer-only and rejected for Studio. Model rules live in `FAL_MODELS` in `infra/cloudflare/worker/src/ai.ts`. No visual test of the models was run yet. Compare the first week of candidates before you commit to one model.
- Worker spend: after a fal request starts, failures and unknown billing outcomes keep the reservation charged and the id is not released for another paid attempt. A stuck claim returns 409 `in_progress`. Reusing another id can cause another charge.
- The worker has its own Studio budget (`STUDIO_DAILY_BUDGET_USD`, `STUDIO_MONTHLY_BUDGET_USD` in `wrangler.toml`). `STUDIO_FAL_API_KEY` is optional. Without it Studio uses `FAL_API_KEY`.
- Admin rejection retains the final JPEG and thumbnail, because `undoRejectWall` restores their URLs. Immediate deletion would break undo.
- Telegram post: `onStudioWallApproved` posts the first Studio wall approved each day (India time). A lost Telegram response keeps the day claimed, so a post is never sent twice.
- Depth Effect series: a candidate passes only with depth tier `auto` or `menu`. A check that cannot run puts the candidate back in the queue.
- Never sign in to Prism with the Studio email. Sign-in finds a profile by Auth uid, so it makes a second profile with the same email.

## Setup (owner)

1. `gcloud auth application-default login` as the Prism owner.
2. In `functions/`, run `GOOGLE_CLOUD_PROJECT=prism-wallpapers npm run studio:account` (dry run). Then run it again with `-- --apply`. It creates the profile `usersv2/prism-studio` (`studio@prismwalls.com`) if no profile has that email, and `studioConfig/current` with `generationEnabled: false`. If the doc exists, it fills only empty identity fields.
3. Make one random secret. Set it as `STUDIO_SECRET` in the worker (`wrangler secret put STUDIO_SECRET`) and in Firebase (`make functions-secrets-sync` after you add it to Doppler `prd`). `processStudioCandidate` also needs `FAL_API_KEY` in Doppler `prd` for the depth check.
4. Deploy the worker.
5. Deploy the functions: `processStudioCandidate`, `planStudioBatch`, `runStudioBatch`, `onWallApproved`, `onWallSubmitted`.
6. Set `generationEnabled: true`. Test with `cd functions && npm run studio:run -- --count 1`. Check the candidate reaches `pending_review`, approve it, check it shows at the top of Latest and no push arrived.
7. When 5 Studio walls are live, run `npm run studio:account -- --apply` again. It adds `{"email": "studio@prismwalls.com", "rank": 0}` to the Remote Config list `onboarding_starter_pack_v1` and publishes it. The 3 lowest ranks are ticked by default, so rank 0 makes new users follow Studio. To list Studio but not tick it, add `--rank` with a number higher than the third rank. With fewer than 5 live walls the script skips this step.

## `byStudio` backfill

- Walls approved before `walls.byStudio` existed need `functions/src/scripts/backfillWallStudio.ts`. Older Studio walls have no field until it runs.
- Dry run (default, writes nothing): `cd functions && npm run build && node lib/scripts/backfillWallStudio.js`.
- Write: same command with `--apply`. Get the owner's OK first. It needs Application Default Credentials for project `prism-wallpapers`.

## Limits

- No reserve: if nobody reviews for a day, no Studio walls go live that day.
- The app shows no AI label yet. `PrismWallDocDto` reads `aiMetadata` only, not the top-level AI fields.
- The duplicate check compares Studio walls only, not community walls.
- No backend job deletes the retained final images of admin-rejected walls. Owner options: keep them for undo (now), or approve a retention window followed by deletion.
- A worker crash or failed result write can leave a permanent in-flight claim. Automatic recovery needs a stored provider job or result and is not implemented.
- `.env.example` does not list `STUDIO_SECRET` or `STUDIO_FAL_API_KEY`. Doppler provisioning is not verified.
- Live generation, review, feed placement and notification behavior still need post-deploy checks.
