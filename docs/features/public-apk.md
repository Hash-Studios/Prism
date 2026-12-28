# Public APK download

Some Android users cannot use the Play Store (#573, #249). Each GitHub release gets a universal APK that Google Play signed. The website `/download` page offers it when `APK_DOWNLOAD_AVAILABLE` in `web/lib/site-config.ts` is true. It is false now, see "Licence check". The app shows that page only on installs that did not come from Google Play.

## What Google Play policy allows

Source: Google Play Developer Policy, Device and Network Abuse (<https://support.google.com/googleplay/android-developer/answer/9888379>), read on 2026-11-03. An app from Play may not update itself except through Play, and may not download executable code (dex, JAR, .so) from outside Play. It may not link to or facilitate installing malicious software.

- A Play install never shows the APK link. The app hides it when the installer is `com.android.vending`.
- The app never downloads an APK. It opens `https://prismwalls.com/download` in the browser.
- The rule is fail-closed: if the app cannot read the installer, it hides the link. iOS never shows it.
- The gate covers links inside the app. The website footer still links `/download`, and the page shows the Play button first.

## Licence check

Google Play adds its own licence check (classes named `com.pairip.licensecheck`) to the APK it generates. When Google Play cannot confirm the install, the check shows "Something went wrong. Check that Google Play is enabled on your device" and closes the app before Prism starts. Seen with 3.41.0 on an Android 15 emulator that has the Play Store and no Google account. The check is in the public APKs sampled from 3.18.2 to 3.41.0.

- Do not patch or strip the check.
- `tool/public_apk.py` refuses an APK that contains the check, in a dry run too.
- `/download` shows a short note in place of the APK.

To bring the APK back, the owner does these steps in order:

1. In Play Console, App integrity, turn off automatic protection (the installer check) for the next release. **Not verified:** nobody has tried this step yet, and the menu names may differ.
2. Release up to and including the GitHub release, and stop before the APK is attached (step 11b-2 of the prism-release skill). A file attached there is public at once. Then run `make public-apk TAG=... DRY_RUN=1`. If it still names the licence check, stop: step 1 did not work.
3. Install the APK from `build/public-apk/` on a phone with no Google account. Open Prism, close it, and open it again. Attach the APK only if Prism's first screen shows both times.
4. Run `make public-apk TAG=...` to attach it.
5. Remove the APK and its `.sha256` file from the older GitHub releases that contain the check. The page offers the newest APK in the last three releases, so without this it could fall back to a broken one.
6. Set `APK_DOWNLOAD_AVAILABLE` to true, and add the APK back to the download sentence in `web/public/llms-full.txt`. The skipped APK browser tests then run again.

Step 5 is done: on 2026-12-28 the 21 APKs from 3.18.2 to 3.41.0 and their `.sha256` files were removed, because all of them had the check. The APKs up to 2.6.9 do not have it and stay. `make public-apk` can download the same files from Google Play again to look at them, but it refuses to attach an APK that has the check.

## Signing

- Prism uses Play App Signing. We sign the `.aab` with the upload key. An APK signed with the upload key cannot update a Play install, so never publish an upload-key APK.
- The release script downloads the universal APK that Play makes from the same `.aab` (Play Developer API, `generatedapks`). Play signs it with the app signing key, so a Play install and the sideloaded APK can update each other.
- Google Sign-In checks the signing certificate. The Play app signing certificate is already in Firebase, so the APK signs in.

## Shorebird

- Shorebird matches an install to a release by `app_id`, platform, architecture and `release_version`. It ignores the installer and the APK signature. Its FAQ says patches reach side-loaded installs like store installs (<https://docs.shorebird.dev/code-push/faq/>).
- The Play universal APK has the same version and `libapp.so` as the `.aab` that `make release-android` sent to Shorebird, so patches should apply. This is inferred, not proven.
- The first real attach must confirm it on a device: install the APK, then check that a staging patch arrives (`docs/development/ota.md`, Android steps 5 to 9). If no patch arrives, do not publish more APKs.

## Google Play services

Play Billing, FCM and Google Sign-In need Google Play services. Without them a person cannot sign in, buy Premium or get notifications (#249). They can still browse without an account. Not tried on such a phone. The download page still says that Prism may not work there.

## Release step

`tool/public_apk.py` runs after the store upload and `gh release create` (prism-release skill, step 11b).

```sh
make public-apk TAG='v3.18.2+359' DRY_RUN=1   # download, check, write the SHA-256 file, attach nothing
make public-apk TAG='v3.18.2+359'             # the same, then attach both files to the GitHub release
```

- Credentials: `android/google-play-console.json` (or `PLAY_SERVICE_ACCOUNT_JSON`). The key never goes to disk and is never printed.
- The pinned certificate is `PLAY_APP_SIGNING_CERT_SHA256` in the script. Source: Play Console, Test and release, App integrity, App signing key certificate, SHA-256.

## Website

- The page reads no Firestore and does not call the links Worker, so the #780 catalogue read budget does not change. GitHub allows 60 unauthenticated requests an hour per IP. When the APK is on, the page keeps a good answer for an hour per browser (`localStorage` cache). It does not keep a failure, so a reload tries again.

## Testing on a device

- `adb install app.apk` records `initiatingPackageName=com.android.shell`. The app treats it as a sideload and shows the link.
- `adb install -i com.android.vending app.apk` sets only the installing package. The initiating package stays `com.android.shell`, so adb cannot fake a Play install. To see the Play branch, build with a local, uncommitted `PackageInfo.setMockInitialValues(..., installerStore: 'com.android.vending')` at the start of `main()`.
- Check values: `adb shell dumpsys package com.hash.prism | grep -E 'installerPackageName|initiatingPackageName'`.

## Needs the owner

- The first real attach: `make public-apk TAG=...` without `DRY_RUN`. The repository is public.
- The Play service account must have access to Prism in Play Console, Users and permissions. Google does not document the exact permission for generated APKs. If the list call answers HTTP 403, give the account the release permissions it already uses for uploads.
- Confirm the Shorebird patch check above on the first attach.
- Deploy the website after the merge.
