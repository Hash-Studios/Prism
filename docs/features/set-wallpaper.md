# Set wallpaper

## Decisions

- For a Prism wall, Set costs the same as Download. The server prices both (`functions/src/originalAccess.ts`). The Position studio and its Dim control add no cost.
  - A Prism wall uses one of the account's 3 welcome saves (`award.graceDownloads`), then the free save of the day (`flags.dailyFreeSave`, UTC day), then costs `spend.wallpaperDownload` coins. Download and Set share the free saves.
  - A premium wall never uses a free save. It costs `spend.premiumWallpaperDownload` coins, or nothing with a Premium pass.
  - Set charges nothing for Pro, an unlocked creator wall, an unlocked Drop wall, a wall whose original is saved on the phone, and Wallhaven, Pexels and local images. Download still charges for Wallhaven and Pexels images.
- Edit and Make it live cost the same coins, but they never use a free save.
- The Set, Download and Edit buttons show this before the tap: the free saves left, then the coins. A paid Set repeats the price on the Set screen. `originalTapPrice` works it out on the phone only to show it. The server still decides.
- When `originalTapPrice` expects a single-wall tap to be free, the app calls `resolveOriginalAccess` directly with `maxCoins: 0` instead of quoting first. If the server refuses with `price_changed`, the consent sheet opens from that refusal with no extra quote call. Two-wall sets, desktop grants and phone plus desktop sets still quote first.
- iOS does not let apps change the wallpaper. The app saves to Photos and shows a short guide once per session. The button reads **Save to Photos**, and the toast of each later save repeats the steps, then the Depth Effect or Spatial Scene tip. A later save of an AI wallpaper does not repeat them yet.
- The Set button names the saved default target under its label, because that tap skips the Set screen. The free saves left win over the target.
- A failed Set or Download asks the network before it says "offline". iOS reports a lost connection as `unknown`, Android as `unavailable`, and the server uses `unavailable` too.
- Undo knows only the wallpapers that Prism set and recorded. It never promises to restore the system wallpaper.
- Some phones (Xiaomi, MIUI) let only the phone's own wallpaper screen set the lock screen (#545). The app offers **Set with phone** there.
- A `partial-apply` result is not retried with the automatic strategy, so the screen that changed is not lost (#555).
- An apply that takes more than 30 s says "Still setting your wallpaper" with no **Try again**, because the phone keeps setting it (#555).
- The system cropper accepts only a `content://` source. Prism copies the image to the cache folder `wallpaper_crop` and passes a `FileProvider` URI (authority `${applicationId}.wallpaper_crop`).
- **Match accent** changes only Prism's own colours. Android 12 and later already recolours the system.

## Limits

- The button trusts the Downloads index. If the user deleted the saved file outside Prism, the button shows no price, and the coin sheet shows it before any charge.
- Make it live shows its price only in the coin sheet.
- The plugin decides which apply strategies work on a given Android version. Device tests are needed to confirm the automatic retry.
- Some phone makers may reset the other screen when one screen changes. Not confirmed on a device, so the pair flow is not proven there.
- The iOS guide on a real iPhone is not confirmed by an automated test.
- The "Open Settings" action works only where the Dart code sees `PHOTO_PERMISSION_DENIED`: the Download button and the editor save.
- Undo needs history, and history clears on sign out. Quick tiles, auto-rotate and live wallpapers do not write history, so the "previous" wallpaper can be out of date.
- `recordWallpaperAction` needs the deployed backend and a signed-in user. The set count is best effort.
- In Spanish, "Pantalla de bloqueo" goes onto 2 lines in its segment (emulator proof, 2026-11-13).
