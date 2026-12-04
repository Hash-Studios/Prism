# Settings

## Decisions

- Rate prompt: Prism asks with the native Play and App Store card only (`in_app_review`), with no question first. Google and Apple policy forbid review gating and custom review prompts.
- Rate prompt spacing is 90 days between asks, because Apple allows 3 asks per 365 days and Play has its own quota.
- `rate_prompt.done` is still read and no longer written. Users who tapped "Yes" in the old flow have it.
- Delete account: `DeleteAccountService` calls `deleteAccount` with a 300 s timeout, because the server deletes in batches.
- Delete account: if the user closes the Google or Apple prompt, nothing else happens and no toast shows.
- Report a problem: the report has no email address and no user id. `scrubSensitive` runs on every log line.
- Copy: row titles use sentence case. User text says "wallpaper", not "wall". Toasts have no trailing "!". The retry text is "Try again."
- The Wallpaper history row shows on Android only. iOS cannot set a wallpaper from the app, so the list would stay empty.
- Auto-rotate wallpapers is Premium and Android only.

## Limits

- "Download my data" from the server is not built. It needs a new function and a deploy.
- The Data saver switch only saves `lowDataMode`. A screen that does not read `LowDataMode.enabled` ignores it.
- The session count goes up only when something reads `AppSessionTracker.instance.sessionNumber` (profile nudge, rate prompt). A session in which neither runs is not counted.
- Ad privacy choices, the share sheet and the store links were not run on a device.
