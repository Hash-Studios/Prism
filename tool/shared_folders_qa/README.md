# Shared folders local QA

This harness runs the real app against a disposable `demo-prism` emulator backend. It runs the real invite, join and refusal callables, the real `onFolderItemWritten` trigger and the real `sendDueFolderActivity` push job. It refuses non-demo Firebase configuration. Fixtures use Admin writes and fixed QA identities.

Backend commands produce emulator evidence. Device steps need separate screenshots. Neither proves store builds, production data, real push delivery or real-device sign-in.

## Order of commands

Run from the repo root. Use the same `--root` in each command of one run. The default root is `/tmp/prism-shared-folders-qa`.

Run A: backend proof.

```sh
npm --prefix functions run build
node tool/shared_folders_qa.cjs preflight
node tool/shared_folders_qa.cjs prepare
node tool/shared_folders_qa.cjs serve        # terminal 1
node tool/shared_folders_qa.cjs emulators    # terminal 2
node tool/shared_folders_qa.cjs seed
node tool/shared_folders_qa.cjs assert       # Riya joins, Bo is refused twice, writes evidence.json
node tool/shared_folders_qa.cjs push         # Riya adds wall 3, then the activity push runs
```

Run B: device proof. Stop `emulators` with Ctrl-C, then start it again for fresh state, then seed again. Do not run `assert` in this run. `assert` joins Riya on the backend, so a device join would show "member".

```sh
node tool/shared_folders_qa.cjs emulators    # terminal 2, fresh state
node tool/shared_folders_qa.cjs seed
node tool/shared_folders_qa.cjs invite       # prints the link for Riya
bash tool/write_firebase_options_stub.sh     # the build needs lib/firebase_options.dart; never use the production file
node tool/shared_folders_qa.cjs build-ios --user creator    # Ana, on an authorized Mac with Xcode
node tool/shared_folders_qa.cjs build-apk --user viewer     # Riya, Android emulator
adb -s emulator-5580 reverse tcp:19371 tcp:19371
adb -s emulator-5580 reverse tcp:19372 tcp:19372
adb -s emulator-5580 reverse tcp:19373 tcp:19373
adb -s emulator-5580 reverse tcp:19374 tcp:19374
adb -s emulator-5580 reverse tcp:19375 tcp:19375
# install and open the APK, join on the device
node tool/shared_folders_qa.cjs push         # after Riya joins on the device
```

- `preflight` starts nothing. It fails on a busy port, a missing build output, or a real native Firebase config. `prepare` refuses an existing root. `seed` refuses a project that already has the `qa-trip` folder, so restart `emulators` first. `assert` refuses to run when Riya is already a member.
- `assert` writes `evidence.json` and exits nonzero on any failed check. Tokens are never written to disk.
- `serve` is the fixture image server on port 19375. Use the same port for the `adb reverse` line.
- `push` writes the editor add itself with Admin SDK. The reported send count can be 0 in the emulator because FCM is not reachable. The inbox doc for Ana is the evidence. The command fails unless that inbox has the expected title, folder route, folder id and activity kind.

## Deep links on a device

- Use `adb -s emulator-5580 shell am start -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d 'prism://folder/invite/<code>' -p com.hash.prism`. The custom scheme is the form that works on a debug build. On iOS: `xcrun simctl openurl booted 'prism://folder/invite/<code>'`.
- Do not use `https://prismwalls.com/folder/qa-trip?invite=<code>`. It needs app-link verification. A debug build cannot pass it on Android, and iOS needs the hosted apple-app-site-association file.
- No in-app URL input route exists. `/choose-wallpaper` takes an image, not a link.

## Not covered

- A refused join on a device. The app has no sign-in for `qa-blocked`. `build-apk` and `build-ios` accept only `viewer` and `creator`.
- The `used` refusal on a device. Riya is a member after her join, so the app shows "member", not "used".
- Real push delivery. FCM is blocked in the emulator.
- Wall full-size images. Wall docs keep `wallpaper_url`, `wallpaper_path`, `wallpaper_sha` and the thumb fields empty. The app hides a wall whose original URL is set.

## Safety

- Project `demo-prism` only. Emulator hosts are `127.0.0.1` only.
- Refuses real or mixed native Firebase config. Android must match the generated synthetic fields. iOS must match the generated synthetic plist exactly, including whitespace. Use a fresh `prepare` runtime to regenerate these inputs.
- The 7-day certificate is disposable. The app pins it only for `localhost:19375`.
- The runtime root must be a real directory directly under `/tmp`, named `prism-shared-folders-qa*`. Runtime JSON paths and native build destinations refuse symlinks.
- `build-apk` and `build-ios` swap in synthetic native inputs and restore the originals afterwards.
