# iOS Shortcuts

## Owner setup: shared shortcut

Do this after a TestFlight build has this feature.

1. Open the TestFlight build on an iPhone with iOS 16 or later.
2. In Shortcuts, make a shortcut. Add "Get Prism Wallpaper" with Source set to Rotation folder.
3. Add "Set Wallpaper Photo" with Show Preview turned off.
4. Name the shortcut exactly "Prism Wallpaper".
5. Share it as an iCloud link. Copy the link.
6. In Firebase Remote Config, set `ios_shortcut_link` to the link. Publish.
7. An empty or non-`https` value hides the iCloud button. The guide then shows the manual steps.

## Limits and Apple behaviour

- iOS 16 or later. The App Intents API does not exist on iOS 15.
- Prism cannot set the wallpaper on iOS. Apple's "Set Wallpaper" action does that, and the user must add it.
- Run-confirmation controls depend on the Shortcuts version. If "Ask Before Running" appears, turn it off for automatic runs.
- iOS decides if and when an automation runs.
- Wall of the Day needs today's downloaded original. A previous day's download cannot supply the new daily pick.
- "Random favourite", "Rotation folder" and "Folder" use the list or snapshot Prism last wrote. Open Prism once after changes on another device.
- Favourites and folder snapshots are capped at 200 walls per list (50 folders).
- The action fails for an image over 40 MiB.

## Proof

- The iOS 27 simulator flow was checked on 2026-10-25. The action was discoverable and returned the expected missing-original error.
- Not verified: successful original output, an enabled trigger, wallpaper application.
