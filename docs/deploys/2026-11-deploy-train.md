# Deploy train, November 2026

Firebase project: `prism-wallpapers`. Facts below are dated 2026-11-02 and 2026-11-03.

## Owner decisions

- Wall `5BPVSQZJXR` has no desktop companion. A manual stop of the backfill cut off its Worker request. The Worker studio claim stays `in_progress` and returns `worker 409 in_progress`. This is the fail-closed rule in `docs/features/studio.md`: after a provider request starts, an unknown outcome blocks the id, so the Worker never pays twice. The owner kept the rule and skipped the wall. Run the backfill with `--start-after=5BPVSQZJXR`.
- Do not stop a running `--apply` backfill by hand. To limit spend, use `--limit=N` before the run starts.
- The desktop backfill shares the $2 daily Studio budget with `planStudioBatch` (10 candidates at 20:00). A backfill that uses up the budget before 20:00 makes those candidates fail with `budget_exhausted`. Run the backfill after the 20:00 batch (the nightly task ran at 23:30).

## Operator facts

- Local Application Default Credentials sent Cloud Vision calls to the quota project `whatsappclone-6c198`, where Vision is not enabled. Fix: `gcloud auth application-default set-quota-project prism-wallpapers`. Production functions do not use local ADC.
- The Doppler token is scoped to the main checkout. Run Doppler commands from the main checkout:

```sh
cd <main checkout> && GOOGLE_CLOUD_PROJECT=prism-wallpapers GCLOUD_PROJECT=prism-wallpapers \
  doppler run --project prism --config prd -- \
  sh -c 'cd <worktree>/functions && npm run studio:desktop-backfill -- --limit=5 --apply'
```

- To write `functions/.env` from a worktree: `make functions-env DOPPLER_PROJECT="prism --scope <main checkout>"`.
- A full `firebase deploy --only functions` logs `failed to update` for some instances after a 429 quota error. The CLI retries them. Check the live state, not the log.
- Add the Worker secret with `gh variable get NEXT_PUBLIC_MIXPANEL_TOKEN --repo Hash-Studios/Prism | npx wrangler secret put MIXPANEL_TOKEN --name prismwalls-links`. No real web download was tracked in Mixpanel to prove it.
- All functions deploy when a shared module such as `notificationCatalog.ts` changes.

## Not run on 2026-11-02 (verify whether still pending)

- `studioConfig/current.desktopCompanions = true` (#783). It waits for the backfill. Each new approved Studio wall then costs about $0.0745. Needs a separate OK.
- Duo batch (#770, about $1.68 plus extras). It waits for the backfill because both use the Studio budget. Needs a separate OK.
- Wrapped job: `npm run job:wrapped`, then `-- --apply` (about $2.50 in Firestore reads; run about 30 November). Then Remote Config `wrapped_2026_enabled = true` on 1 December. Then `npm run job:wrapped -- --notify --apply` for the launch push.
- Two-phone `redeemCode` IP check (#781). The owner does it with two phones on different networks.
- AI receipts migration (`migrate:ai-receipts`, #616, #617, #620): state was not checked.
- `onReviewQueueChanged` logged errors before its fix. It needed a full day of monitoring.
