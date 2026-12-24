---
name: verify-prism
description: Drive the Prism Flutter app (`com.hash.prism`) on the iOS Simulator and Android emulator to prove a user-facing change or reproduce a UI bug. Launch it, tap through a mapped feature, and capture screenshots plus accessibility or view trees.
---

# Verify Prism

`bin/verify-prism` is the whole harness (wraps `axe` on iOS, `adb` and `uiautomator` on Android). Run `bin/verify-prism --help` for the subcommands. Do not add a second tap stack. Read `features/README.md` before driving.

## Devices

Use the device the host gives you. Never create, clone or boot a simulator or emulator yourself, and never touch, tap, install to or terminate any other booted device.

- Point the helper at the host's device with `PRISM_VERIFY_IOS_UDID` or `PRISM_VERIFY_ANDROID_SERIAL`. The helper's default device names are a fallback only.
- `doctor` lists other running devices as "do not touch".

## Sign-in is the human's job

Prism has no anonymous sign-in shortcut. `Continue with Google` and `Continue with Apple` open real OAuth. Never type an email, password or OTP into the app or the device's browser.

- Signed-out screens (Welcome, onboarding, feeds, wallpaper detail as a guest): drive them directly. `_signedInGuard` routes redirect a signed-out user to `/onboarding/v2`.
- Signed-in screens: ask the human to sign in on the device first. Say so instead of improvising a workaround.
- Following a real account, liking a real post, or anything that could notify a real user sends that user a push. Ask the human first.

## Launch

- Build without Doppler is enough for UI-only proof: `fvm flutter build ios --debug --simulator --dart-define=SKIP_FIREBASE_INIT=true` (or `build apk --debug`). Under it, screens that read Firestore (feeds, coins, streak, inbox) look empty or stuck. Say so in the proof notes.
- For real data use Doppler dev: `DOPPLER_PROJECT=prism DOPPLER_CONFIG=dev python3 tool/flutter_with_doppler.py -- fvm flutter run --debug --no-resident -d <udid> < /dev/null`. Native Firebase config and `lib/firebase_options.dart` must exist.
- In a T3 worktree, copy the gitignored `ios/Runner/GoogleService-Info.plist`, `android/app/google-services.json` and `lib/firebase_options.dart` from the main checkout first. The Doppler token is scoped to the main checkout: pass it without printing it, `TOK=$(doppler configure get token --plain --scope <main checkout>)` then `env DOPPLER_TOKEN="$TOK" ...`.
- Installing over the existing app keeps its sign-in. A Flutter build can rewrite `lib/l10n/generated/*`: check `git status` before you commit.
- `launch --fresh` resets app state and signs out the shared QA account (iOS keychain reset, Android `pm clear`). Only the human can sign back in. Ask first. Do not use it for ordinary cold-process checks.
- One lock per platform (`/tmp/prism-verify-ios.lock`, `/tmp/prism-verify-android.lock`). If a live run holds it, stop and run `cleanup` first. `PRISM_VERIFY_TAKEOVER=1` only after you confirm the other run is done.
- Always run `cleanup` at the end, also after failed runs. It keeps `artifacts/`.
- Run `doctor` first whenever anything looks off, and after every failed drive. Exit 0 means drive it.

## Drive quirks

- Prefer accessibility labels or text over coordinates. Labels drift: confirm with `describe` when a tap misses.
- **Android UiAutomation is single-client.** While another client is connected (the T3 `agent-device` session, Appium), `describe`, `tap` and `snapshot` fail with `uiautomator dump failed (exit 137)`. Run `agent-device close` first.
- **Null root.** `uiautomator dump` can print `ERROR: null root node` and exit 0 on animated screens (the Home carousel). Retry, move to a still screen, or tap by `--x/--y` from the snapshot PNG.
- **Host load.** When the Mac's load is very high, `screencap` and `uiautomator dump` time out. Check `uptime` and retry once.
- **iOS tree shows only `Application`.** The Flutter accessibility tree did not attach. A bare Material `Slider` caused this (its `OverlayPortal` value-indicator node empties the tree, flutter/flutter#194541). Use `PrismSlider`, never a bare `Slider`. A relaunch or hot restart restores the tree. Then drive by screenshot and coordinates, or via the Dart VM service.
- **Jumping to a page:** `simctl openurl` or an Android VIEW intent with a documented URL (`features/deep-links.md`, `docs/features/deep-links.md`). It uses the same dispatcher as external links and push taps. Guards stay in place. Routes: `lib/core/router/app_router.dart`. `_adminGuard` routes need an admin account: skip them.
- **Restart:** open `prism://settings` and use Restart App, or terminate and launch for a cold start.
- **Signed-in debug builds (Android).** Google sign-in fails on a debug build: the debug key is not registered in Firebase, and it looks like a cancel (`signInWithGoogle canceled by user`). Sign the debug build with the release key in a local, uncommitted change to `android/app/build.gradle` (`buildTypes { debug { signingConfig signingConfigs.release } }`), with `android/key.jks` and `android/key.properties` copied from the main checkout. Revert it before you commit. Release builds strip app logs, so use this debug run when you need logs from a signed-in path.

## Evidence

- Proof lands in `.claude/skills/verify-prism/artifacts/<run_id>/` (git-ignored, local). `snapshot --tag <name>` writes the PNG, the tree and a meta file.
- Use the real user path (bottom nav, sheets, deep links). There are no test-only shortcuts for auth.
- Capture the action and the resulting state, not only the last frame. Check side effects when the user would (a saved favourite must reappear in Favourites, not only a toast).
- An unreachable path (needs sign-in, Doppler data, an admin account) is reported with the unmet precondition. Do not report it as verified through a different path.
- PR screenshots go on the orphan branch `qa/screenshots` (`qa-YYYY-MM-DD/*.jpg`), embedded via `raw.githubusercontent.com`. That is a separate, human-reviewed step: do not push to it automatically.
