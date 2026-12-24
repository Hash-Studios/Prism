# Creator desktop version local QA

This recipe proves creator desktop versions on the Android emulator against a disposable `demo-prism` backend. It reuses the weekly challenge QA runtime (`tool/weekly_challenge_qa/README.md`). Read that README first. Its safety rules apply here.

The runtime root is `/tmp/prism-weekly-qa-desktop`.

- R2 is local: objects are files under `r2/` in the runtime, and `serve` serves the previews from it. The production preview base cannot carry a port, so the runtime replaces `desktopThumbUrl` and `isPreviewUrl` with fixture-server URLs (`https://localhost:19375/previews/...`). Nothing else changes.
- Pushes cannot leave the runtime. The approve and reject pushes fail, and the creator inbox entry shows the copy.

## Steps

Build the functions first: `npm --prefix functions run build`.

```sh
node tool/desktop_qa.cjs prepare
node tool/desktop_qa.cjs serve        # terminal 1
node tool/desktop_qa.cjs emulators    # terminal 2
node tool/desktop_qa.cjs seed         # after both are ready
```

## App builds

```sh
node tool/desktop_qa.cjs build-creator   # /tmp/prism-weekly-qa-desktop/prism-creator.apk
node tool/desktop_qa.cjs build-admin     # /tmp/prism-weekly-qa-desktop/prism-admin.apk
```

Install one build at a time. Reverse the ports and push the gallery images:

```sh
for p in 19371 19372 19373 19375; do adb -s emulator-5554 reverse tcp:$p tcp:$p; done
ANDROID_SERIAL=emulator-5554 node tool/desktop_qa.cjs gallery
adb -s emulator-5554 shell am start -a android.intent.action.VIEW -d 'prism://share/QADESKA001?source=prism'
```

Run `node tool/desktop_qa.cjs evidence` at any point. It writes `desktop-evidence.json`.
