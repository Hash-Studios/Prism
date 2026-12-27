# Deep links

Reach it: `simctl openurl` or an Android VIEW intent. The URL catalog is `DeepLinkRouteCatalog.examples` and `docs/features/deep-links.md`. External links, push taps and in-app links share `lib/core/router/deep_link_dispatcher.dart`.

```sh
PRISM_QA_UDID=$(sed -n 's/^device_id=//p' /tmp/prism-verify-ios.state)
xcrun simctl openurl "$PRISM_QA_UDID" 'prism://settings'
adb -s "$PRISM_VERIFY_ANDROID_SERIAL" shell am start -a android.intent.action.VIEW -d 'prism://settings' com.hash.prism
```

`agent-device open com.hash.prism '<url>'` also works. A not-found link shows `This link does not work` and `Browse wallpapers`.

## Recipes

- Keep the session. Use `launch` without `--fresh` for cold checks. Terminate only Prism (`xcrun simctl terminate "$PRISM_QA_UDID" com.hash.prism` or `adb shell am force-stop com.hash.prism`), then open the URL. After bootstrap and any mandatory onboarding the target must show, not be lost when the startup stack is replaced.
- Warm: with Prism on Home, open `prism://settings`, then `prism://dashboard/search/users`, then `prism://dashboard/rewards`. Confirm the nested tab, not only the dashboard.
- Chooser: `prism://wallpaper-filter` shows `Choose image` and must not open the picker by itself. Cancelling the native picker keeps the chooser open. Do not save, upload, buy or set a wallpaper.
- Auth pending: signed out, open `prism://shop`. Onboarding appears and Shop stays absent. After the human signs in, Shop opens once. Repeat cold.
- Auth cancel: signed out guest, open `prism://shop`, cancel the provider flow. Shop must not open. Back out of the pushed sign-in screen (or finish the iOS guest path): the destination is discarded, and a later unrelated sign-in must not reopen it. Android has no guest path: report as unavailable.
- Failures: `prism://wallpaper-filter?filePath=%2Ftmp%2Fwall.jpg` opens not-found. Short links (`/l/<code>`) need an approved fixture. An offline failure keeps the link and retries once on reconnect.
- Test encoded identifiers and at least one legacy alias, not a simpler URL.
- Referral links (`/refer/<id>`) can award coins. Use an approved QA fixture only.

## Gotchas

- A `prism://` success proves local navigation only. It does not prove universal or app links, association files, push transport or a store release.
- HTTPS opening depends on the installed app's signed capabilities, the Android certificate, the OS association cache and the deployed AASA and asset-links files on both hosts. Test real HTTPS links separately. If Safari or a store opens, record that. Do not call a `prism://` fallback association proof. A package-targeted Android intent does not prove OS association either.
- Association or Worker edits need a separately approved deploy. Do not deploy from this recipe. `/`, `/privacy` and `/terms` stay website pages.
- Opening a URL does not prove push delivery or inbox handling: they are different adapters. Check the adapter and payload before comparing outcomes.
- Cancelling a provider leaves onboarding active. Leaving a guard's sign-in screen cancels that continuation. Logout and account switches discard old navigation and deferred retries.
