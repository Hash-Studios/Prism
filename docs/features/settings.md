# Settings

## Decisions

- Rate prompt: Prism asks with the native Play and App Store card only (`in_app_review`), with no question first. Google and Apple policy forbid review gating and custom review prompts. The card comes 2 seconds after a good moment. Prism looks again after that wait and after the store answers. If the Pro page is open, another prompt has the startup slot, a set or download failed, or the store has no card, it does not ask. It then stores nothing and leaves the slot free, so a later moment can ask, also in the same session. When it asks, the card does not wait for storage or analytics, and an error in either does not stop it.
- Rate prompt spacing is 90 days between asks, because Apple allows 3 asks per 365 days and Play has its own quota.
- `rate_prompt.done` is still read and no longer written. Users who tapped "Yes" in the old flow have it.
- Delete account: `DeleteAccountService` calls `deleteAccount` with a 300 s timeout, because the server deletes in batches.
- Delete account: if the user closes the Google or Apple prompt, nothing else happens and no toast shows. If they had left the progress sheet, an error toast shows.
- Delete account: after 20 seconds the progress sheet can be closed and the deletion keeps running. A toast then reports the result. If the user logged out meanwhile, only stores keyed by the deleted account are cleared: a guest or another account keeps its session, onboarding, guest favourites and history. The stores without an owner are cleared before the sign-out, so a session that starts during the cleanup keeps its data too. When the connection is lost, the toast says that the result could not be confirmed.
- Log out and Delete account are the last rows of the Account group, near the top. The website's `/delete-account` page describes where the row is.
- Export favourites works for guests too, with the favourites saved on the device. It stops if the account changes meanwhile.
- Content switches (anime, AI, sketchy) are saved per device, and the screen says so. `themePrefs` and `layoutPrefs` have closed key lists in `firestore.rules`, so syncing the switches needs a rules deploy.
- Report a problem: logs and device info are on by default only for the Crash/freeze topic. The user's own choice wins. The form says that reports go to Sentry.
- Report a problem: the report has no email address and no user id. `scrubSensitive` runs on every log line.
- Copy: row titles use sentence case. User text says "wallpaper", not "wall". Toasts have no trailing "!". The retry text is "Try again."
- The Wallpaper history row shows on Android only. iOS cannot set a wallpaper from the app, so the list would stay empty.
- Auto-rotate wallpapers is Premium and Android only.
- Clear cache and the cache size cover `libCachedImageData`, `prism_images`, `prism_full`, `prism_live_videos` and `prism_tint`. Clear cache also deletes files without a database row, but not a download that is in progress. The originals in `OfflineAssetStore` stay.

## Limits

- "Download my data" from the server is not built. It needs a new function and a deploy.
- The Data saver switch only saves `lowDataMode`. A screen that does not read `LowDataMode.enabled` ignores it.
- The session count goes up only when something reads `AppSessionTracker.instance.sessionNumber` (profile nudge, rate prompt). A session in which neither runs is not counted.
- Ad privacy choices, the share sheet and the store links were not run on a device.
