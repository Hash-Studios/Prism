# Weekly challenge local QA

This mode boots the real application, providers, router and challenge repositories against a disposable `demo-prism` backend. It needs an explicitly enabled mobile debug build. Profile and release builds, web, `SKIP_FIREBASE_INIT`, an unknown identity, or a missing fixture certificate fail before startup. No production configuration, credentials, uploads, deploys or dependency installation belongs in this recipe.

All entries are administratively seeded. Local readiness checks do not prove R2 delivery or authenticated upload admission. AI and upload screens stay real, but this runtime has no generation, storage or economy callable, so proof stops at the composer.

## Local preparation

Use installed dependencies only. Functions target Node 24. The helper accepts installed Node 24 or newer. A different local major does not prove production runtime parity.

```sh
npm --prefix functions run build
node --test tool/weekly_challenge_qa/*.test.cjs
node tool/weekly_challenge_qa.cjs preflight
node tool/weekly_challenge_qa.cjs prepare
```

- Preflight rejects Firebase and Google credentials in the environment, occupied ports, missing prerequisites and real native Firebase config. It starts no emulator. Preparation refuses an existing runtime directory.
- The default root is `/tmp/prism-weekly-qa`. Commands accept only `--root <directory>` and `--project demo-prism`. Use `--root /tmp/prism-weekly-qa-RUN` for a separate run, and pass the same root to each command of that run. Never reuse a peer's runtime or reset its emulator.
- Ports (127.0.0.1): Auth 19371, Firestore 19372, Functions 19373, hub 19374, fixture HTTPS 19375, logging 19376, Firestore websocket 19377, Eventarc and task 19378 and 19379. Abort if Firebase selects a fallback service port.
- Firebase CLI 15.34.1 can warn that the wrapper has no declared firebase-admin dependency. Check successful function initialization and real callable assertions, not the ready banner.
- The zero-egress policy is not a measured device sandbox.

Run in separate foreground terminals:

```sh
node tool/weekly_challenge_qa.cjs serve
node tool/weekly_challenge_qa.cjs emulators
```

## Backend proof

Run sequentially after both services are ready:

```sh
node tool/weekly_challenge_qa.cjs seed
node tool/weekly_challenge_qa.cjs assert
node tool/weekly_challenge_qa.cjs probe-admission
node tool/weekly_challenge_qa.cjs publish-wotd
node tool/weekly_challenge_qa.cjs close
node tool/weekly_challenge_qa.cjs publish-wotd
node tool/weekly_challenge_qa.cjs assert
```

- Seed refuses existing challenge data. Users are `qa-viewer`, `qa-creator-a`, `qa-creator-b` (`<uid>@example.test`, public disposable password `local-demo-only-password`). `challengeIo.ready` and `premium` are the only replaced backend seams.
- Avoid concurrent assertions or UI votes. The real rate ledger stays active.
- `probe-admission` waits up to 30 seconds for the auth-context event and saves `admission-probe.json`. The known emulator emits `fake-auth-id@gmail.com`, not the signed-in UID. Rejection, removal of challengeId and no entry are the expected evidence of this blocker. Never seed that fake identity, remap it, or inject a successful principal. It is not an image-byte upload test.
- `publish-wotd` can use a future reservation date. The device clock is unchanged.
- Keep logs, `manifest.json`, `state.json` and all evidence files. Stop only the processes this run started.

## Android build and device proof

```sh
node tool/weekly_challenge_qa.cjs build-apk
```

- It swaps in the synthetic Android config and QA debug manifest, builds an x64 debug APK with two Gradle workers, and restores the originals. It refuses a real native config. SIGKILL, process loss or machine loss can prevent cleanup. Inspect every reported path before another build. Do not run a competing build in this checkout meanwhile.
- The artifact is `build/app/outputs/flutter-apk/app-debug.apk`. The generated defines select viewer. Edit only the generated local identity define to `creator` or `guest` (or `admin`) for a separate build. Do not use the verification helper's `--build`, which substitutes a skip-Firebase build.
- Before any device operation, read `verify-prism`, run its read-only doctor and acquire its lock. The only Android device allowed is `emulator-5580`, AVD `Prism_QA_API36`. A peer's live or unconfirmed lock blocks device work. Do not clear or take over it, or act on another emulator.
- Reverse ports 19371, 19372, 19373 and 19375 with `adb -s emulator-5580 reverse`. SDK automatic Android host mapping is disabled. Read actual IDs from `state.json`. Deep links: `prism://challenges/<active>` and `<history>`.
- Upload and AI are composer-only. Send nothing externally from the share sheet. Remove only this run's reverses. Never publish screenshots from this helper.

## iOS and remaining gates

Linux cannot build or run the iOS simulator. On an authorized Mac, use the prepared synthetic plist and explicitly select `native/Info-LocalQA.plist` when building Debug with Xcode. Ordinary Info.plist is not enough because native SDK initialization precedes Dart. The generated plist integration is unverified.

Not proven: full upload admission, AI Generate and result, coins, R2 readiness, native purchases and push, large pagination, production scheduler. The dark upload composer is unverified after a picker ANR. Historical Android evidence in `/tmp/prism-weekly-qa` predates local head `bf1740e2b`. Use `android-evidence/evidence-index.json` to exclude transitional captures. Hosted CI, merge, deploy and live behavior remain separate gates.

## Editors' Choice and Pro badge

Serves the Editors' Choice callable (not deployed, local proof only) and the Pro badge projection on the same backend. Use one `--root` for the run.

```sh
npm --prefix functions run build
node tool/weekly_challenge_qa.cjs prepare
node tool/weekly_challenge_qa.cjs serve        # terminal 1
node tool/weekly_challenge_qa.cjs emulators    # terminal 2
node tool/weekly_challenge_qa.cjs seed
node tool/weekly_challenge_qa.cjs seed-editors-choice
```

- Run `seed` first if you want `qa-creator-a` to own walls 07 to 13. Otherwise `qa-creator-b` does.
- Run `seed-editors-choice` on clean emulator data only. It refuses when any wall has `editorsChoiceAt`. A failed run can leave walls behind, so restart the emulators before a second run.
- `ec-wall-05` stays unpicked for the device admin proof. For the pick button, set `PRISM_LOCAL_QA_USER` to `admin` in `dart-defines.json` and run `build-apk` again.
- Extra commands: `pro-badge-opt-out`, `pro-badge-opt-in`, `ec-unpick`. `ec-unpick` checks one notice and one inbox document exist, so the creator gets no second push.
