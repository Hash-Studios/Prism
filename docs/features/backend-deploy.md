# Backend release notes

This page gives the exact order to ship the backend changes in this release. It covers Firestore indexes, Cloud Functions, the Cloudflare worker, the website, and the client.

Do not deploy from this page without the human owner's yes at each step. The `prism-release` skill (`.claude/skills/prism-release/SKILL.md`) has the same rule.

## Where to find it

| Item | Path |
|---|---|
| Index and TTL settings | `firestore.indexes.json` |
| Firebase settings | `firebase.json`, `.firebaserc` (project `prism-wallpapers`) |
| Functions | `functions/src/index.ts` |
| Worker | `infra/cloudflare/worker/` (`wrangler.toml`, name `prismwalls-links`) |
| Website | `web/` (`wrangler.toml`, name `prismwalls`) |
| Release steps | `.claude/skills/prism-release/SKILL.md` |
| Worker runbook | `infra/cloudflare/README.md` |

## Platforms

The backend serves Android and iOS. Two items are iOS only:

- The Apple association file (`/share` paths) in the worker.
- The App Store badge and link on the website.

## Free and Pro

No change. No step in the first release of this guide touches coins, premium, or subscription rules, and that release does not change `firestore.rules`. Later sections that change rules, such as Wall requests, include their own rules step. Follow the order in each section.

## Check drift

Use this check before a release to see what master has that production does not.

```sh
make deploy-drift          # table and deploy plan
make deploy-drift JSON=1   # the same data as JSON
```

The command does not change production. The Make target builds `functions/lib` on your machine. The check creates a temporary manifest file. All live calls read data. The check does not deploy, run `--apply`, or publish Remote Config.

The check prints names, states, times, and options. It does not print secret values or environment values.

Before you run it:

1. Use a trusted checkout. The manifest command loads the local functions code. It does not isolate that code from your machine or network.
2. Commit all function and worker source changes before the check.
3. Log in to gcloud with an account that can read `prism-wallpapers`.
4. Install the functions packages: `cd functions && npm ci`.
5. Install the web packages: `cd web && npm ci`. The check uses the installed Wrangler. It does not install packages.
6. Log in to Wrangler before the check. The check gets the Cloudflare account from `CLOUDFLARE_ACCOUNT_ID`. If that is not set, it uses `BROWSER_RENDERING_ACCOUNT_ID` in the worker `wrangler.toml`.

What it compares:

| Kind | Master | Live |
|---|---|---|
| Rules | `firestore.rules` | The released ruleset (Firebase Rules API). Whitespace between tokens is not drift. String and comment text must agree. |
| Index | `indexes` in `firestore.indexes.json` | `gcloud firestore indexes composite list`. Field order and array configuration must agree. An automatic trailing `__name__` field is ignored. |
| TTL | `fieldOverrides` with `ttl: true` | `gcloud firestore fields ttls list`. The policy must be `ACTIVE`. |
| Function | The deploy manifest from `functions/lib`, per region | `gcloud functions list --v2` |
| Function options | Memory, CPU, and max instances, with the firebase-tools defaults | The same fields on the live function |
| Worker | The last master change under `infra/cloudflare/worker/` (not `test/`) | The last Wrangler deployment |
| Remote Config key | The keys that `lib/` and `functions/src` read | The published template |
| Migration | Every script in `functions/src` that accepts `--apply` | Cannot be read. See below. |

Each item gets one status:

- `in sync`: the compared fields agree. For functions and the worker, the deploy time is not before the last source change.
- `missing live`: master has it, production does not.
- `different`: both have it, but they do not agree.
- `live only`: production has it, master does not.
- `unknown`: the check cannot read it. Ask the owner.

How a function is `different`:

- The live function is not `ACTIVE`.
- A file in the import graph of `functions/src/index.ts` landed on master after the live deploy time. Shared package files and the TypeScript configuration also affect every function. This can identify old code even if the function name did not change. The time is when the merge landed on master, not when the commit was written.
- An option that the source sets is not the live value. If the source does not set max instances, the check does not compare it.

The import graph includes relative imports, re-exports, `require()`, and literal `import()` calls. It accepts single and double quotes. An unresolved relative import or nonliteral dynamic import makes the function check `unknown`.

The entrypoint loads all exported modules when any function starts. A top-level change in one module can change other functions. So every function gets the full entrypoint graph, and a change to one function module marks every function `different`. This gives a false `different`, never a false `in sync`. The functions deploy sends all functions in one step, so the plan does not change.

Limits:

- A deploy from a branch before its merge shows `different` until the next deploy. This is safe.
- A deploy from an old checkout after a merge can show `in sync`. The check reads deploy times, not the deployed code. The same limit applies to the worker. An `in sync` status does not prove that production has this checkout's code.
- In a shallow checkout, the oldest commit in the history shows every file as changed at its own time. An older function or worker change can then look recent and show a false `different`. It cannot show a false `in sync`. Use a checkout with full history for exact times. The check does not fetch history.
- Uncommitted source changes make the function or worker check `unknown`. The time comparison needs source files that agree with `HEAD`.
- Remote Config extraction uses source text, not a Dart or TypeScript parser. It recognizes Remote Config receiver names and `rc`, but not every custom alias. A recognized read with an unresolved key adds an `unknown` item. Known keys still appear in the result. Other unrecognized source forms can be absent from the result.
- The check cannot see whether someone ran a migration with `--apply`. Each migration shows `unknown` and the note from its PR or this page. The notes are in `tool/deploy_drift_migrations.json`. When you run an `--apply`, update its note.

The plan uses the order in the `prism-release` skill: rules, indexes and TTLs, functions, migrations, worker, Remote Config keys. Each step shows the reason, the command, and the PR that added each item. The check does not run the commands. Each deploy still needs the owner's yes.

Two results need special care:

- A `live only` index. `firestore.indexes.json` must list every live index. A deploy with `--force` deletes the index. Add it to the file before you deploy indexes.
- A `live only` function. A non-interactive functions deploy stops on it. Delete it by hand, or deploy with `--only functions:<name>`.

If a source cannot be read, its kind shows `unknown`. The check continues with the other sources and exits with 1. An error message gives the program name, the exit code, or the HTTP status. It does not contain command output, HTTP response bodies, or the text of an unexpected exception. Drift alone does not make the command fail. An unresolved Remote Config key alone does not make the command fail.

## Production state, 2026-11-19

This is the result of a deploy catch-up against master `22938e93d` (release 3.32.0). Each write had the owner's OK.

### Live with no deploy

| Part | Live state | How it was checked |
|---|---|---|
| Rules | In sync. Released 2026-11-13. | Content compare (`make deploy-drift`) |
| Indexes and TTLs | 78 indexes and 13 TTL policies in sync | Content compare |
| Functions | 237 functions, deployed 2026-11-16 | The live source zip matches master `functions/src` and `package.json`. Each function has the `GH_*` and `R2_*` env names. |
| Worker | Deployed 2026-11-13 18:30 UTC, after the last change at 07:19 UTC. `AI_REQUIRE_CHARGE` is `"true"`. | Deploy time only |
| Run-once jobs | `moods/current`, `trending/current`, `creatorDirectory`, `webCatalogState/pages`, `challengeThemes`, `economyConfig/current` (version 2), AI routing KV | Read each doc or key |

### Changed on 2026-11-19

| Item | Change | PR |
|---|---|---|
| Studio test run | Run `m1795097194314` made 4 `winter-light` candidates for review. | #888 |
| `studioConfig/current` | `seriesWeights.winter-light = 2`, `dropSeries.2026-W50 = winter-light`, `dropTitles.2026-W50 = "Winter Drop"` | #888 |
| `backfillWallColors --apply` | 5 walls | #480 |
| `backfillWallSignatures --apply` | 3 walls | #608 |
| `backfillWallCollections --apply` | 8 walls filed | #517 |
| `firestore.indexes.json` | Adds the live `walls` index (`review`, `editorsChoiceAt`). Older clients use it. No deploy. | none |

The colours and smart folder scripts read `R2_PREVIEW_BASE_URL`. Set it in the shell from Doppler `prd` before you run them. Without it, R2 preview images are refused.

### Not done

| Item | Why | PR |
|---|---|---|
| `studioConfig.desktopCompanions = true` | The owner did not approve it. Each new approval would cost fal money. | #783 |
| `qualifyFavouriteKeys --apply` (28,680 docs) | 2026-12-11: 97.7% of 7-day users run 3.25.0 or newer. Waits for the owner's OK | #843 |
| `backfillWallDepth --apply` (57 walls) | fal returns 403 (exhausted balance). Top up fal first. The dry run also calls fal and costs money | #514 |
| Remote Config `wrapped_2026_enabled = true` | Set on 1 December, after `buildWrapped --apply`. The 2026-11-19 dry run read 55,433 users and found 16 eligible. Check the eligibility rules before launch. | #786 |
| `seriesWeights.winter-light = 0` | Set on 1 January 2027 | #888 |
| `dailyDropReserves = 2` | On 4 December, only if fewer than 4 Winter reserves are ready | #888 |

Owner steps outside this repo: the Cloud Run quota request (#856), a tag rule for `shorebird/*` (#730), the GitHub secret `IOS_SHARE_EXTENSION_PROVISIONING_PROFILE_BASE64` (#840, missing), the RevenueCat and store trial offers (#785), the Web Bot Auth key (#832), and the banner art (#895).

Fourteen Remote Config keys that the app reads are not in the template. Apart from `wrapped_2026_enabled`, each has a safe code default, so no publish is needed.

## How it works

### Before you start

1. Make sure that `firebase projects:list` shows `prism-wallpapers`. If it does not, run `firebase login:use <email>` or add `--account <email>` to each command.
2. Run the local gates from the repo root: `make ci`.
3. Run the functions tests: `cd functions && npm ci && npm run build && node --test lib/__tests__/`.
4. Run the worker tests: `make cloudflare-worker-check`.
5. Run the web build: `cd web && npm ci && npm run build`.
6. Make sure that no step needs a new secret. The diff adds no new `process.env` name, no new Doppler key, and no new Wrangler binding.

### Order

```text
1 indexes  ->  wait READY  ->  2 functions  ->  3 worker  ->  4 web  ->  5 client
```

### Step 1. Firestore indexes

What changes in `firestore.indexes.json`:

| Change | Detail |
|---|---|
| New composite index | Collection `walls`: `tags` (array contains), `review` (ascending), `createdAt` (descending). Tag search and "More like this" use it. |
| New TTL field override | Collection group `viewRate`, field `expireAt`, `ttl: true`. Rate docs now carry `expireAt` (24 hours after the view). |

Commands:

```sh
firebase firestore:indexes --project prism-wallpapers --account <email>
firebase deploy --only firestore:indexes --project prism-wallpapers --account <email> --non-interactive
gcloud firestore indexes composite list --project=prism-wallpapers
```

Rules for this step:

- Compare the live list with `firestore.indexes.json` first. The file must list every live index. A forced deploy deletes indexes that the file does not list. Never use `--force`.
- Wait until the new `walls` index shows state `READY`. The Firebase console (Firestore, Indexes) shows it as `Enabled` after `Building`. A large `walls` collection can take a long time.
- Do not start step 2 until the index is ready.

Console step, TTL: open Firebase console, Firestore, TTL. Make sure that a policy for `viewRate.expireAt` exists and shows `Serving`. If it does not, the CLI did not create it. Create it in the console. The `gcloud` form is `gcloud firestore fields ttls update expireAt --collection-group=viewRate --enable-ttl --project=prism-wallpapers`. I did not run it. The TTL policy only deletes docs that have `expireAt`. Old `viewRate` docs have no `expireAt`, so they stay.

### Step 2. Cloud Functions

Changed or new exports in `functions/src/index.ts` (from `git diff`):

| Function | Change |
|---|---|
| `sendWallOfTheDayBuckets` | New. Scheduled job. Runs every 15 minutes (`*/15 * * * *`, UTC, `retryCount: 1`). Sends the Wall of the Day push to the topic of each UTC offset where it is 09:00 local. |
| `wallOfTheDay` | Changed. Still runs at 03:30 UTC (`retryCount: 2`). Skips when today's pick exists. Skips streak-exclusive and premium-collection walls. Sends to the legacy topic `wall_of_the_day` for old clients. |
| `sendStreakReminders` | Changed. `timeoutSeconds: 540`. Chunks of 25. Sent marker first, rollback on failure. |
| `claimDailyStreak` | Changed. Time zone re-lock when the device offset differs and 24 hours passed since the last claim. |
| `sendWinBackPushes` | Changed. 2-day window per step. Sends to the uid topic and the FCM token. |
| `spendCoins` | Changed. Optional `requestId`. A repeated request returns the first result and does not charge twice. |
| `awardCoins` | Changed. `reason` is trimmed to 200 characters. |
| `categorizeWallpaper` | Changed. Rejects a bad `wallId` with `invalid-argument`. |
| `deleteAccount` | Changed. Also deletes `blockedUsers`, `referralStats`, `subscriptionSync`, `githubUploadStats`, `badgeCheckRate`, and `coinAdRateDaily` docs. A failed delete now fails the call. A retry is safe. |
| `recordWallpaperView`, `recordSetupView` | Changed. Use `FieldValue.increment`. Rate docs get `expireAt`. |
| `onWallApproved` | Changed. Stamps `approvedNotifiedAt` so one approval sends one set of pushes. |
| `onFollowCreated` | Changed. Fixed inbox doc id. Reads the user again before it pushes. |
| `onWallSubmitted`, `onContentReportCreated`, `onCampaignNotificationRequested`, `onNotificationCreated` | Changed. Personal pushes go to the uid topic and the FCM token. |

All other exports are not changed in the diff. Firebase can still redeploy them.

Commands:

```sh
firebase functions:list --project prism-wallpapers --account <email>
make functions-deploy FIREBASE_ACCOUNT=<email>
firebase functions:list --project prism-wallpapers --account <email>
firebase functions:log --lines 60 --project prism-wallpapers --account <email>
git checkout -- functions/lib
```

- `make functions-deploy` writes `functions/.env` from Doppler `prd`, builds, then runs `firebase deploy --only functions,firestore:indexes`. The index part is a no-op after step 1.
- To deploy only functions: `firebase deploy --only functions --project prism-wallpapers --account <email> --non-interactive`.
- Do not use `--force`. A forced deploy can delete a function.
- Make sure that `sendWallOfTheDayBuckets` appears in the list and its Cloud Scheduler job exists (Google Cloud console, Cloud Scheduler, region `asia-south1`).
- Wall of the Day reads `premiumCollections` from Remote Config. If the log shows "Could not read premiumCollections from Remote Config", the function uses the app defaults. Give the functions service account read access to Remote Config to fix this.
- No new secret is needed. `GH_TOKEN` and `REVENUECAT_SECRET_KEY` do not change.

### Step 3. Cloudflare worker

What changes in `infra/cloudflare/worker/src/`:

| Change | File |
|---|---|
| Apple association paths add `/share` and `/share*` | `association_files.ts` |
| Share links (`/share`, `/user`, `/setup`, `/refer`, `/l`) show a landing page. It has the wallpaper, title, creator, "Open in Prism", and store buttons by user agent. No instant redirect. | `index.ts` |
| Preview image host allowlist: `raw.githubusercontent.com`, `images.pexels.com`, `w.wallhaven.cc`, `th.wallhaven.cc`, `prismwalls.com`. Other hosts give no image. | `index.ts` |
| The AI daily cap is released when a generation does not succeed and was not billed. New Durable Object op `user_daily_cap_release`. | `ai.ts` |
| The original image is saved before watermarking. If watermarking fails, the call still succeeds. The app retries the watermark on the first read of the public image. | `ai.ts` |

The `AiQuotaCoordinator` class and its migration tag do not change, so no new Durable Object migration is needed. `wrangler.toml` is not changed.

Commands (from `infra/cloudflare/README.md`):

```sh
make cloudflare-worker-check
cd infra/cloudflare/worker && wrangler deploy
curl -i https://prismwalls.com/.well-known/apple-app-site-association
curl -i https://prismwalls.com/apple-app-site-association
curl -i https://prismwalls.com/.well-known/assetlinks.json
```

- Purge the cache for the three association URLs after the deploy.
- Make sure that each association URL gives HTTP 200, JSON, and no redirect. Make sure that the iOS file lists `/share`.
- Open a `https://prismwalls.com/share?...` link on a phone. Make sure that the landing page shows and does not redirect.

### Step 4. Web

What changes in `web/`:

| Change | Detail |
|---|---|
| Page deleted | `web/app/home-screen-setups/page.tsx`. The route and its SEO entry are removed. |
| File added | `web/public/_redirects`. It sends `/home-screen-setups` and `/home-screen-setups/` to `/` with status 301. |
| App Store badge | Hero and footer link to `APP_STORE_URL` (`https://apps.apple.com/app/id6670200846`). SEO data lists Android and iOS. |

Commands (from `web/README.md` and `web/package.json`):

```sh
cd web && npm ci && npm run deploy
curl -I https://prismwalls.com/home-screen-setups
```

- `npm run deploy` runs `next build` and `wrangler deploy`. The build writes `web/out`. Next copies `web/public/_redirects` into `web/out`.
- Make sure that the `curl` call gives a 301 to `/`.
- Worker routes on `prismwalls.com` (for example `/share*`) stay in front of the website. Do not change them.

### Step 5. Client release

Follow `.claude/skills/prism-release/SKILL.md`. In short:

1. Bump `pubspec.yaml`, run `make version-sync` and `make version-guard`.
2. Add the `### vX.Y.Z` section to `CHANGELOG.md`.
3. Ship the bump commit as its own PR. Merge it with a merge commit after the `ci` check passes.
4. Build: `make build-aab DOPPLER_CONFIG=prd` (Android) and `make build-ipa BUILD_NUMBER=<N> DOPPLER_CONFIG=prd` (iOS).
5. Upload to Play and TestFlight. The human picks the track and the rollout fraction.
6. Smoke-test a release build with the `verify-prism` skill.

The client sends `requestId` on every `spendCoins` call. It subscribes to the Wall of the Day bucket topic. It shows the UMP consent form. These need steps 1 and 2 first.

### Console steps

| Step | Where | What to do |
|---|---|---|
| AdMob UMP consent message | AdMob console, Privacy and messaging | Create and publish a GDPR message for the EEA and the UK for app `ca-app-pub-4649644680694757~6175744196`. Make sure that it is published before the client ships. Without it, the app finds no form to show. |
| TTL policy | Firebase console, Firestore, TTL | Make sure that `viewRate.expireAt` shows `Serving` (see step 1). |
| Cloud Scheduler | Google Cloud console, Cloud Scheduler, `asia-south1` | Make sure that the job for `sendWallOfTheDayBuckets` exists and is enabled after step 2. |
| Remote Config access | Google Cloud console, IAM | Only when the log shows the `premiumCollections` warning. Give the functions service account read access to Remote Config. |
| FCM | None | Topics are created when a device subscribes. No console step. |

The client code for consent is `lib/features/ads/data/ad_consent.dart`. It asks for consent before it loads a rewarded ad. If consent is not given, the app skips the ad load.

### What breaks if the order is wrong

| Wrong order | What breaks |
|---|---|
| Client before functions | New builds leave the topic `wall_of_the_day` and join a bucket topic. Nothing sends to the bucket yet, so those users get no Wall of the Day push. `spendCoins` ignores `requestId`, so a retry can charge twice. |
| Functions before the index is READY | Tag search and "More like this" fail with `failed-precondition`. The search code handles this and shows no tag results until the index is ready. |
| TTL policy not on | Rate docs get `expireAt` but nothing deletes them. They pile up until the policy is on. |
| Client before the worker | New iOS installs read an Apple association file without `/share`. Universal links for `/share` do not open the app until the worker is live. |
| Worker before web | No break. The two deploys do not depend on each other. |
| Web before the worker | No break. Users see the old share behavior until the worker deploys. |
| UMP message not published | Users in the EEA and the UK see no consent form. What the ads SDK then allows in those regions is not confirmed. |
| `firebase deploy --force` | Can delete a live index or a function that the file or `index.ts` does not list. |

## Cloud Run CPU budget

Each 2nd gen function is one Cloud Run service. Cloud Run has one CPU quota for each project and region. Its name is "Total CPU allocation" (`run.googleapis.com/cpu_allocation`). The quota is 200 vCPU in `asia-south1` and 200 vCPU in `us-central1`.

### What uses the quota

- Each live instance uses its vCPU. An idle instance also uses its vCPU.
- A deploy starts one new instance for each function that it updates. The old instances of that function can stay live at the same time.
- `maxInstances` does not reserve CPU. It sets how far traffic can scale one revision.

On 2026-11-09, the full 3.26.0 deploy had 200 instances live in `asia-south1` from 14:51 to 14:57 UTC. Each instance had 1 vCPU. During that time, `onWallModerate`, `onCreatorStatsDailyWritten`, and `processCreatorStatsDailyQueueScheduled` could not start their new revisions. On other days, the region had a median of 7 live instances and a 99th percentile of 46.

### The rule

1. `functions/src/common.ts` sets `maxInstances: 1` for every function with `setGlobalOptions`.
2. Set a higher `maxInstances` on a function only when its 30-day peak of active instances needs it, or when it is at its cap and turns work away. A peak that is equal to the cap does not show the refused demand. For a function at its cap, also look for 429 responses in its logs and for events that arrive late.
3. Do not set `maxInstances` lower than the 30-day peak of a user-facing callable. A user-facing callable with `concurrency: 1` (for example `githubPutFile`) needs at least 2 instances.
4. A callable that only an admin can use takes `ADMIN_CALLABLE` from `common.ts`. It sets 1st gen CPU and 1 instance. If a user can call it on any path, it is a user-facing callable.
5. Use `cpu: "gcf_gen1"` only for a light job. A job is light when its p95 run time, multiplied by the CPU ratio, is less than half of its timeout and less than half of its schedule interval. The CPU ratio is 1 divided by the 1st gen vCPU of its memory size: 12 at 128 MiB, 6 at 256 MiB, 3 at 512 MiB, and about 2 at 1024 MiB. The production p95 values come from full CPU, so this is an estimate. Check the logs of the job after the deploy.
6. 1st gen CPU is 0.0833, 0.1666, 0.3333, 0.5833, 1, 2, and 2 vCPU at 128, 256, 512, 1024, 2048, 4096, and 8192 MiB. Below 1 vCPU, do not set `concurrency` above 1. The deploy fails.
7. In each region, the sum of `maxInstances` x vCPU must be at or below `REGION_CPU_BUDGET_VCPU`. This is 80% of the quota (160 vCPU).

The budget limits the CPU that traffic can use. It does not make sure that a deploy fits. During a deploy, old and new revisions are live together.

`functions/src/__tests__/cpuBudget.test.ts` checks rules 1, 6, and 7. `callableCpuPolicy.test.ts` checks rules 3 and 4. The `functions` CI job runs them on each change in `functions/`. The budget test counts a function without `maxInstances` as 100 instances, because Cloud Run uses 100.

If the budget test fails, do one of these:

- Lower a `maxInstances` that is higher than its 30-day peak.
- Move a light job to `cpu: "gcf_gen1"` (rule 5).
- Ask the owner to request a quota increase. After Google grants it, change `REGION_CPU_QUOTA_VCPU` in `common.ts`. The test uses one quota for all regions, so set it to the lowest quota of the regions. If only asia-south1 gets more, `REGION_CPU_QUOTA_VCPU` stays at the us-central1 quota.

### Known limits of the current caps

| Function | Cap | 30-day peak | Effect when traffic is above the cap |
|---|---|---|---|
| `onOwnedWallWritten` | 3, concurrency 1 | 20 | Conversions wait. A new wall shows in feeds only after `originalProtected` is set. |
| `onWallCategorize` | 2, concurrency 1 | 8 | Categories come later. |
| `onWallModerate` | 1, concurrency 1 | 2 | Moderation signals come later in the review queue. |
| Other triggers | 1 or 2 | up to 10 | Events wait. Firestore events that get a 429 are delivered again, for up to 24 hours (Eventarc retention). After 24 hours, Eventarc discards the event. If a backlog lasts that long, raise the cap and run a backfill for the records that were not processed. |

Callables and HTTP functions are different. A request at the cap waits for about 30 seconds and then gets a 429. To set these three triggers back to their peaks, the region needs 24 more vCPU. That needs a quota increase.

### Find the 30-day peak

Use the Cloud Monitoring metric `run.googleapis.com/container/instance_count` with `metric.label.state="active"`. Filter on `resource.label.location`, align to 60 seconds, and sum by `resource.label.service_name`. Take the maximum for each service. Do not count the minutes of a full deploy, because both revisions are live then. The metric is sampled every 60 seconds, so a short burst can be higher than the peak. Before you lower the cap of a callable, also look for 429 responses and for bursts in its request logs. After the change, watch its logs for 429 responses. The service name is the function name in lower case.

### If a deploy fails on the quota

The error is "Quota exceeded for total allowable CPU per project per region". The old revision continues to serve.

1. Search the deploy log for each failed function name.
2. Look at the CPU use in the region of the failed function: the Cloud Monitoring metric `serviceruntime.googleapis.com/quota/rate/net_usage` with `quota_metric="run.googleapis.com/cpu_allocation"` and `resource.label.location` set to that region. Align it with a 60-second sum (`ALIGN_SUM`), not a rate. A rate shows the value divided by 60. Each point is then the allocated mCPU. The "Current usage" column for "Total CPU allocation" on the IAM & Admin > Quotas page shows the same value. Wait until it is well below the current quota of that region (200,000 mCPU, unless Google granted more). Samples can arrive up to 240 seconds late, so use only a sample that is later than the end of the failed deploy. Do not use a fixed wait time.
3. Get the owner's yes. Then deploy only the failed functions: `firebase deploy --only functions:<name1>,functions:<name2> --project prism-wallpapers --account <email> --non-interactive`.

## Fix wave (second round of this release)

The fix wave adds backend changes on top of the steps above. Ship them in this order. Each step needs the human owner's yes.

```text
A indexes  ->  wait READY  ->  B rules  ->  C functions  ->  D worker (flag off)  ->  E client  ->  F flag flip
```

### Step A. Firestore indexes

| Change | Detail |
|---|---|
| New TTL field override | Collection group `wallActionRate`, field `expireAt`. |
| New TTL field override | Collection group `wallpaper_stats_daily`, field `expireAt`. |

No new composite index. Check both TTL policies show `Serving` in the console after the deploy.

### Step B. Firestore rules

`firestore.rules` changes. Every change only loosens a rule or blocks a write that no shipped client makes:

| Change | Detail |
|---|---|
| `walls`, `setups` owner update | Needs the stored `review != true` as well. Owners cannot unpublish an approved wall. |
| `rejectedWalls`, `rejectedSetups` | Owner can delete (`isEmailOwner(resource.data.email)`). Fixes the "permission denied" on delete. |
| `admin_users` admin | Also needs `request.auth.token.email_verified == true`. Confirm the admin signs in with Google or Apple. |
| `usersv2` chains | `isOwner` is checked before `isConfiguredAdmin` (cost only). |
| New matches | `trending/{d}` and `popular/{d}`: public read, no client write. `usernames/{name}`: signed-in read, no client write. |

The rules smoke test (`tool/firestore_rules_smoke.mjs`) has 20 new cases. CI runs it on the emulator. Command: `firebase deploy --only firestore:rules --project prism-wallpapers --account <email> --non-interactive`.

### Step C. Cloud Functions

New exports:

| Function | What it does |
|---|---|
| `recordWallpaperAction` | Callable. Counts download, set and share per wallpaper. Dedupes per user, wall and action for 24 hours. |
| `onFavouriteWritten` | Trigger on `usersv2/{uid}/images/{wallId}`. Keeps `wallpaper_stats.favs`. |
| `computeTrending` | Scheduled every 3 hours. Writes `trending/current` and `popular/current`. |
| `sweepOpenReports` | Scheduled every 2 hours. Re-pings admins once for reports open longer than 12 hours. |
| `claimUsername` | Callable. Username registry in `usernames/{lower}`. Additive. |
| `onUserCreated` | Trigger on `usersv2/{uid}` create. Adds a suffix to a duplicate username. |
| `restoreStreak` | Callable. Restores a broken streak of 7 days or more for 100 coins, once per 30 days. |
| `reconcileSubscriptions` | Scheduled daily at 02:30 UTC. Revokes expired premium. Never grants. Uses `REVENUECAT_SECRET_KEY`. |

Changed exports: `spendCoins` (optional `label`, refunded replay refused, premium bypass only for downloads), `awardCoins` (optional `requestId`, `adsRemaining`, AI refund evidence check against the worker, 24 hour AI window when evidence allows), `syncSubscription` (grace period counts as active, 5 second floor for Free users), `deleteAccount` (scrubs walls, setups, rejected docs, notifications, follower arrays, reports, rate docs, legacy docs; 300 second timeout), `sendWinBackPushes` (skips `marketingPushes == false`), `claimDailyStreak` (writes `coinState.rescue`), `onContentReportCreated` (auto-hold at 3 distinct reporters), `onWallApproved` (also sends to `posts_<uid>`, collapse key), `onFollowCreated` (removes a blocked follow, keeps `nameLower`), `onWallSubmitted` (rewrites `by` and `userPhoto` from the owner doc), `blockUser` (removes both follow directions), `wallOfTheDay` (creator notice, slot from `scheduleTime`), `recordWallpaperView` (daily doc), `categorizeWallpaper` and `githubDeleteFile` (one admin check).

New Firestore fields: `coinState.rescue`, `coinState.rescueLastAt`, ledger `description`, `wallpaper_stats.{downloads, sets, shares, favs, lastEventAt}`, `usersv2.nameLower`, `walls.{heldForReview, heldAt}`, `contentReports.escalatedAt`, `usersv2/{uid}/images.favouritedAt` (client), `usersv2/{uid}/private/session.marketingPushes` (client).

New collections: `wallActionRate`, `wallpaper_stats_daily`, `trending`, `popular`, `usernames`.

Optional env: `AI_WORKER_BASE_URL` (defaults to `https://prismwalls.com`). No new secret.

Make sure the Cloud Scheduler jobs for `computeTrending`, `sweepOpenReports` and `reconcileSubscriptions` exist after the deploy.

### Step D. Cloudflare worker

| Change | Detail |
|---|---|
| `AI_REQUIRE_CHARGE` | New plain var in `wrangler.toml`, ships as `"false"`. With `"true"` every generation needs a `chargeTxId` that matches a completed `aiGeneration` debit. |
| `chargeTxId` | Optional body field on `/api/ai/generations` and `/variations`. Replay with the same id returns the stored image for 24 hours. Paid requests are never tier-downgraded. |
| `GET /api/ai/charges/{txId}` | Refund evidence for `awardCoins`. No auth. |
| Prompt blocklist | Word boundaries. |
| Share pages | OG tags escaped once. `apple-itunes-app` meta. Branded page for a dead short link. |
| `createLink` | 8 KB body cap, flat `campaign` only, Durable Object rate limit. |
| `/api/ai/health` | Budget numbers only with a valid Firebase token. |

The `AiQuotaCoordinator` class gets new ops but no new migration.

### Step E. Client release

The client in this wave calls `restoreStreak` and `recordWallpaperAction`, sends `requestId` to `awardCoins` and `label` and `chargeTxId` on AI spends, subscribes to `posts_<uid>`, writes `marketingPushes` and `favouritedAt`, and reads `trending`, `popular`, `wallpaper_stats` and `past_picks`. Steps A to D must be live first. Old clients keep working after every step.

### Step F. Flip the AI charge flag

Only after the client that sends `chargeTxId` is the minimum supported build. Set `AI_REQUIRE_CHARGE = "true"` in `wrangler.toml` and redeploy the worker. This is an owner decision.

### What breaks if the order is wrong

| Wrong order | What breaks |
|---|---|
| Client before functions | `restoreStreak` and `recordWallpaperAction` return `not-found`. The app hides the result. Rewarded ad `requestId` is ignored, so a retry can credit twice. |
| Client before rules | `trending/current` and `popular/current` reads fail. The Popular tab falls back to `wallpaper_stats`. |
| Flag flip before the client | Old builds get 402 `charge_required` on every AI generation. |
| Functions before the worker | AI refunds fall back to the 10 minute rule. Nothing breaks. |

## Colour search (discovery)

Colour search needs wall colours in Firestore. Ship it in this order. Each step needs the human owner's yes.

| Step | Action |
|---|---|
| 1 | Deploy the index: `firebase deploy --only firestore:indexes --project prism-wallpapers --account <email> --non-interactive`. Wait until the new `walls` index shows `READY`. |
| 2 | Deploy the functions `onWallCategorize` and `categorizeWallpaper`. New walls then get a `colors` field. |
| 3 | Run the backfill for old walls. Dry run first. Then apply. |
| 4 | Release the client. |

The new index is on `walls`: `colors` (array contains), `review` (ascending), `createdAt` (descending), `__name__` (descending). The client colour query uses it: `review == true`, `colors array-contains <id>`, newest first. Without the index the query fails with `failed-precondition`, and the app shows no result for a colour-only search.

What the functions do:

- `functions/src/wallColors.ts` reads the thumbnail (or the full image if there is no thumbnail) over https. The timeout is 15 seconds. The size cap is 15 MB.
- Owners control wall image links, so the fetch is limited. Only `raw.githubusercontent.com` (app uploads) and `prismwalls.com` (Studio assets) are allowed (`ALLOWED_IMAGE_HOSTS`). The link must use https with no user info and no port. The code follows at most 3 redirects by hand and checks each target in the same way. Any other link gives no colours and no request.
- It scales the image to 48 px, maps each pixel to the nearest of the 12 Prism colours (CIE76 distance in Lab), and keeps the colours with at least 12 percent of the pixels. The most dominant colour is always kept. The maximum is 3 colours.
- `onWallCategorize` and `categorizeWallpaper` write `colors` in the same update as `category`. If a wall already has a category, `onWallCategorize` writes only `colors`. If the colour step fails, categorization still works and the wall has no `colors` field.

Backfill for walls that exist now:

```sh
cd functions && npm run build
node lib/scripts/backfillWallColors.js                       # dry run, writes nothing
node lib/scripts/backfillWallColors.js --apply               # writes colors
node lib/scripts/backfillWallColors.js --apply --start-after=<wallId>   # resume
```

Options: `--batch=<n>` (1 to 500, default 100), `--force` (recompute walls that already have `colors`). The script reads reviewed walls in document id order. It logs counts and the last id after each batch. It skips walls that already have `colors`, so a second run is safe. It needs Application Default Credentials for project `prism-wallpapers`. I did not run it with `--apply`.

## Wall requests

The full order is in [wall-requests.md](wall-requests.md#deploy-order).

1. Indexes: 7 `wallRequests` composite indexes and the `votes.uid` collection group index. Wait until they are built.
2. Rules: the `wallRequests`, `votes` and rate doc matches.
3. Functions: run `make functions-env`, then deploy all functions. The list of new and changed functions is in the feature page.
4. Cloudflare worker: the `/requests` routes and the AASA path.
5. Client release.

## Rollback

| Part | How to roll back | Note |
|---|---|---|
| Indexes | Do not roll back. The new index is additive and costs little. | To remove it, delete it in the console. Do not deploy a file that lacks live indexes. |
| TTL | `gcloud firestore fields ttls update expireAt --collection-group=viewRate --disable-ttl --project=prism-wallpapers` | Not run here. Already deleted docs do not come back. |
| Functions | Check out the previous commit for `functions/` and run `make functions-deploy`. | To remove the new job: `firebase functions:delete sendWallOfTheDayBuckets --region asia-south1 --project prism-wallpapers`. Old clients keep the legacy topic. |
| Worker | `cd infra/cloudflare/worker && wrangler rollback`, then purge the three association URLs. | `infra/cloudflare/README.md` says the same. |
| Web | `cd web && wrangler rollback`. | The `_redirects` file goes with the old build. |
| Client | Halt the staged rollout in Play Console. | iOS has no rollback. Ship a fixed build. |

Each rollback command needs the human owner's yes.

## Limits

- I did not run any deploy command or `gcloud` command. I read the commands from the repo and the `prism-release` skill.
- The topic name in code is `wall_of_the_day_utc_<p|m><hh><mm>`, for example `wall_of_the_day_utc_p0530`. The letter `p` or `m` replaces the sign, because FCM topic names cannot hold `+`.
- The bucket job runs every 15 minutes, not every hour. An hourly job would miss the +05:30 and +05:45 offsets.
- Whether `firebase deploy --only firestore:indexes` creates the TTL policy depends on the Firebase CLI version. Check it in the console after the deploy.
- The CLI version, the index build time, and the `wrangler rollback` result need a live account to confirm.
- `docs/features/notifications.md` has the notification behavior and its limits.

## How to test

1. After step 1, run `gcloud firestore indexes composite list --project=prism-wallpapers`. Make sure that the `walls` tags index shows `READY`.
2. After step 2, run `firebase functions:list`. Make sure that `sendWallOfTheDayBuckets` shows in region `asia-south1`.
3. Wait for one 15 minute slot. Run `firebase functions:log --lines 60`. Make sure that there is no error from `sendWallOfTheDayBuckets`.
4. After step 3, open a share link on a phone. Make sure that the landing page shows.
5. After step 4, open `https://prismwalls.com/home-screen-setups`. Make sure that it redirects to `/`.
6. On a test device with the new build, set the device time zone to a known offset. Open the app. Make sure that the push for that offset arrives at 09:00 local.
7. Open the app in a UK or EEA test setup. Make sure that the consent form shows before the first rewarded ad.

Automated tests:

| Part | File or command |
|---|---|
| Indexes and TTL | `functions/src/__tests__/firestoreIndexes.test.ts` |
| Functions | `cd functions && npm ci && npm run build && node --test lib/__tests__/` |
| Worker | `make cloudflare-worker-check` (`infra/cloudflare/worker/test/worker.test.mjs`) |
| Consent | `fvm flutter test --no-pub test/features/ads/ad_consent_test.dart` |
| Web | `cd web && npm run build` |

## Coin economy v2

Spec: `docs/features/coin-economy-v2.md`. Each step needs the human owner's yes. Do the steps in this order. Old clients (no `pricingVersion`) keep legacy prices until `flags.legacyPricingUntil` (default 2027-01-31); after that date everyone pays v2 prices, so move the date or release before it.

1. Indexes: `firebase deploy --only firestore:indexes --project prism-wallpapers`. Wait until the new `usersv2`, `walls` and `boosts` indexes show `READY`. Check that the TTL policy on `questEventRate.expireAt` shows in the console.
2. Rules: `firebase deploy --only firestore:rules --project prism-wallpapers`. `premiumPreviewUnlocks` is server-owned. The new root fields (`xp`, `xpWeek`, `cosmetics`) and `private/economy` are server-only; `economyConfig` is readable by guests.
3. Functions: `make functions-deploy`. Deploy the AI worker with the functions (`infra/cloudflare/worker/src/ai.ts`).
4. Config: `cd functions && npm run economy:config -- --init --apply`. Without `--apply` the command is a dry run. To tune a value later: `npm run economy:config -- --set spend.wallpaperDownload=8 --apply`.
5. Client release. Use the `prism-release` skill.
6. Draw: `npm run economy:config -- --set flags.drawEnabled=true --apply`, only after the official rules text exists and the store review is done (Apple 5.3.2, Google Play contests policy). The draw ships off.

How to test: run `npm run economy:config` and check that the printed JSON has `"version": 2`. Run `make rules-test` before step 2.

## Weekly Drops redesign

Spec: `docs/features/weekly-drops.md`. Each step needs the human owner's yes.

1. Functions: `make functions-deploy`. This adds the hourly `sendDropPushes` job and the `collectors` count in `unlockDrop`. No index, rules or config change.
2. Client release. Use the `prism-release` skill. Only clients with this release subscribe to the `drops` topic, so older clients get the inbox entry but no push.

What breaks if the order is wrong: nothing. A new client on old functions shows no collector count and gets no Drop push.

## Depth Effect

Spec: `docs/features/depth-effect.md`. Each step needs the human owner's yes. Do the steps in this order.

1. Secret: put the fal key as `FAL_API_KEY` in Doppler `prd`. Then run `make functions-secrets-sync`. `onWallCategorize` and `processStudioCandidate` list `FAL_API_KEY`, so a functions deploy fails without it.
2. Rules and indexes: `firebase deploy --only firestore:rules,firestore:indexes --project prism-wallpapers`. The rules keep `walls.depth` server and admin owned. Wait until the new `walls` index (`review`, `depth.tier`, `createdAt`) shows `READY`.
3. Functions: `make functions-deploy`. This ships the depth check in `onWallCategorize` and the Studio Depth Effect series.
4. Calibration sample: `cd functions && npm run build && FAL_API_KEY=<key> node lib/scripts/backfillWallDepth.js --limit=50`. It is a dry run, but it calls Vision and fal, so it costs money. Read the printed tiers.
5. Device check: set 3 `auto` walls and 3 `menu` walls from the sample on an iPhone. Make sure that iOS puts the subject in front of the clock by itself for `auto`, and from ••• then **Depth Effect** for `menu`.
6. Backfill: `FAL_API_KEY=<key> node lib/scripts/backfillWallDepth.js --apply`. Resume with `--start-after=<wallId>` from the last logged id.

How to test: after step 3, upload a wall with a person under the clock area. Make sure that its doc gets a `depth` field. Run `firebase functions:log --lines 60` and look for `wallDepth:` warnings.

## Remix

Spec: `docs/features/remix.md`. Each step needs the human owner's yes. Do the steps in this order. Finish all of them before the store build that writes `remixOf`.

1. Rules: `firebase deploy --only firestore:rules --project prism-wallpapers`. The rules refuse client writes of `walls.remixCount` and owner changes of `walls.remixOf`.
2. Indexes: `firebase deploy --only firestore:indexes --project prism-wallpapers`. New `walls` index: `remixOf` (ascending), `review` (ascending), `createdAt` (descending). Wait until it shows `READY`.
3. Functions: `make functions-deploy`. New: `onWallRemixWritten`. Changed: `onWallSubmitted`, which removes an invalid `remixOf`.
4. Client release that writes `remixOf`.

## Editors' Choice and wall credits

Spec: `docs/features/editors-choice.md` and `docs/features/wall-credits.md`. Each step needs the human owner's yes where marked. Do the steps in this order.

1. Rules: `firebase deploy --only firestore:rules --project prism-wallpapers`. The rules refuse client writes of `walls.editorsChoiceAt`, `walls.editorsChoiceBy` and `walls.byStudio`.
2. Indexes: `firebase deploy --only firestore:indexes --project prism-wallpapers`. New `walls` index: `review` (ascending), `editorsChoiceAt` (descending). Wait until it shows `READY`.
3. Functions: `setEditorsChoice`, `onWallApproved` and `projectUserProfile`.
4. Backfill of `walls.byStudio`: run the dry run first with `cd functions && npm run build && node lib/scripts/backfillWallStudio.js`. Run `--apply` only with the owner's OK. The script needs Application Default Credentials for project `prism-wallpapers`.
5. Client release.
