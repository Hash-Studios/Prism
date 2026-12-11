# Set wallpaper

## Decisions

- Set is free for all users. The set path has no premium or coin gate. The Position studio and its Dim control are free too.
- iOS does not let apps change the wallpaper. The app saves to Photos and shows a short guide.
- Undo knows only the wallpapers that Prism set and recorded. It never promises to restore the system wallpaper.
- Some phones (Xiaomi, MIUI) let only the phone's own wallpaper screen set the lock screen (#545). The app offers **Set with phone** there.
- A `partial-apply` result is not retried with the automatic strategy, so the screen that changed is not lost (#555).
- An apply that takes more than 30 s says "Still setting your wallpaper" with no **Try again**, because the phone keeps setting it (#555).
- The system cropper accepts only a `content://` source. Prism copies the image to the cache folder `wallpaper_crop` and passes a `FileProvider` URI (authority `${applicationId}.wallpaper_crop`).
- **Match accent** changes only Prism's own colours. Android 12 and later already recolours the system.

## Limits

- The plugin decides which apply strategies work on a given Android version. Device tests are needed to confirm the automatic retry.
- Some phone makers may reset the other screen when one screen changes. Not confirmed on a device, so the pair flow is not proven there.
- The iOS guide on a real iPhone is not confirmed by an automated test.
- The "Open Settings" action works only where the Dart code sees `PHOTO_PERMISSION_DENIED`: the Download button and the editor save.
- Undo needs history, and history clears on sign out. Quick tiles, auto-rotate and live wallpapers do not write history, so the "previous" wallpaper can be out of date.
- `recordWallpaperAction` needs the deployed backend and a signed-in user. The set count is best effort.
- In Spanish, "Pantalla de bloqueo" goes onto 2 lines in its segment (emulator proof, 2026-11-13).
