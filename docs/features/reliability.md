# Reliability

## Decisions

- Feed cache: a fetch-more failure returns an error, not a cached page. A failed refresh can still show the cached first page. The "no stale page" rule applies to fetch-more only.
- Sentry drops network noise (`dropNetworkNoise`). Do not report timeouts and socket errors to Sentry.
- The offline check calls only `prismwalls.com` and `firestore.googleapis.com`. Do not add third-party hosts (dummyapi.online, jsonplaceholder.typicode.com, fakestoreapi.com were removed on purpose).
- Remote Config: the splash waits at most 3 s. If the last fetch worked and is under 24 h old, it does not wait.
- A tab re-tap does not scroll to the top. The bottom bar sits above the tab pages, so it cannot reach their scroll controllers.
- A short link that fails for network reasons retries once. Any other failure opens the Not found screen. The app never opens the link host in the browser.
- Session ended: if the app starts with no Firebase user while the saved state says signed in, it resets to a guest without a sheet. If the session ends while the app runs, both platforms show the session ended sheet. Android shows it over the welcome screen.
- First username: sign-in waits 8 s for it at most. If the claim fails or is slow, the user stays signed in with no username, and the app asks again at the next start or resume. It reads the profile first and keeps a name it finds there. The server also names a new account by itself. Only a refused account (`failed-precondition`, `unauthenticated`) stops sign-in.
- Notification channel importance changes reach new installs only. Android keeps the importance of an existing channel.
- Notification pre-prompt: "Not now" does not mark the prompt as done. Only one startup sheet shows per session.
- Non-fatal handlers track `app_error`, not `AppCrashFatalEvent`.

## App Tracking Transparency (iOS)

- iOS shows the ATT prompt only while the app is active and no other system prompt is open. It shows it once.
- The app asks on every scene or app activation while the status is `notDetermined`. A request made too early is dropped by iOS, so the app waits for the scene to be `foregroundActive` and never asks on top of an alert.
- Ads, UMP, Analytics ad consent and the push prompt wait for the final answer. Without it, no ad loads and the next ad tries again.
- Google's consent form (UMP) waits until a first run leaves onboarding. ATT does not wait: the App Review note promises that it shows a moment after the first launch.
- Without consent, ad requests set `nonPersonalizedAds: true`. Android has no ATT.
- Info.plist turns off Analytics ad storage, ad user data and ad personalization by default. A later change in Settings applies on the next launch.
- The App Review note is in `docs/development/app-review-att.md`.

## Field diagnostics

- Events go to Mixpanel and Firebase Analytics. They send no email, no uid and no free text.
- Remote Config key `field_diagnostics_sample_rate` (0 to 1, default `0.05`). `0` turns off jank and resume. Wall open failures are always sent.
- Set the key in the console after a release. `0` stops sampling.
- Sentry covers part of #551: iOS App Hang (release only, 2 s) and Android ANR (5 s). It has no per-screen frame stats because `enableAutoTransactions` is false.

How to read them:

- Jank, Mixpanel Insights: event `field_jank`, filter `screen`, sum of `slow_frames` and `frozen_frames` over sum of `frames`, break down by app version and `screen`. Compare `build_p90_ms` (Dart) with `raster_p90_ms` (GPU).
- Wall open failures: event `wall_open_failed`, break down by `entry` and `error`. For #557, filter `entry` = `home`, look at `home_tab`, `id_kind` and `fallback_ran`. Open the wall by `wall_id` to check its document.
- Resume stalls: event `resume_stall`, p90 of `first_frame_ms`, count where `longest_task_ms` is set, break down by `background_s`.
- Hard freezes, Sentry Issues for project Prism: `error.type:ApplicationNotResponding` (Android) and `error.type:"App Hanging"` (iOS).

## Limits

- The Swift badge code and the UMP form need a device to confirm. The Swift code was not compiled here.
- No automated test covers the iOS badge clear or the push tap try/catch path.
- The offline banner exists only on the Home tab.
- The Prism feed repository sets no timeout of its own.
- `flutter_cache_manager` is pinned to `>=3.4.8 <3.5.0`. Version 3.4.1 did not delete evicted, expired or cleared files. Avoid `3.5.0+` until its image resize changes are reviewed.
- A cached file can be deleted at any time: by the limit of its cache, by age or by Clear cache. Never store a path into `libCachedImageData`, `prism_images`, `prism_full` or `prism_live_videos`. Resolve it again, or copy it (`OfflineAssetStore.retain`).
- The limit of a cache does not delete files used in the last day, and it deletes at most 100 files in one pass. A day of heavy browsing can go over it.
- `deleteUntrackedCacheFilesOnce` runs once after the first frame. It deletes the files that 3.4.1 left behind: those without a row in the cache database.
