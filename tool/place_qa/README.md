# Prism Place local QA

This harness runs Prism Place on local emulators with a disposable `demo-prism` backend. It proves the canvas flow: two users drawing, a cooldown, an admin rollback, the end of the week and the final wall.

It is ADMIN SEEDED. The bots place pixels through the real `placePixel` callable, but the simulator user is the only real player. It is not device proof, and it never touches production. Only `demo-prism` and local emulators are used.

## Command order

Run from the worktree root. Use one `--root` for the whole run, such as `/tmp/prism-place-qa-RUN`. Every root must start with `/tmp/prism-place-qa`.

```sh
npm --prefix functions run build
node tool/place_qa.cjs preflight
node tool/place_qa.cjs prepare --root /tmp/prism-place-qa-RUN
node tool/place_qa.cjs serve --root /tmp/prism-place-qa-RUN       # terminal 1, runs until Ctrl-C
node tool/place_qa.cjs emulators --root /tmp/prism-place-qa-RUN   # terminal 2, runs until Ctrl-C
node tool/place_qa.cjs seed --root /tmp/prism-place-qa-RUN
node tool/place_qa.cjs draw --count 400 --delay 150 --root /tmp/prism-place-qa-RUN
node tool/place_qa.cjs snapshot --hours-ago 2 --root /tmp/prism-place-qa-RUN
node tool/place_qa.cjs grief --root /tmp/prism-place-qa-RUN
```

Then the device steps:

1. `node tool/place_qa.cjs build-ios --user admin --root /tmp/prism-place-qa-RUN` on an authorized Mac. Use `build-apk --user ...` on Android. Both swap in synthetic config and restore the originals.
2. Install the app on a simulator from `sim-slot acquire`. Drive it as `qa-admin`, the Mod QA account.
3. Roll back the grief area from the app as admin: x 30..49, y 100..119, 1 hour.
4. `node tool/place_qa.cjs end --root /tmp/prism-place-qa-RUN`. This freezes the canvas and renders the wall.
5. Find my pixels from the app after the freeze.
6. `node tool/place_qa.cjs evidence --root /tmp/prism-place-qa-RUN` prints the JSON summary.

Use `place-as` for the cooldown proof. It makes one real placement for any seeded uid and prints the server reply. A second call from the same uid shows `place_cooldown`:

```sh
node tool/place_qa.cjs place-as --user qa-viewer --x 1 --y 1 --colour 3 --root /tmp/prism-place-qa-RUN
```

`tick` runs the hourly job once in-process.

## Accounts

All accounts use the password `local-demo-only-password` and `<uid>@example.test`. They are backdated 3 days through the Auth emulator `accounts:batchCreate` endpoint, so they pass the 24 hour account age rule.

- `qa-admin` (admin custom claim), `qa-viewer`, `qa-creator-a`
- `qa-bot-1` to `qa-bot-12`

## Seams and shortcuts

These replace production dependencies. They are installed in `functions/index.cjs` by the emulator and by the script itself, from the same `installPlaceSeams` source.

- `placeIo.enabled` returns true. It stands in for Remote Config `prism_place_enabled`.
- `placeIo.pushEnabled` and `placeIo.notify` return false. There is no push in QA.
- `placeIo.upload` writes bytes under `<runtime>/public/<object>` and returns `https://localhost:19375/<object>`. It refuses `..` and absolute paths.
- `placeIo.account` is not replaced. It reads the Auth emulator, so the age and verification rules stay real.

ADMIN SEEDED bot shortcut: after each bot or grief placement, `draw` and `grief` set that uid's `placeUsers.nextAtMs` to 0 with the admin SDK. This lets the time-lapse fill the canvas. The simulator user's cooldown stays real. `place-as` never resets it.

Backdated snapshot: `snapshot --hours-ago N` compacts the canvas now but labels the snapshot N hours ago. This lets a 1 hour rollback be shown without waiting an hour. The seed also moves `startsAt` back 3 hours for the same reason.

Fixed picture: `draw` places a 90 x 195 scene in a fixed seeded order. Progress is kept in `state.json`, so reruns skip pixels already placed.

## Serve

`serve` answers `/health` with the manifest and serves files under `<runtime>/public/` (png and jpg only). Paths that leave that folder get a 404.

## Ports

Auth 19371, Firestore 19372, Functions 19373, hub 19374, fixture HTTPS 19375, logging 19376, Firestore websocket 19377, Eventarc and tasks 19378 and 19379. `preflight` refuses to start when a port is busy. Stop only the processes this run started.

## Never production

The script refuses any project except `demo-prism`, refuses Google credentials in the environment, and refuses a real native Firebase config. It deploys nothing and uploads nothing to R2.
