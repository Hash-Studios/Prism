# Feature hints

## Why these 8

- Folders, smart folders and sections are new and hidden behind a hold or a menu. Users who save walls get the most from them.
- The dots, photo search and From your photo are visible but small. A user can see them many times and not know what they do.
- Follow and Live Photo bring users back: a daily push, and a Lock Screen that moves.

## Candidates not taken

| Candidate | Reason |
|---|---|
| Day and night | The control is in the hold menu and in Settings. A hint needs a control that is on screen. iOS needs Shortcuts. |
| Open on computer | The row is already in the share sheet the user opened. A hint there sits on top of a sheet. |
| Share to Prism | The entry is the system share sheet. Prism has no control to point at. |
| One-handed controls | The only control is in Layout settings. A user there already looks for it. |

## Decisions and traps

- The Live Photo hint is iOS only, because its button is iOS only. Guests get no Save to folder hint.
- The callout is an `OverlayEntry`, not an `OverlayPortal`. An `OverlayPortal` can empty the iOS accessibility tree (see `packages/prism_design/lib/src/components/prism_slider.dart`).
- On the iOS Set screen there is no room under Live Photo. The bubble sits above it, over Save to Photos, until the user taps it.
- The dots hint attaches to `VariantDots` (the "N variants" row), not to the accent colour row.
- Hint records do not sync with the account. A sync with the layout preferences needs a Firestore rules change.
- To measure a hint, compare the feature event rate for users with `hint_shown` against users with no hint.

## Remote Config (console only)

These keys are not published. Add them in the Firebase console when needed.

- `hints_enabled`: `false` or `0` turns off all hints. Not set means on.
- `hints_disabled_ids`: comma list, for example `photo_fit,live_photo`.

## Device proof

- Android emulator (2026-11-13, signed in): the Save to folder hint showed on wall detail under the heart. The smart folder hint showed in the 2026-11-10 accessibility pass.
- The other Android hints are not checked on a device. The budget allows one hint a day, and the run found no wall with a variant group.
- To see the dots hint: fresh install, open the app 3 times, open a wall with colour variants. Use Reset tips in Settings to see it again (the budget allows one a day).
