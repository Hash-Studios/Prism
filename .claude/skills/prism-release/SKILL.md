---
name: prism-release
description: Ship a Prism release. Covers Cloud Functions, Firestore rules and indexes, data migrations, version bump, signed Android and iOS builds, Play and TestFlight uploads, Sentry symbols, smoke test, and the approved Telegram announcement. Use when the user asks to release Prism, ship or cut a build, push to Play or TestFlight, deploy Prism functions, run a Prism migration, or bump the version.
---

# Prism Release

Prism (Flutter, `com.hash.prism`) ships in this order: **backend first, then client, then store rollout**. Old
client builds still write coins/premium/subscription state directly to Firestore, so tightening
Firestore rules or removing an old code path always waits for the human's go-ahead on timing.

This skill is a checklist of verified commands, not one automated script. Almost every consequential
step (a deploy, a store upload, a secret, a migration `--apply`, a rollout percentage, pushing the
version bump) needs the human to say go at that exact step. See "Human-only steps". Never batch
several of them into one silent approval.

## Identifiers

- Firebase/GCP project `prism-wallpapers` (`.firebaserc`). The account that owns Prism is `akshaymaurya3006@gmail.com`.
- iOS team `X2955Z4CKQ` (automatic signing). App Store Connect app id `6670200846`. TestFlight group `Prism Alpha`.
- Doppler project `prism`, configs `dev`, `dev_personal`, `prd`. Release builds use `prd`.
- Fastlane has one Play lane, `beta`, and it targets the `beta` track, **not** `internal`.
- Shorebird: CLI pin in `tool/shorebird_ota.py`, secrets in Doppler `prd` (`SHOREBIRD_TOKEN`, `SHOREBIRD_PATCH_PRIVATE_KEY`, `SHOREBIRD_PATCH_PUBLIC_KEY`). A release record is the annotated tag `shorebird/<platform>/<version>+<build>`. Policy: `docs/development/ota.md`.

## Preconditions

Run from the repo root. Print a one-line verdict (which passed, which need the human) before moving on. Stop on
any failure except signing and Play keys, which the human resolves inline.

1. **Firebase CLI sees the project.** `firebase projects:list` must list `prism-wallpapers`. If not:
   `firebase login:add`, then `firebase login:use <email>`. Or pass `--account <email>` on every call (Make
   targets take `FIREBASE_ACCOUNT=<email>`). Do not guess a project id and deploy blind.
2. **Doppler config is complete.** `make doppler-check DOPPLER_CONFIG=prd` (every build target runs it). On a
   missing key, stop and tell the human. Do not add keys to Doppler yourself, and never fall back to `dev` for a
   release build: it ships dev Firebase and RevenueCat config to real users. List names only, never values:
   `doppler secrets --project prism --config prd --only-names`.
3. **Release worktree has the gitignored files.** Build from a fresh worktree on the release branch. The human
   keeps the private files in the **main checkout** (`/Users/codenameakshay/Development/codenameakshay/Prism`).
   Copy them in. Never commit them, never print `key.properties` (keystore passwords):
   ```sh
   M=/Users/codenameakshay/Development/codenameakshay/Prism
   cp "$M/android/app/google-services.json"     android/app/
   cp "$M/android/key.jks" "$M/android/key.properties" android/
   # Gradle resolves storeFile from android/app/. The human's copy may point at an old path.
   sed -i '' 's|^storeFile=.*$|storeFile=../key.jks|' android/key.properties
   grep '^storeFile' android/key.properties     # read only this line, never the passwords
   git status --short --ignored android/key.jks android/key.properties   # must show "!!"
   ```
   If the key files are not in the main checkout, ask the human. Fallback: the human decrypts
   `android/android_keys.zip.gpg` (gpg asks for the passphrase; never ask for it in chat). Never generate a new
   keystore: Play rejects updates signed with a different key.
   Release targets derive `lib/firebase_options.dart` from validated native config, reject Firebase skip flags,
   and fail before building on missing or mismatched config. Local debug stubs are not release inputs. iOS needs
   a real owner-supplied `GoogleService-Info.plist` locally, or the GitHub secret `IOS_GOOGLE_SERVICE_INFO_PLIST`
   (raw XML) in TestFlight. Both were confirmed absent: do not invent values, provision one, or bypass this
   (`docs/development/doppler.md`). Do not run the TestFlight workflow to get around it.
4. **Play access.** Preferred `gplay status --package com.hash.prism` (`tracks` must be `ok: true`; `vitals`
   may fail). Fallback: fastlane with `android/google-play-console.json` (gitignored). Else the human uploads the
   `.aab` in Play Console.
5. **`asc` sees Prism.** `asc doctor` does not prove the team. `asc apps list` must show `com.hash.prism`. If not,
   stop: the human adds an API key for team `X2955Z4CKQ` (`asc auth login`), or the build goes through
   `.github/workflows/testflight.yml`, which has its own secrets.
6. **Version guard.** `make version-guard` (`make version-sync` fixes a mismatch).

## Flags

- *(none)*: full release. Preflight, backend, migrations (dry run unless approved), bump, notes and Telegram
  draft, builds, smoke test before store uploads, approved uploads. Telegram only after confirmed public
  availability and approval. Store submission, Play promotion and rules tightening are never automatic.
- `--backend-only`: functions plus Firestore indexes/rules. No bump, no builds.
- `--android-only` / `--ios-only`: bump (unless `--skip-bump`), build, upload. No backend, no other platform.
- `--skip-bump`: reuse the current build number (rebuild or retry).
- `--dry-run-migrations`: dry runs only (also the default for a full release).

## Flow

### 1. Read the current version

```sh
grep -E '^version: ' pubspec.yaml
```

Format `X.Y.Z+N`. `N` is `versionCode` on Android and `CFBundleVersion` on iOS. Both stores need `N` to
increase on every upload. Nothing automated checks `N` against the stores, so cross-check first:

```sh
asc builds next-build-number --app 6670200846 --version <VERSION> --platform IOS
gplay tracks list --package com.hash.prism
```

If ASC, Play and `pubspec.yaml` disagree, **stop and ask the human** which number to use. Never pick silently.

### 2. Bump and sync

Edit `version:` in `pubspec.yaml` to `X.Y.Z+N+1` (or the confirmed number), then `make version-sync` and
`make version-guard` (must exit 0). Never hand-edit `lib/core/constants/app_constants.dart`.

**In-app changelog.** The What's new popup fetches `CHANGELOG.md` from `master` at runtime. Add a `### vX.Y.Z`
section at the top in the same commit, or the popup shows the new version badge over old notes. Write 5 to 8
short user-facing lines in the style of earlier sections; end with "Security and stability fixes". The website
`/changelog` reads the same file; a merge that changes it runs `.github/workflows/deploy_web.yml`.

**Bump onto `master`.** A direct push to `master` is refused (ruleset needs `ci`, rebase merges are off). After
the human says go, ship the bump commit (pubspec, `app_constants.dart`, `CHANGELOG.md`) as its own small PR and
merge it with a **merge commit**, so the build, the Sentry release and the tag point at the same SHA:
```sh
git push -u origin HEAD:akshay/release-<VERSION>
gh pr create --repo Hash-Studios/Prism --base master --head akshay/release-<VERSION> \
  --title "chore(release): <VERSION>+<N>" --body "<what ships, backend state>"
gh pr checks <pr> --repo Hash-Studios/Prism          # wait for "ci" pass
gh pr merge <pr> --repo Hash-Studios/Prism --merge --delete-branch
git fetch origin && git diff --stat HEAD origin/master   # must be empty: master matches the build
```
Builds can start from the bump commit while `ci` runs.

### 3. Functions secrets and env (Doppler `prd` is the source)

Do this before step 4: a deploy fails when a function binds a secret that is not in Firebase yet.
`FUNCTIONS_SECRETS` in the `Makefile` is the list. It must contain every `defineSecret("...")` name in
`functions/src` (add new names in the same PR). Compare:
```sh
doppler secrets --project prism --config prd --only-names
firebase functions:secrets:get <NAME> --project prism-wallpapers --account <email>   # once per name
```
The human sets or rotates a secret in Doppler only (the command prompts, so the value stays out of shell history):
```sh
doppler secrets set <NAME> --project prism --config prd
```
- `GH_TOKEN`: fine-grained token owned by `codenameakshay2`, only `prism-walls` and `prism-setups`, Contents
  read/write. Never the old classic token that shipped in the app.
- `REVENUECAT_SECRET_KEY`: RevenueCat, Project settings, API keys, new secret key, **API version V1**
  (`sk_...`). `syncSubscription` calls the v1 API.
- `REVENUECAT_WEBHOOK_AUTH`, `REVENUECAT_WEBHOOK_SIGNING_SECRET`: the `revenueCatWebhook` Authorization header
  value and the webhook signing secret, both set in the RevenueCat webhook settings.
- `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`: Studio posts, also used for an approved release announcement. Never
  print them or put them in argv or logs.
- R2 routing names (`R2_ACCOUNT_ID`, `R2_PRIVATE_BUCKET`, `R2_PREVIEW_BUCKET`, `R2_PREVIEW_BASE_URL`) are plain
  env vars, set in Doppler `prd` too: `make functions-env` ships them, and a function with partial R2 config
  fails closed.

After the human's go, pipe them into Firebase (values never printed), then check each is ENABLED:
```sh
make functions-secrets-sync FIREBASE_ACCOUNT=<email>
make functions-secrets-sync FIREBASE_ACCOUNT=<email> FUNCTIONS_SECRETS="<NAME> <NAME>"   # only these names
firebase functions:secrets:get <NAME> --project prism-wallpapers --account <email>
```
It stops at the first name with no value in Doppler `prd`: fix Doppler, run again. Plain env settings go into
the gitignored `functions/.env` via `make functions-env` (`make functions-deploy` runs it). For a production
release, pass `COIN_PACKS_ALLOW_SANDBOX=false` explicitly. GNU Make treats assignments inherited through
`MAKEFLAGS` as command-line overrides too.

### 4. Backend: rules, then indexes, then functions

Deploy backend **before** any client build that calls a new or changed callable. Order:
1. Secrets (step 3).
2. Firestore rules, **only** if new functions or client code need them and the change does not refuse a write
   that shipped clients make. Rules that refuse such writes wait for step 6.
3. Indexes, so new queries work when the functions go live.
4. Functions.

Before asking for the go, show the human the exact diff against production:
```sh
make deploy-drift                       # read only: master vs production, deploy plan
git diff <last release tag> -- firestore.rules      # empty: skip the rules deploy
cd functions && npm ci && npm run build && node --test 'lib/__tests__/*.test.js' && cd ..
```
List the rules that change, the functions to create, update and delete, and the indexes to add. Firestore adds
`__name__` to live indexes itself, so compare without it. `firestore.indexes.json` must list every live index: a
forced deploy deletes indexes missing from the file.

Read each rules change. A change that only adds access (a new collection, a field only the server writes) can go
now. A change that refuses an old-client write goes to step 6. Run `make rules-test`, then (human approval):
```sh
firebase deploy --only firestore:rules --project prism-wallpapers --account <email> --non-interactive
```
Then indexes and functions (human approval):
```sh
firebase deploy --only firestore:indexes --project prism-wallpapers --account <email> --non-interactive
make functions-deploy FIREBASE_ACCOUNT=<email> COIN_PACKS_ALLOW_SANDBOX=false
```
A new index can take minutes to build. Check `firebase firestore:indexes` shows it before the functions that
query it take traffic. `make functions-deploy` does not deploy `firestore:rules`, on purpose (step 6).

Always `--non-interactive` on a hand-run `firebase deploy`, and never `--force`, so a deploy cannot delete a
function or an index. One exception: a function that changed region. `make deploy-drift` shows the old copy as `live only`
with the reason `master runs it in <region>`, also when the new copy is already live (a half-done move). Follow "Move a function to another region" in
`docs/features/backend-deploy.md` until that row is gone, before `make functions-deploy`. After: `firebase functions:list` shows every export, `firebase functions:log --lines 60`
shows no new errors.

### 5. Data migrations (dry run, then human-approved apply)

Scripts use Admin credentials from gcloud. The human logs in once: `gcloud auth application-default login`
(as the account that owns Prism). Every run needs `GOOGLE_CLOUD_PROJECT=prism-wallpapers`. At each release, dry
run only these repair scripts: `backfillCreatorUids`, `backfillPublishedAt`, `backfillSmartWallKeys`,
`backfillWallAuthors`, `backfillWallCategories`, `backfillWallCollections` and `backfillWallSearchTerms`. Also run each
migration that a PR in this release adds or changes, and one that `make deploy-drift` shows as changed after `done`. Run any other script from that plan only when the
owner asks: some are operator commands, some run for over an hour, and `backfillWallDepth` pays fal even in a dry
run. Ask the owner first for a paid or long script even when it changed. Never copy the list from an earlier release. Run one last dry run of `qualifyFavouriteKeys` after
`obsoleteVersion` passes `3.25.0` and the rules without the raw-ID fallback in `validFavourite` are live, not only
merged. The npm names are in `functions/package.json`; without one, use
`npm run build && node lib/scripts/<name>.js`. `backfillSmartWallKeys` also needs the public preview URL in the shell,
from the `functions/.env` that `make functions-env` wrote (run it in `functions/`):
`export R2_PREVIEW_BASE_URL="$(sed -n 's/^R2_PREVIEW_BASE_URL=//p' .env | tr -d "\"'")"`.
```sh
cd functions
GOOGLE_CLOUD_PROJECT=prism-wallpapers npm run migrate:<name>      # dry run: "scanned=N changed=M applied=false"
```
Read the dry-run output. Re-run with `-- --apply` only after the human approves that migration. Never chain dry
run and apply in one unattended step. The script name is the same for both, only `-- --apply` differs (`--apply` alone
after a direct `node` command).

Before any `--apply`, check which functions fire on the written collection (for example `onFollowCreated` fires
on every `usersv2` update) and confirm they do nothing harmful, such as sending a push. After the apply, re-run
the dry run and expect `changed=0`.

### 6. Rules that refuse old-client writes: only when the human says the timing is right

Older store builds may still write `coins`, `premium` and `coinState` directly. Deploying a rules change that
blocks those writes is safe only once most users run a build that goes through `awardCoins`, `spendCoins` and
`syncSubscription`. **Never deploy such a change as part of a routine release.** Raise it as a separate step and
let the human pick the timing, then `firebase deploy --only firestore:rules`. If it was deployed too early
(downloads or coin spends fail for some users), revert: check out the previous rules and deploy them again.

### 7. Android: build the aab

```sh
make release-android DOPPLER_CONFIG=prd
```
Shorebird store build (`make ensure-shorebird` checks the pinned CLI), obfuscated, dart-defines from Doppler
`prd`. It uploads the release to Shorebird Cloud, uploads Sentry symbols (`SENTRY_UPLOAD` defaults to `true`), and
pushes the release record tag. `make build-aab` is the same build without Shorebird: its users never get patches.

On `Keystore file not found` or `Failed to read key`, stop and ask the human. Never regenerate the keystore.

Output: `build/app/outputs/bundle/release/app-release.aab`. Record its size with `ls -lh`.

### 7b. Release notes (one source for Play and the App Store)

```sh
git log v<LAST_VERSION>..HEAD --no-merges --pretty=format:"- %s" \
  | grep -vE "^- (chore|style|test|ci|build|docs|refactor)"
```
Do not paste the list. Write **one** polished note:
- 80 to 140 words. Calm, premium, restrained. No emojis, no exclamation marks, no em dashes.
- Open with an observation about the release (craft, trust, momentum), not "What's new".
- Group changes into user-facing themes. Fold small fixes into one phrase.
- End with a short closing line, for example "Quietly, a lot better."
- British spelling: the Play listing default is **en-GB** (also de-DE, es-ES, fr-FR).
- Leave out platform-only changes of the other store (no "Save to Photos" on Play).

**Play version:** at most **500 characters** (Play rejects the whole edit above that). Rewrite to fit, never cut
mid-sentence. Measure: `printf '%s' "$(cat notes-play.txt)" | wc -m`. Pass locale-tagged JSON: a bare
`--release-notes` string is filed under en-US, which no one sees on an en-GB listing:
```sh
python3 -c 'import json,sys; print(json.dumps([{"language":"en-GB","text":open(sys.argv[1]).read().strip()}]))' notes-play.txt > notes.json
```
Show the human both versions before any upload. The full note goes to TestFlight What to Test and the App Store
"What's New" (4000 characters max).
**Never mention patches, over-the-air updates, code push or Shorebird** in any note, listing, `CHANGELOG.md`,
website or announcement: store review can reject the build for it.

Also draft separate Telegram copy from the same diff. Keep it pending until public availability and store links
are confirmed. See [references/telegram-release.md](references/telegram-release.md).

### 8. Android: upload (human decides the track and the rollout)

Preferred `gplay` (has Release manager access to `com.hash.prism`):
```sh
gplay status --package com.hash.prism
gplay release --package com.hash.prism --track internal \
  --bundle build/app/outputs/bundle/release/app-release.aab \
  --release-notes @notes.json --wait
```
Default to `internal` first. Promote later with `gplay promote`; use `--rollout 0.1` (a fraction) for a staged
production rollout. Fallbacks: `cd android && bundle exec fastlane beta` (needs
`android/google-play-console.json`, goes straight to `beta`), or the human uploads in Play Console.
The **track and rollout fraction are the human's decision.** Never pick them yourself.

### 9. iOS: build the ipa

```sh
make release-ios BUILD_NUMBER=<N> DOPPLER_CONFIG=prd
```
Shorebird store build, obfuscated, uploads Sentry symbols, pushes the release record tag. The TestFlight
workflow builds the same way. The IPA name is not fixed: `ls build/ios/ipa/*.ipa` (CI expects `Prism.ipa`).

**If the archive fails with `No Accounts` or `doesn't include signing certificate`** (no Apple ID in Xcode on
this Mac), archive unsigned and export with the script, which signs with the `prism` App Store Connect API key
(`~/.asc/keys/AuthKey_B3QRNA5QHB.p8`):
```sh
make release-ios BUILD_NUMBER=<N> DOPPLER_CONFIG=prd IOS_BUILD_ARGS="--no-codesign"
tool/ios_export_ipa.sh build/ios/archive/Runner.xcarchive build/ios/ipa
```
Never run `xcodebuild -exportArchive` on an unsigned archive yourself: the export takes entitlements from the
archived signatures, so the IPA loses push, Sign in with Apple, universal links and the App Group. iOS builds 360
to 369 shipped like that and Share to Prism failed on every phone. The script signs each bundle with
`ios/<Target>/<Target>.entitlements`, writes its own `ExportOptions.plist` (the repo has none), and fails when a
bundle lacks a source entitlement. A "profile doesn't support the group" error means that App ID has App Groups
on but no group selected: select `group.com.hash.prism` in the Developer website (Identifiers). The App Store
Connect API cannot do that step.

Run builds from a script file and never echo the dart-defines.

### 10. iOS: upload to TestFlight and App Store Connect

Prefer the installed skills: `asc-release-flow` (stage, upload, submit), `asc-testflight-orchestration`,
`asc-whats-new-writer`, `asc-xcode-build`, `asc-submission-health` (stuck review).

Plain upload, as `.github/workflows/testflight.yml` does:
```sh
asc publish testflight --app 6670200846 --ipa build/ios/ipa/<name>.ipa --group "Prism Alpha" --wait
```
Add `--test-notes "<text>" --locale en-US` for What to Test.

**Marketing URL.** AdMob verifies the iOS app by reading app-ads.txt from the App Store Marketing URL ("Developer
Website"). It must be `https://prismwalls.com`, which `metadata/app-store/version/*/` also holds. Apple accepts the
edit only on a version in Prepare for Submission, never on a live one. After the new App Store version exists, set
it on every locale and read it back (use `--profile prism` when the default `asc` profile cannot see the app):
```sh
asc versions list --app 6670200846 --platform IOS
asc apps info edit --app 6670200846 --version-id <VERSION_ID> \
  --locales "de-DE,en-GB,en-US,es-ES,es-MX,hi,id,pt-BR,pt-PT" --marketing-url "https://prismwalls.com"
```
When that version is live, open AdMob > Apps > Prism (iOS) > app-ads.txt and press "Check for updates".

App Store submission is a separate human-approved step: get explicit confirmation before `--submit`. App Review
needs in-app account deletion (`lib/core/account/delete_account_service.dart`) and Sign in with Apple
(`lib/auth/apple_auth.dart`, entitlement in `ios/Runner/Runner.entitlements`).

### 10b. Over-the-air patches (after a Shorebird store release is live)

A Dart-only fix for a live Shorebird release ships as a patch, not a store build. Follow
`docs/development/ota.md`. Patches ship silently: never mention them anywhere public (see 7b).
```sh
make patch PLATFORM=android RELEASE_VERSION=<VERSION>+<N> DOPPLER_CONFIG=prd     # staging track; stable is refused
make patch-list RELEASE_VERSION=<VERSION>+<N> DOPPLER_CONFIG=prd
make patch-promote RELEASE_VERSION=<VERSION>+<N> PATCH_NUMBER=1 DOPPLER_CONFIG=prd   # stable: every user
make patch-rollback RELEASE_VERSION=<VERSION>+<N> PATCH_NUMBER=1 DOPPLER_CONFIG=prd
```
CI: the "Shorebird Patch" workflow. A patch refuses a different build config or dart-defines than the release
record, and any change under native, plugin, asset or lock paths since the release. Storage code needs
`ALLOW_STORAGE_CHANGES=1` and a rollback check (see the data-migration warning in the doc).

### 11. Proof before either store upload

Install the release build on the device the host gives you and smoke-test before step 8 or 10 ships anything:
sign in, download a wallpaper (coin spend and refund path), watch a rewarded ad, upload a wallpaper, restore
purchases, receive a notification, delete a throwaway account. Use the `verify-prism` skill if available, else do
it by hand and say so in the summary.

Record the run id and paths of feature screenshots that show released changes (reuse reviewed originals from
`.claude/skills/verify-prism/artifacts/<run_id>/`). Record platform, version/build, commit SHA, feature and source
path for each. Review each at full size for private data. Keep the original and save any crop or resize as a
separate publish copy. Missing screenshots block the Telegram post, not the store workflow.

### 11b. Tag and GitHub release (after the store uploads)

Tag the bump commit, then publish a GitHub release. Do this before the next build overwrites `app-release.aab`:
```sh
git tag -a 'v<VERSION>+<N>' <bump-sha> -m 'Prism <VERSION> (<N>)'
git push origin 'refs/tags/v<VERSION>+<N>'
gh release create 'v<VERSION>+<N>' --repo Hash-Studios/Prism --title 'v<VERSION>+<N>' \
  --generate-notes --notes-start-tag '<previous release tag>' --latest \
  build/app/outputs/bundle/release/app-release.aab
```
Before attaching, `bundletool dump manifest --bundle=<aab> --xpath=/manifest/@android:versionCode` must print
`<N>`. The repo is public, so the release reaches an audience: get the human's yes first.

### 11b-2. Public APK (after the GitHub release exists)

While `APK_DOWNLOAD_AVAILABLE` in `web/lib/site-config.ts` is false, stop after the dry run. The one exception is an
APK that passed the phone check in `docs/features/public-apk.md`, "Licence check": the owner attaches it, and turns the
constant on after that.

Attach the Play-signed universal APK plus its SHA-256 file. Users without Play install it from
`https://prismwalls.com/download`. Policy and signing rules: `docs/features/public-apk.md`. Dry run first (it
checks the signature and version code, attaches nothing):
```sh
make public-apk TAG='v<VERSION>+<N>' DRY_RUN=1
make public-apk TAG='v<VERSION>+<N>'          # human-only: attaches to the public release
```
Wait until Play has processed the bundle. If Play has no universal APK yet, the script stops: run it later. If
there are no Play credentials, download the signed universal APK in Play Console (App bundle explorer, the
version, Downloads) and pass `PUBLIC_APK_ARGS='--apk <path>'`; the same signature check runs.

### 11c. Telegram release announcement (after public store availability)

Skip for `--backend-only` unless the human asks. A Play upload, App Store Connect upload or TestFlight
availability is not public availability. Wait until the store listing offers the version, and verify version and
platform in each listing. Source links from `lib/core/constants/app_constants.dart` and verify each opens the
correct Prism listing; do not copy website links unchecked.

Show channel, copy, image order, platform availability, links and image provenance. Post only after explicit
approval of that exact announcement. Approval of the release or a draft is not posting approval. Never invoke the
Studio approval hook or alter its daily claim records. Procedure:
[references/telegram-release.md](references/telegram-release.md).

### 12. Summary

Report only what actually ran: version and build; backend deployed or skipped; migrations (dry run counts or
applied); secrets synced; rules deployed or not touched; aab path and size; Android upload track or "left to
human"; ipa path; TestFlight; App Store ("not submitted, human decides"); Sentry symbols; smoke test (or "not
run, do this before shipping"); Telegram (message ids and image sources, or "draft only"); bump commit SHA and PR;
GitHub release; public APK (attached, dry run only, or not attached).

## Human-only steps (stop and get an explicit yes at the concrete step, not once up front)

- `firebase deploy` (functions, indexes, or rules), any `firebase functions:secrets:set`
- A migration with `-- --apply`
- `bundle exec fastlane beta`, any Play Console upload, the track and rollout percentage
- `asc publish testflight`, App Store submission
- Decrypting `android/android_keys.zip.gpg` (passphrase stays with the human)
- Pushing the version-bump commit and merging its PR to `master`
- Pushing the release tag and `gh release create`
- `make public-apk` without `DRY_RUN`
- `make release-android` / `make release-ios` (upload a Shorebird release and push its record tag)
- `make patch`, the "Shorebird Patch" workflow, `make patch-promote` (stable reaches every user), `make patch-rollback`
- Posting a Telegram announcement (approval must cover the exact copy, images and channel)

## Known gaps (dated claims, verify before relying on them)

- The local `asc` key belongs to another team and cannot see Prism. Use a key from team `X2955Z4CKQ`, or the
  `testflight.yml` workflow.
- The old classic `GH_TOKEN` still works and ships in store builds up to 3.0.8. Revoke it after a release that
  forces old versions to update.
- Rules that refuse direct client writes to coins and premium may be in the repo but not deployed. The human
  picks the timing (step 6).

Error modes: `references/troubleshooting.md`.
