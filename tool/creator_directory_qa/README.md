# Creator directory local QA

This harness runs the real app against a disposable `demo-prism` emulator backend. It runs the real `rebuildCreatorDirectory` job and the real `getFollowedBy` callable. It never touches production. All fixture data is written by Admin code and is marked `ADMIN SEEDED`.

It proves backend behavior and the app wiring. It does not prove store builds, production data or real-device sign-in.

## Order of commands

Run from the repo root. Use the same `--root` for each command in one run. The default root is `/tmp/prism-creators-qa`.

```sh
npm --prefix functions run build
node tool/creator_directory_qa.cjs preflight
node tool/creator_directory_qa.cjs prepare
node tool/creator_directory_qa.cjs serve        # terminal 1
node tool/creator_directory_qa.cjs emulators    # terminal 2
node tool/creator_directory_qa.cjs seed
node tool/creator_directory_qa.cjs assert
node tool/creator_directory_qa.cjs build-apk    # or build-ios on an authorized Mac
adb -s emulator-5580 reverse tcp:19371 tcp:19371
adb -s emulator-5580 reverse tcp:19372 tcp:19372
adb -s emulator-5580 reverse tcp:19373 tcp:19373
adb -s emulator-5580 reverse tcp:19374 tcp:19374
adb -s emulator-5580 reverse tcp:19375 tcp:19375
# install and run the APK on the device, then check the screens
node tool/creator_directory_qa.cjs opt-out      # after device proof
```

- `preflight` starts nothing. It fails on a busy port, a missing build output, or a real native Firebase config.
- `prepare` refuses an existing root. `seed` refuses a root that already has creator directory docs.
- `opt-out` changes one user and rebuilds the directory again.
- `assert` writes `evidence.json` and exits nonzero if any check fails. Tokens are never written to disk.
