# Creator stats local QA

Run only against `demo-prism`. These tools use the real app, the Firebase Auth and Firestore emulators and the real `getCreatorStats` callable. No cache documents or callable responses are seeded. No production data, Doppler, service account, dependency installation or deployment is needed.

## Static validation

```sh
node tool/creator_stats_qa/validate.cjs
bash -n tool/creator_stats_qa/start.sh
```

It starts no services. It does not replace emulator assertions or device proof.

## Start, seed, assert

From the repository root, after the parent releases its QA lock and authorizes emulator and device work:

```sh
# Terminal 1, foreground. Ctrl-C stops the Firebase emulators.
bash tool/creator_stats_qa/start.sh demo-prism
# Terminal 2, foreground. Ctrl-C stops the local PNG server.
node tool/creator_stats_qa/images.cjs demo-prism
# Terminal 3, only after Auth 9099, Firestore 8080 and Functions 5001 are ready:
node tool/creator_stats_qa/seed.cjs demo-prism
node tool/creator_stats_qa/assert.cjs demo-prism
```

- Do not reuse ports occupied by someone else's emulators. The launcher never stops existing services or imports or exports their data. It runs Firebase with isolated CLI config directories and no ambient credentials.
- Restart after backend edits to regenerate the local bundle (`prepare.cjs` writes the ignored `.runtime/`). No root Functions build is needed.
- Run only one seed or assert process at a time. Do not run across a UTC week boundary. Rerun seed afterward if the boundary passes.
- Assertions add daily projection events and one folder event for the second creator on each run. Seeded history is synthetic. Never read it as real activity.
- An older scaffold with conflicting random Auth UIDs fails safely. Use a fresh demo emulator session. Do not delete unknown data.
- `assert.cjs` checks authenticated and unauthenticated reads and authenticated writes against all eight private collections through REST. Admin SDK queries cannot prove that rules boundary.

## Android demo build

```sh
# Refuses to overwrite any differing root google-services.json.
node tool/creator_stats_qa/native.cjs demo-prism
for port in 9099 8080 5001 9198; do adb -s <serial> reverse tcp:$port tcp:$port; done
fvm flutter build apk --debug \
  --dart-define=CREATOR_STATS_EMULATOR=true \
  --dart-define=CREATOR_STATS_EMULATOR_HOST=127.0.0.1 \
  --dart-define=CREATOR_STATS_EMULATOR_PROJECT=demo-prism \
  --dart-define=CREATOR_STATS_EMULATOR_ACCOUNT=creator
```

- Never commit `android/app/google-services.json` or `ios/Runner/GoogleService-Info.plist`. `native.cjs` creates missing files and accepts only exact existing demo configs. A real config is a blocker: use a dedicated QA checkout without it. It also refuses any build-variant `google-services.json` under `android/app/src`.
- Do not add `SKIP_FIREBASE_INIT=true`. Do not use this native config for release or profile builds.
- Use `creator`, `other` or `empty` for the account define. Rebuild when switching.
- Seed with `QA_IMAGE_HOST=127.0.0.1`. Host `10.0.2.2` fails on Android because cleartext to it is not permitted. For iOS on a Mac, seed the same way and use matching emulator Dart defines with host `127.0.0.1`. The iOS demo plist values must equal `CreatorStatsEmulator.options`, or Firebase reports a duplicate default app. Linux cannot provide iOS Simulator proof.
- Install the APK, clear the app data, then open it. Do not rebuild through a launcher that discards the defines. Open another creator's profile with `prism://user/qa-stats-other`.
- Follow `.agents/skills/verify-prism/SKILL.md` for UI driving. Use only `Prism_QA_API36` and, on a Mac, `Prism QA iPhone 17 Pro`. Open them with the T3 device tools. Leave peer devices and locks alone. Restore text size and appearance and remove the `adb reverse` forwards afterwards. Publish screenshots only when authorized.
- The bootstrap keeps normal Firebase readiness false to suppress Remote Config, economy config and FCM. Unrelated home feed URLs and connectivity probes can still reach external HTTP endpoints.

## Capacity proof

After seed and assertions, run once in a dedicated fresh emulator session:

```sh
node tool/creator_stats_qa/capacity.cjs demo-prism
```

It proves 500 walls for one creator and a full 100-item daily batch, with exact read and write counts.

## Creator premium walls

The same emulators serve `setWallPrice` and `unlockCreatorWall`. The emulator has no R2, so `bundle/index.cjs` swaps the three stored-upload identity helpers for checks that accept only the seeded `qaSeeded` manifest. The purchase transaction, caps, ledger and marker code is real.

1. Start the emulators and image server as above, then `QA_IMAGE_HOST=127.0.0.1 node tool/creator_stats_qa/seed.cjs demo-prism`.
2. `node tool/creator_stats_qa/seed_creator_walls.cjs demo-prism`. Ava (`creator`, 5 coins) owns the protected wall `walls/qa-creator` with no price. Ben (`other`, 100 coins) can buy.
3. Creator build (`CREATOR_STATS_EMULATOR_ACCOUNT=creator`): open `prism://share/qa-creator?source=prism`, owner menu, Edit details, pick 40. Debug emulator builds show the seller UI without Remote Config.
4. Fan build (`other`): open the same link, Unlock, check Unlocked.
5. `node tool/creator_stats_qa/assert_creator_walls.cjs demo-prism`. It retries with the app's requestId and with a new one. Neither may move a coin.

firebase-tools 15.15 needs the `functionsEmulatorRuntime.js` patch described in `docs/features/creator-tips.md` for any callable that uses `admin.firestore.Timestamp`. Restore the file after the run.

## Nameless accounts

Build with `--dart-define=CREATOR_STATS_EMULATOR_ACCOUNT=guest --dart-define=NAMELESS_SESSION=true`. A clean install then makes a nameless account in the Auth emulator and opens on Home. The iOS keychain keeps the account over an uninstall: run `xcrun simctl keychain <udid> reset` first. To load more callables than the bundle has, export them from `fnlib/index.js` in a scratch copy, and set `COIN_PACKS_ALLOW_SANDBOX=false` in `.runtime/.env.demo-prism`.
