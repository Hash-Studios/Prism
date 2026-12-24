# Over-the-air updates with Shorebird

Prism uses Shorebird Cloud code push. A patch replaces Dart code in a store release. It cannot change native code, plugins, assets, fonts, permissions, or the version and build number.

Never tell users about patches. Do not mention patches, over-the-air updates, code push or Shorebird in the app, `CHANGELOG.md`, store listings, the App Store "What's New", Play release notes, the website or Telegram. Store reviewers can reject a build for this. A patch ships silently. Put a patched fix in the release notes of the next store build, as a normal fix.

The app id is in `shorebird.yaml`. A store release embeds the public verification key. The app never has the private patch-signing key or the Shorebird publishing token.

## When to patch and when to ship a store build

- Patch: Dart-only changes (bug fix, copy, layout, logic).
- Store build: any change under the `NATIVE_PATHS` list in `tool/shorebird_ota.py`, any dependency change (`pubspec.yaml`, `pubspec.lock`), a Flutter version change (`.fvmrc`), assets, fonts, shaders.
- Storage code (`STORAGE_PATHS`, `STORAGE_SUFFIXES`, `STORAGE_API` in the same file) patches only with `ALLOW_STORAGE_CHANGES=1`. Read the data-migration warning first.

## First release

Users get patches only after they install a store build made with `shorebird release`. Use `make release-android`, `make release-ios`, or the two release workflows. A build made with `flutter build` never gets patches. The first patch for a release reaches only users on that release.

Admin testers see the switch "Get staging patches" (debug panel, Tools tab) and the row "Shorebird patch" (App info tab).

## One-time setup (owner)

a. Done on 2026-11-02: the app "Prism" (id `bf69cd6f-fa5f-4a45-88a4-bd1f5f558bb8`) is in the Hash Studios organization (id 61405). The console cannot create an app. To create one again, run `shorebird init --force --display-name Prism --org-id 61405` in the repo, then restore `shorebird.yaml` with `git checkout -p shorebird.yaml`: keep only the new `app_id` line, and keep `auto_update: false`.

b. Install the pinned CLI, version 1.6.134:

```sh
git clone --depth 1 --branch v1.6.134 https://github.com/shorebirdtech/shorebird.git ~/.shorebird
export PATH="$HOME/.shorebird/bin:$PATH"
shorebird --version
```

To change the pin, edit `CLI_VERSION` in `tool/shorebird_ota.py`. CI reads the same value.

c. Create a CI API key. In the console, open Account, then API Keys, then Create API Key. A service account key is better for shared CI. Store the key in Doppler:

```sh
doppler secrets set SHOREBIRD_TOKEN --project prism --config prd --silent
```

Paste the value when Doppler asks. Never print the value. CI reads Doppler with the GitHub secret `DOPPLER_TOKEN_PRODUCTION`. An environment variable named `SHOREBIRD_TOKEN` wins over Doppler.

d. Make the patch signing key pair on a trusted machine:

```sh
openssl genrsa -out private.pem 2048
openssl rsa -in private.pem -outform PEM -pubout -out public.pem
doppler secrets set SHOREBIRD_PATCH_PRIVATE_KEY --project prism --config prd --silent < private.pem
doppler secrets set SHOREBIRD_PATCH_PUBLIC_KEY --project prism --config prd --silent < public.pem
```

Keep an offline backup of `private.pem` in your password manager. Then delete the local `private.pem` and `public.pem` files.

WARNING: If you lose the private key, no patch can ever be made for releases built with its public key. The only fix is a new store release.

The wrapper writes the keys to `0600` files in a private temporary directory and removes it on exit. `SIGKILL` cannot run cleanup, so a killed process may leave temporary files behind.

e. Check the secret names only: `doppler secrets --project prism --config prd --only-names`. Look for `SHOREBIRD_TOKEN`, `SHOREBIRD_PATCH_PRIVATE_KEY`, `SHOREBIRD_PATCH_PUBLIC_KEY`.

f. Optional: add these Remote Config keys for the store-update prompt: `min_build_android` (number), `min_build_ios` (number), `store_update_blocking` (boolean). A store build below the minimum gets a dismissible update prompt. If `store_update_blocking` is true, it gets the blocking old-version screen. A value of 0 turns the prompt off. Patches never change the build number, so this works on its own.

## Store releases

```sh
make release-android DOPPLER_CONFIG=prd
make release-ios BUILD_NUMBER=<n> DOPPLER_CONFIG=prd
```

- The targets use the same flags and Doppler dart-defines as `build-aab` and `build-ipa`, and pass `--flutter-version` from `.fvmrc` and the public key. Sentry symbols upload after the build. The TestFlight workflow does not obfuscate or split debug info.
- The release wrapper refuses a dirty worktree, except changes under `android/` and `ios/` (CI signing and `pod install` change files there). The record stores `HEAD`, so commit every native change the build needs. Other tracked changes and non-ignored untracked files block the release.
- Pass `--dry-run` or `-n` in `BUILD_ARGS` or `IOS_BUILD_ARGS` to skip the Shorebird upload. No release tag is created, and the Make targets skip Sentry symbol upload and tag push.
- The wrapper records the release in the annotated git tag `shorebird/<platform>/<version>+<build>`. The make target pushes it. CI does the same in the "TestFlight" and "Android Release With Sentry Symbols" workflows. The patch workflow checks the tag name and record fields, but not a tag signature. Protect Shorebird release tags with repository policy. An unsigned tag record is not proof of who created it.

## Publish a patch

```sh
make patch PLATFORM=android RELEASE_VERSION=3.14.0+353 DOPPLER_CONFIG=prd
```

- `TRACK` defaults to `staging`. The `stable` track is refused here. Promote with the separate step below.
- You can also run the "Shorebird Patch" workflow with the platform, release version and track.
- The command refuses a missing release record tag, a different Flutter version, build flags or dart-defines, `--release-version latest`, `--allow-native-diffs`, `--allow-asset-diffs`, any native-path change since the release commit, and storage code without `ALLOW_STORAGE_CHANGES=1`.
- The patch is signed with `SHOREBIRD_PATCH_PRIVATE_KEY`. The app rejects a patch with no or a wrong signature at launch and runs the last good patch or the release.
- Sentry symbols upload after the patch. Pass `PATCH_ARGS=--dry-run` to validate without publishing (symbol upload is skipped). The iOS patch workflow uses `--no-codesign`.

## Test on the staging track

1. Install a store build from TestFlight or Play internal testing.
2. Sign in with an admin account. Open the debug panel. Turn on "Get staging patches" in the Tools tab.
3. Close the app fully, then open it. The check runs when the dashboard opens, and the switch applies from this launch. Resume checks wait 15 minutes between checks.
4. Leave the app open until Mixpanel shows `ota_download_done` for your device (up to 5 minutes).
5. Close the app fully, then open it again. The patch applies at this launch.
6. Open the App info tab. Check the patch number.

List patches and tracks:

```sh
make patch-list RELEASE_VERSION=<v> DOPPLER_CONFIG=prd
```

## Promote to stable

```sh
make patch-promote RELEASE_VERSION=3.14.0+353 PATCH_NUMBER=1 DOPPLER_CONFIG=prd
```

This is the only command that sends a patch to all users. Run it only after the staging test passes.

## Roll back

```sh
make patch-rollback RELEASE_VERSION=3.14.0+353 PATCH_NUMBER=1 DOPPLER_CONFIG=prd
```

Devices remove the patch at their next check. After the next launch, the app runs the previous patch or the release. To roll forward:

```sh
DOPPLER_CONFIG=prd python3 tool/flutter_with_doppler.py -- shorebird patches rollforward --release-version 3.14.0+353 --patch-number 1
```

To use the console instead, open console.shorebird.dev, open the release, open the three-dots menu on the patch, and select Rollback.

## Data-migration warning

WARNING: A rollback runs the release code again on data that a patch wrote. If the release code cannot read that data, the rollback can lose or corrupt user data.

If a patch changes a local storage format, a key, a schema version, or a migration, the release code must still read that data. The patch command refuses storage code unless you pass `ALLOW_STORAGE_CHANGES=1`. Ship storage format changes in a store build. Never write a new schema version from a patch.

## Owner end-to-end test script

Run the Android test first. Then run the iOS test on TestFlight.

### Android

1. Choose the app id. Either put a test app id in `shorebird.yaml` on a scratch branch, or use the real app id with `TRACK=staging`. Never commit a test app id to master.
2. In `pubspec.yaml`, set the version to a test build number (`<v>` below). Commit this change and the `shorebird.yaml` change on the scratch branch. The release refuses uncommitted changes.
3. Build the release:

```sh
make release-android DOPPLER_CONFIG=prd BUILD_ARGS="--artifact apk"
```

4. Install the APK: `adb install -r build/app/outputs/flutter-apk/app-release.apk`
5. Sign in with an admin account. Turn on "Get staging patches" in the debug panel.
6. Change one Dart label in the debug panel.
7. Publish the patch:

```sh
make patch PLATFORM=android RELEASE_VERSION=<v> TRACK=staging DOPPLER_CONFIG=prd
```

8. Close the app fully, then open it. Leave it open until Mixpanel shows `ota_download_done` (up to 5 minutes). Close it fully and open it again.
9. Check the new label, the patch number in App info, and the `ota_patch_running` event in Mixpanel.
10. Roll back:

```sh
make patch-rollback RELEASE_VERSION=<v> PATCH_NUMBER=1 DOPPLER_CONFIG=prd
```

11. Close the app fully, open it, leave it open for 5 minutes so it learns about the rollback. Close it fully and open it again. Check that the old label appears.

Wrong key test:

12. Make a second key pair that the release does not know. Keep it out of Doppler:

```sh
openssl genrsa -out wrong-private.pem 2048
openssl rsa -in wrong-private.pem -outform PEM -pubout -out wrong-public.pem
```

13. Publish a test patch signed with the wrong key. This calls Shorebird directly, because the wrapper always signs with the Doppler key:

```sh
shorebird patch android --release-version=<v> --track=staging \
  --public-key-path=wrong-public.pem --private-key-path=wrong-private.pem
```

14. Close the app fully, open it, leave it open for 5 minutes. A rejected patch sends no `ota_download_done`. Close it fully and open it again. Read `adb logcat | grep shorebird` for the signature check failure. Check that the app keeps the old code.
15. Roll back the test patch: `make patch-rollback RELEASE_VERSION=<v> PATCH_NUMBER=2 DOPPLER_CONFIG=prd` (use the patch number step 13 printed if it is not 2). Delete both `wrong-*.pem` files.
16. Delete the test release record tag: `git push origin :refs/tags/shorebird/android/<v>` and `git tag -d shorebird/android/<v>`.

### iOS (TestFlight)

1. Run the TestFlight workflow.
2. Install the build from TestFlight on your own device. Patches do not run on the iOS Simulator. Shorebird needs a release build on a device.
3. Repeat the staging, patch, relaunch and rollback steps. Use `PLATFORM=ios`, or run the "Shorebird Patch" workflow with the platform set to `ios`.
