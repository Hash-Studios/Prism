# Live walls local QA

Local QA for creator live walls (short looping MP4 wallpapers). Admin seeded fixtures on the `demo-prism` emulators only. This is not device proof on its own.

The harness uses the same ports as the scheduled release harness. Do not run both at the same time. Run every command from the repo root.

## Steps

1. `cd functions && npm run build`
2. `node tool/live_walls_qa.cjs preflight`
3. `node tool/live_walls_qa.cjs prepare`
4. Shell A: `node tool/live_walls_qa.cjs emulators` (keep running).
5. Shell B: `node tool/live_walls_qa.cjs serve` (keep running).
6. Shell C: `node tool/live_walls_qa.cjs seed`
7. Android only: `node tool/live_walls_qa.cjs reverse-android <serial>`
8. Push the fixture videos: `node tool/live_walls_qa.cjs media-ios <udid>` or `media-android <serial>`.
9. Build for one user (`creator`, `admin` or `viewer`): `node tool/live_walls_qa.cjs build-apk --user creator` or `build-ios --user creator`.
10. Install: `adb -s <serial> install -r build/app/outputs/flutter-apk/app-debug.apk` or `xcrun simctl install <udid> build/ios/iphonesimulator/Runner.app`.
11. Drive the app with the `verify-prism` skill. Upload `live-ok.mp4`. The device must refuse `live-landscape.mp4` and `live-long.mp4`. The SHA-256 of each fixture is in `<runtime>/manifest.json`.
12. `node tool/live_walls_qa.cjs check-live`, then `node tool/live_walls_qa.cjs evidence` (prints a JSON summary).

## Stop and clean up

1. Ctrl-C in shell B, then shell A.
2. Android only: `node tool/live_walls_qa.cjs unreverse-android <serial>`.
3. `rm -rf /tmp/prism-live-walls-qa`.

To start again, stop the emulators first. Then delete the runtime and run `prepare` again.
