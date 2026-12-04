# Home widgets (Android and iOS)

## Rule dependency (do not break)

- Both widgets (Android and iOS) read `wall_of_the_day/current` and reviewed `walls` with no sign-in. If either read rule is changed to signed-in only, both widgets stop showing new walls. Change both widgets before you tighten that rule. No rules smoke case guards this yet.

## Android

- The widget reads the Wall of the Day from the Firestore REST API with the `project_id` and `google_api_key` string resources. A local build without `google-services.json` has neither, so the widget uses the cached URL (`flutter.quick_tile.wotd.url`).
- Each REST call sends `X-Android-Package` and `X-Android-Cert` (SHA-1 of the signing cert, uppercase hex), so it works when the API key is limited to Android apps. `res/raw/keep.xml` keeps the resources in release builds.
- A protected wall shows the preview (`original_url` is empty). "Set" on a protected wall opens the app at the wall, because there is no public original.
- "Set" changes the home screen wallpaper only, not the lock screen.
- Android and the launcher decide when the widget updates. A launcher can run it later than 3 hours, mainly with battery saver on.
- Streak widget: the midnight alarm is inexact (`AlarmManager.setWindow`, `RTC`, never wakes the phone). On Android 12 and later the window can be 10 minutes, so the ring can empty up to 10 minutes after midnight.
- Streak widget: it shows the last snapshot the app wrote on this phone. A claim on another device shows after Prism opens here.
- Day change test recipe: seed a fake "yesterday" cache key and image, then force `APPWIDGET_UPDATE` as root (`adb root`, `am broadcast -n com.hash.prism/.WotdWidgetProvider`). Offline, the widget keeps the cached image. Online, it fetches today's wall.
- Device proof: Wall of the Day widget on API 36 emulator, 2026-10-29. Streak widget on API 36 emulator, 2026-11-13. The Streak widget signed-out state is not checked on a device.

## iOS

- The widget needs `GoogleService-Info.plist` in the app bundle. Without it the widget shows the cache only.
- The widget downloads `wallpaper_thumb` only, never the original, and decodes at the widget's pixel size. This keeps the extension under its memory limit and WidgetKit's image size limit.
- iOS decides when a timeline reload runs. The 03:40 UTC reload can come late.
- The streak widget shows the last snapshot the app wrote. A claim on another device shows after Prism opens here.
- Checked on the iOS 27 simulator on 2026-10-27 (all sizes, tinted mode, Lock Screen widgets, taps, guide). Not checked on a real device.
- Open check: `wall_of_the_day/past_picks` is meant to be public read with no client write. No rules smoke test covers it yet (`tool/firestore_rules_smoke.mjs`).
