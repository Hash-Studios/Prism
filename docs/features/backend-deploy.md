# Backend release notes

Do not deploy from this page without the human owner's yes at each step. The `prism-release` skill (`.claude/skills/prism-release/SKILL.md`) has the same rule. Worker runbook: `infra/cloudflare/README.md`.

## Rules for every deploy

- Never use `--force` on `firebase deploy`. It can delete a live index or a function that `firestore.indexes.json` or `index.ts` does not list.
- `firestore.indexes.json` must list every live index. Compare the live list first (`gcloud firestore indexes composite list --project=prism-wallpapers`). A `live only` index must be added to the file before an index deploy.
- Wait until a new index shows `READY` before the step that needs it.
- A `live only` function stops a non-interactive functions deploy. Delete it by hand, or deploy with `--only functions:<name>`. If the code only moved it to another region, do not delete it first. See "Move a function to another region".
- Check that `firebase projects:list` shows `prism-wallpapers`. If not, `firebase login:use <email>` or add `--account <email>` to each command.
- `make functions-deploy` writes `functions/.env` from Doppler `prd`, builds, then runs `firebase deploy --only functions,firestore:indexes`. Afterwards run `git checkout -- functions/lib`.
- Whether `firebase deploy --only firestore:indexes` creates a TTL policy depends on the CLI version. Check it in the console (Firestore, TTL) after the deploy. Fallback: `gcloud firestore fields ttls update expireAt --collection-group=<group> --enable-ttl --project=prism-wallpapers`.
- The default order is: rules, indexes and TTLs, functions, migrations, worker, Remote Config keys, then the client. An old client must keep working after every step.
- Open: a `defineSecret("X")` in `functions/src` that is missing from Makefile `FUNCTIONS_SECRETS` fails the deploy. No test checks this yet.

## Check drift

- `make deploy-drift` (add `JSON=1` for JSON) compares master with production and prints a deploy plan. It changes nothing. Needs a trusted checkout, committed source, gcloud login for `prism-wallpapers`, `npm ci` in `functions/` and `web/`, and a Wrangler login (account from `CLOUDFLARE_ACCOUNT_ID`, else `BROWSER_RENDERING_ACCOUNT_ID` in the worker `wrangler.toml`).
- Limits: it reads deploy times, not deployed code. A deploy from an old checkout after a merge can show `in sync`. A shallow checkout can show a false `different`, never a false `in sync`. Uncommitted source makes functions and worker `unknown`.
- Any change in the import graph of `functions/src/index.ts` marks every function `different`. This is a false positive, never a false `in sync`.
- It cannot see whether a migration ran with `--apply`. Each shows `unknown` with the note in `tool/deploy_drift_migrations.json`. Update that note when you run an `--apply`.

## Production state, 2026-11-19 (dated claim, not re-verified)

- Rules, indexes (78) and TTLs (13) were in sync. 237 functions deployed 2026-11-16. Worker deployed 2026-11-13.
- Not done then:
  - `studioConfig.desktopCompanions = true`: owner did not approve. Each approval costs fal money (#783).
  - `backfillWallDepth --apply` (57 walls): fal returns 403 (exhausted balance). Top up fal first. The dry run also calls fal and costs money (#514).
  - Remote Config `wrapped_2026_enabled = true`: set on 1 December after `buildWrapped --apply`. Check the eligibility rules first (#786).
  - `seriesWeights.winter-light = 0` on 1 January 2027, and `dailyDropReserves = 2` on 4 December only if fewer than 4 Winter reserves are ready (#888).
- Done 2026-12-11:
  - `qualifyFavouriteKeys --apply`: 28,680 docs moved, 0 failed. Dry run after: 0 left (#843).
  - `backfillUsernameLower`: dry run changed 0. No apply needed (#369).
- Owner steps outside this repo: the Cloud Run quota request (#856), a tag rule for `shorebird/*` (#730), the GitHub secret `IOS_SHARE_EXTENSION_PROVISIONING_PROFILE_BASE64` (#840, missing), the RevenueCat and store trial offers (#785), the Web Bot Auth key (#832), the banner art (#895).
- Backfill scripts for colours and smart folders read `R2_PREVIEW_BASE_URL`. Set it in the shell from Doppler `prd`, else R2 previews are refused.
- 14 Remote Config keys the app reads are not in the template. Apart from `wrapped_2026_enabled`, each has a safe code default.

## First release order

```text
1 indexes  ->  wait READY  ->  2 functions  ->  3 worker  ->  4 web  ->  5 client
```

- Before you start: `make ci`, the functions tests, `make cloudflare-worker-check`, `cd web && npm ci && npm run build`. Check that the diff adds no new secret.
- Step 1: the `viewRate.expireAt` TTL. Old `viewRate` docs have no `expireAt`, so they stay.
- Step 2: `sendWallOfTheDayBuckets` runs every 15 minutes, not hourly, because an hourly job would miss the +05:30 and +05:45 offsets. Check that its Cloud Scheduler job exists in `asia-south1`. Topic name: `wall_of_the_day_utc_<p|m><hh><mm>` (`p` or `m` replaces the sign, FCM topics cannot hold `+`). If the log says "Could not read premiumCollections from Remote Config", give the functions service account read access to Remote Config.
- Step 3: after `wrangler deploy`, purge the cache for the three association URLs (`/.well-known/apple-app-site-association`, `/apple-app-site-association`, `/.well-known/assetlinks.json`). Each must give HTTP 200, JSON, no redirect. The iOS file must list `/share`.
- Step 4: `cd web && npm run deploy`. `web/public/_redirects` sends `/home-screen-setups` to `/` with 301. Worker routes on `prismwalls.com` (for example `/share*`) stay in front of the website. Do not change them.
- Step 5: follow the `prism-release` skill. The human picks the Play track and the rollout fraction.
- Console: publish the AdMob UMP GDPR message for the EEA and UK for app `ca-app-pub-4649644680694757~6175744196` before the client ships. Without it the app finds no consent form, and what the ads SDK allows then is not confirmed.

| Wrong order | What breaks |
|---|---|
| Client before functions | New builds leave the topic `wall_of_the_day` and join a bucket topic nothing sends to. `spendCoins` ignores `requestId`, so a retry can charge twice. |
| Functions before the index is READY | Tag search and "More like this" fail with `failed-precondition` until it is ready. |
| TTL policy not on | Rate docs pile up. |
| Client before the worker | New iOS installs read an association file without `/share`. Universal links do not open the app. |

## Fix wave order

```text
A indexes  ->  wait READY  ->  B rules  ->  C functions  ->  D worker (flag per wrangler.toml)  ->  E client  ->  F flag flip
```

- A: TTL overrides on `wallActionRate.expireAt` and `wallpaper_stats_daily.expireAt`. Check both show `Serving`.
- B: `admin_users` admin now also needs `email_verified == true`. Confirm the admin signs in with Google or Apple.
- C: check that the Cloud Scheduler jobs for `computeTrending`, `sweepOpenReports` and `reconcileSubscriptions` exist. Optional env `AI_WORKER_BASE_URL` (default `https://prismwalls.com`).
- D and F: `AI_REQUIRE_CHARGE` is `"true"` in `wrangler.toml` today (the old "ships false, then flip" step is done). Flipping it needs the minimum supported client to send `chargeTxId`. Owner decision. Details: `ai-charge.md`.
- E: the client needs A to D live first.

| Wrong order | What breaks |
|---|---|
| Client before functions | `restoreStreak` and `recordWallpaperAction` return `not-found`. A rewarded ad `requestId` is ignored, so a retry can credit twice. |
| Client before rules | `trending/current` and `popular/current` reads fail. The Popular tab falls back to `wallpaper_stats`. |
| Flag flip before the client | Old builds get 402 `charge_required` on every AI generation. |
| Functions before the worker | AI refunds fall back to the 10 minute rule. Nothing breaks. |

## Colour search order

1. Deploy the index (`walls`: `colors` array contains, `review`, `createdAt` desc, `__name__` desc). Wait until `READY`. Without it a colour-only search fails with `failed-precondition`.
2. Deploy `onWallCategorize` and `categorizeWallpaper`.
3. Backfill old walls: `cd functions && npm run build`, then `node lib/scripts/backfillWallColors.js` (dry run), then `--apply`. Resume with `--start-after=<wallId>`. `--batch=<n>` (1 to 500), `--force` recomputes. A second run is safe. Needs Application Default Credentials. Not run with `--apply` when this was written.
4. Release the client.

- Colour fetch is limited to `raw.githubusercontent.com` and `prismwalls.com` (`ALLOWED_IMAGE_HOSTS`), because owners control wall image links. https only, no user info, no port, at most 3 redirects checked by hand.

## Per-feature orders

- Wall requests: see `wall-requests.md#deploy-order`.
- Coin economy v2 (spec `coin-economy-v2.md`):
  1. Indexes. Wait for the new `usersv2`, `walls` and `boosts` indexes. Check the TTL on `questEventRate.expireAt`.
  2. Rules. `premiumPreviewUnlocks`, `xp`, `xpWeek`, `cosmetics` and `private/economy` are server-only. `economyConfig` is readable by guests. Run `make rules-test` first.
  3. `make functions-deploy`. Deploy the AI worker with it.
  4. `cd functions && npm run economy:config -- --init --apply`. Without `--apply` it is a dry run. Tune later: `npm run economy:config -- --set spend.wallpaperDownload=8 --apply`.
  5. Client release.
  6. Draw: `npm run economy:config -- --set flags.drawEnabled=true --apply`, only after the official rules text exists and the store review is done (Apple 5.3.2, Google Play contests policy). It ships off.
  - Old clients (no `pricingVersion`) keep legacy prices until `flags.legacyPricingUntil` (default 2027-01-31). After that date everyone pays v2 prices, so move the date or release before it.
- Weekly Drops: `make functions-deploy` (hourly `sendDropPushes`), then the client. Only new clients subscribe to the `drops` topic. Older clients get the inbox entry but no push.
- Depth Effect (spec `depth-effect.md`):
  1. Put the fal key as `FAL_API_KEY` in Doppler `prd`, then `make functions-secrets-sync`. A functions deploy fails without it.
  2. `firebase deploy --only firestore:rules,firestore:indexes --project prism-wallpapers`. Wait for the `walls` index (`review`, `depth.tier`, `createdAt`).
  3. `make functions-deploy`.
  4. Calibration sample: `cd functions && npm run build && FAL_API_KEY=<key> node lib/scripts/backfillWallDepth.js --limit=50`. It is a dry run but calls Vision and fal, so it costs money. Read the printed tiers.
  5. Device check: set 3 `auto` and 3 `menu` walls on an iPhone. iOS must put the subject in front of the clock for `auto`, and from ••• then **Depth Effect** for `menu`.
  6. Backfill: `node lib/scripts/backfillWallDepth.js --apply`. Resume with `--start-after=<wallId>`.
- Remix (spec `remix.md`): rules, then indexes (`walls`: `remixOf`, `review`, `createdAt` desc, wait `READY`), then functions (`onWallRemixWritten` new, `onWallSubmitted` changed), then the client that writes `remixOf`. Finish all before the store build.
- Editors' Choice and wall credits: rules, indexes (`walls`: `review`, `editorsChoiceAt` desc, wait `READY`), functions (`setEditorsChoice`, `onWallApproved`, `projectUserProfile`), then the `walls.byStudio` backfill: `cd functions && npm run build && node lib/scripts/backfillWallStudio.js` (dry run), `--apply` only with the owner's OK. Then the client.

## Cloud Run CPU budget

- Each 2nd gen function is one Cloud Run service. The project has one "Total CPU allocation" quota (`run.googleapis.com/cpu_allocation`) per region: 200 vCPU in `asia-south1` and in `us-central1`.
- Idle instances use their vCPU. A deploy starts one new instance per updated function while the old ones can stay live. `maxInstances` does not reserve CPU.
- 2026-11-09: the full 3.26.0 deploy had 200 instances live in `asia-south1` from 14:51 to 14:57 UTC. `onWallModerate`, `onCreatorStatsDailyWritten` and `processCreatorStatsDailyQueueScheduled` could not start new revisions. Normal days: median 7 live instances, p99 46.
- Raise `maxInstances` only when the 30-day peak of active instances needs it, or the function is at its cap and turns work away. A peak equal to the cap hides refused demand. Also look for 429 responses and late events.
- Use `cpu: "gcf_gen1"` only for a light job: p95 run time times the CPU ratio is under half the timeout and half the schedule interval. CPU ratio is 1 over the 1st gen vCPU of its memory size (12 at 128 MiB, 6 at 256, 3 at 512, about 2 at 1024). Production p95 comes from full CPU, so this is an estimate. Check the job's logs after the deploy.
- The budget limits what traffic can use. It does not make a deploy fit, because old and new revisions are live together.
- If the budget test fails: lower a `maxInstances` above its 30-day peak, move a light job to `gcf_gen1`, or ask the owner for a quota increase. After Google grants it, change `REGION_CPU_QUOTA_VCPU` in `common.ts` to the lowest quota of the regions.
- Caps with known effect when traffic is above them:
  - `onOwnedWallWritten` cap 3 (peak 20): a new wall shows in feeds only after `originalProtected` is set.
  - `onWallCategorize` cap 2 (peak 8): categories come later.
  - `onWallModerate` cap 1 (peak 2): moderation signals come later.
  - Other triggers: Firestore events that get a 429 are delivered again for up to 24 hours (Eventarc). After that they are discarded. For a longer backlog, raise the cap and backfill the records not processed.
  - Callables and HTTP functions at the cap wait about 30 seconds, then get a 429.
  - Setting these three triggers back to their peaks needs 24 more vCPU, so a quota increase.
- Find the 30-day peak: Cloud Monitoring `run.googleapis.com/container/instance_count` with `metric.label.state="active"`, filter `resource.label.location`, align 60 seconds, sum by `resource.label.service_name`, max per service. Skip full-deploy minutes. A short burst can exceed the 60-second sample. The service name is the function name in lower case.
- If a deploy fails with "Quota exceeded for total allowable CPU per project per region", the old revision still serves.
  1. Search the deploy log for each failed function.
  2. Check CPU use in that region: metric `serviceruntime.googleapis.com/quota/rate/net_usage` with `quota_metric="run.googleapis.com/cpu_allocation"`, aligned with a 60-second `ALIGN_SUM` (not a rate). Wait until it is well below the quota (200,000 mCPU unless raised). Samples can be 240 seconds late, so use only a sample after the failed deploy ended. Do not use a fixed wait.
  3. With the owner's yes, deploy only the failed functions: `firebase deploy --only functions:<name1>,functions:<name2> --project prism-wallpapers --account <email> --non-interactive`.

## Functions kept awake

`keepFunctionsAwake` sends each function in `AWAKE_FUNCTIONS` one `OPTIONS` request every 10 minutes. Cloud Run stops an idle container after about 15 minutes, and a start takes about 3 s. A callable answers it before its handler runs, and `wallpaperPreview` refuses it with 405 before any work. This is not `minInstances`: idle time between requests is not billed, though each listed function still holds one live vCPU in `us-central1` against the regional quota.

- Add a function to the list when someone waits for it and it is often cold. A test checks that each name is an HTTP function in `us-central1` with concurrency above 1 and answers `OPTIONS`.
- To stop it: `gcloud scheduler jobs pause firebase-schedule-keepFunctionsAwake-us-central1 --location us-central1 --project prism-wallpapers`.

## Move a function to another region

Firestore is in the US (`nam5`), so a background function in `us-central1` pays much less per read or write. Firebase treats a region change as a new function plus a delete of the old one. Both copies run until the old one is deleted, so move only a function that is safe to run twice at the same time.

Why the normal deploy does not work (firebase-tools 15.15.0):

- `--non-interactive` stops at the delete. It also stops at a new function with `retry: true`.
- `--force` passes both, but deletes the old copy in the same run. A new Eventarc trigger can take up to 2 minutes to work, so events in that gap are lost.
- `--only functions:<name>` selects the old copy too, so it does not avoid the delete question.
- `make functions-deploy` in a terminal does not stop, it asks. **Yes** to the deletion question has the same gap as `--force`.

Steps, in a real terminal. The owner says yes before steps 2 and 5. `buildWebCatalog` must never run in both regions at once: before step 2, pause its old job (command in step 5) and check that no run is active (it starts at 20 past each even UTC hour and takes about 25 seconds). The web lists get older until step 3.

1. `make deploy-drift`. Then `make functions-env COIN_PACKS_ALLOW_SANDBOX=false` and `cd functions && npm ci && npm run build && cd ..`.
2. `firebase deploy --only functions:<name1>,functions:<name2> --project prism-wallpapers --account <email>`. No `--force`, no `--non-interactive`. Answer **Yes** to the retry question (asked only for a function with `retry: true`) and **No** to the deletion question. If it does not ask about deletion, stop.
3. Check that each new copy is `ACTIVE` in the new region (`gcloud functions list --v2 --regions=us-central1 --project=prism-wallpapers`, because `firebase functions:list` shows no state) and that each scheduled one has a job there (`gcloud scheduler jobs list --location us-central1 --project prism-wallpapers`). For `buildWebCatalog`, run the new job once: `gcloud scheduler jobs run firebase-schedule-buildWebCatalog-us-central1 --location us-central1 --project prism-wallpapers`. Its schedule is already on, so first check that no run is active and that the next one (20 past each even UTC hour) is more than 5 minutes away. Skip this if a scheduled run already gave a 2xx status.
4. Wait at least 15 minutes. Each new copy must have a run with a 2xx status. The old copies must have no failed run (429 counts as failed) in the last 15 minutes: an event that the old copy still retries is lost when its trigger is deleted. For each Firestore trigger, also check the queue of the old copy: find its subscription with `gcloud eventarc triggers list --location=nam5 --project=prism-wallpapers --format=yaml` (`transport.pubsub.subscription`), then check that the metric `pubsub.googleapis.com/subscription/oldest_unacked_message_age` is below the time since the new copy's first 2xx run. If it is older, or you cannot read it, do not delete. An event can wait up to 24 hours, so wait 24 hours after that first 2xx run instead.
5. Pause the old jobs so that no run is cut off: `gcloud scheduler jobs pause firebase-schedule-<name>-asia-south1 --location asia-south1 --project prism-wallpapers`. Wait until their last runs end. Then `firebase functions:delete <name1> <name2> --region asia-south1 --project prism-wallpapers --account <email>`. Always pass `--region`: without it the command deletes both copies.
6. `make deploy-drift` shows no `live only` copy.

Do not leave the move between steps 2 and 5 for long: the old copies stop every full non-interactive functions deploy.

Rollback:

- Before the delete in step 5: resume each old job that you paused (`gcloud scheduler jobs resume`, same arguments as `pause`) and check that it is `ENABLED`. For `buildWebCatalog`, first pause the new job and wait until its active run ends (a pause does not stop it), then resume the old one. Then delete the new copies with `--region us-central1` (no event is lost: the old triggers got every event too) and revert the region commit, else the next full deploy makes them again.
- After step 5: revert the region commit and do the same steps with the regions swapped.

### Background functions in `us-central1`

Safe to run twice, with the reason. The exception is `buildWebCatalog`:

| Function | Why two copies are safe |
|---|---|
| `processCreatorStatsDailyQueueScheduled` | One lease, `creatorStatsProcessorState/daily`. The second copy stops. |
| `onCreatorStatsDailyWritten` | A transaction stores the highest counters, so a repeat changes nothing. |
| `scheduleWeeklyChallenges` | Each step is a transaction on the current state. The winner push has a 5 minute lease and a `sent` marker. Do not overlap at Monday 00:00 UTC, when a week closes. |
| `buildWebCatalog` | Not safe at the same time. If two builds race, an old page can stay under a new hash in `webCatalogState/pages`. Later builds then skip that page until its content changes. The steps above pause the old job first. |
| `projectUserProfile` | Reads the current profile again in the transaction. |
| `onUserCreated` | The name reservation returns the name the user already holds. |
| `onFavouriteWritten` | The ledger entry, the count and the quest coins are transactions with fixed ids. |
| `sweepStalePhotoJobs` | The refund needs `state == "running"` and has a fixed transaction id. |
| `keepFunctionsAwake` | It writes no data. A second copy only sends the same `OPTIONS` requests again. |

Left in `asia-south1` on purpose:

- `onUidFollowCreated`: it has no sent marker. Two copies send the same follow push twice. Add a marker first.
- `sendWallOfTheDayBuckets`: its bucket claim is safe, but it makes about 12 round trips in a 12 second run. The rest is Remote Config, R2 and FCM. It pushes to every user.
- `releaseScheduledWalls`: 2 round trips per idle run, and it publishes walls and sends pushes.
- `socialPublish`, `socialPrepare`: they post in public and call X, Telegram and R2.

## Open rollout constraints (2026-10-21 audit, not verified as run)

Each step needs the owner's yes at that step.

- **Favourite ledger bootstrap** (`npm run migrate:favourite-contributions`, dry run by default). The new trigger must not ship alone: an empty ledger counts old favourites again. Order: bounded dry run and review; freeze favourite writes with a real mechanism (the `--confirm-favourites-frozen` flag does not enforce it) and drain old invocations; apply with `--apply --epoch=<stable-run-id> --confirm-favourites-frozen`, the same epoch each call, until `phase: ready`; compare ledger and aggregates; then open the gate and unfreeze. Never set the gate to ready by hand.
- **AI charge protocol.** Pause paid AI traffic and drain old callable and Worker invocations. Deploy the refund callable first, then the Worker and Durable Object together. Keep the coordinator namespace. A callable-only rollback is unsafe. Do not bulk adopt, delete or refund ownerless coordinator records.
- **Usernames.** The reservation callable and triggers go live before the app that uses them. Tightened rules refuse direct username writes from old clients, so time the rules with client adoption. Policy: a username can be reused after its account is deleted. No bulk username migration ran.
- **AI2 ids.** Deploy the backend provenance change before a client submits AI2 ids. Old ids stay valid. Collided old community ids are not rekeyed.

## Rollback

| Part | How | Note |
|---|---|---|
| Indexes | Do not roll back. Additive and cheap. | To remove one, delete it in the console. |
| TTL | `gcloud firestore fields ttls update expireAt --collection-group=viewRate --disable-ttl --project=prism-wallpapers` | Deleted docs do not come back. |
| Functions | Check out the previous commit for `functions/` and run `make functions-deploy`. If a region move is in progress or in that commit range, use the rollback in "Move a function to another region" instead. | Remove a job: `firebase functions:delete sendWallOfTheDayBuckets --region asia-south1 --project prism-wallpapers`. |
| Worker | `cd infra/cloudflare/worker && wrangler rollback`, then purge the three association URLs. | |
| Web | `cd web && wrangler rollback` | `_redirects` goes with the old build. |
| Client | Halt the staged rollout in Play Console. | iOS has no rollback. Ship a fixed build. |

Each rollback command needs the human owner's yes.
