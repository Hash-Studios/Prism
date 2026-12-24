# Themes

## Decisions

- The accent contrast fallback limit is 1.5, not 3. Four stock dark themes (Pepper, Steel, Sky, Jungle) use accents below 3:1 against their own background, and the limit must keep them.
- Outside Winter, the 1.5 limit lets low contrast accents through. The text on the accent always passes. Winter adjusts a user accent to reach 4.5:1 against all Winter surfaces.
- Do not use `PrismColors.onPrimary` (white) on `primaryColor`. In Frost White `primaryColor` is white. Use `onColor(primaryColor)`.
- AMOLED default accent is white. It was black, invisible on black. Older builds stored `0xff000000`. `ThemeRepositoryImpl._readDarkAccent` reads that value on AMOLED as "no custom accent" and writes white back once. A custom accent on AMOLED is never changed.
- Caption and eyebrow text use 72% of `onSurface`. At 55% Rose and Cotton Blue were below 4.5:1.
- Seasonal themes are free, with no `shopItemId`.
- Winter promo starts 2 Dec, one day after the window, because Wrapped launches 1 Dec with its own card and push. Wrapped is always first in the carousel. Where 2 or more cards show side by side (tablets), the Winter card moves to the end.
- An app update before 2 Dec keeps the Winter announcement pending. The first launch on or after 2 Dec writes the inbox item and shows the local push.
- Season end: a user still on a Winter choice made before the end goes back to the saved previous theme, or the default theme (Frost White or Material Dark). A user who picks Winter after the end keeps it. The revert is local and uploads nothing, so if the account still holds Winter, each device reverts again after sync.
- Snow on Home stops with Reduce Motion, Low Power Mode (iOS) or battery saver (Android), while scrolling, and while Home is hidden.
- Diwali (`kDDiwali`) window ends 11 Nov 2026. Spooky (`kDSpooky`) ends 2 Nov 2026. Both themes stay after the end. Winter reverts. No test asserts the Diwali and Spooky bounds or the Winter promo start yet.

## Test clock on a device

Debug and profile builds read `PRISM_SEASON_DATE` as the season clock. The value is a local time `yyyyMMddHHmm`. Time still runs from that point. Release builds ignore it. It is an int define, so it is not a Doppler key.

```sh
make run RUN_ARGS="--dart-define=PRISM_SEASON_DATE=202612312000"
```

Do not change the system clock on a shared device.

## Limits

- The system colour is read only when the Themes page opens. A system wallpaper change shows after the user reopens the page.
- The Kotlin `prism/system_colors` channel was not run on a device. CI compiles it.
- The black AMOLED accent migration was tested with an in-memory store, not on a device.
- Some Android 12 builds from other makers return the same colour for every wallpaper.
- The power state is read only when Home opens and on resume. Turning on battery saver while Home is open stops the snow at the next resume.
