# Watch sets

## Decisions

- Prism has no watch app and does not detect the watch. The user picks the watch type once and Prism remembers it.
- A set follows the **Download** rules with one coin gate run and one confirm sheet. Watch is free (a crop of the phone file). Phone and desktop are each one Download at the server price. Prism adds no new price and no new server call.
- Wear OS screens are round, but Prism saves a square image. The watch shows the circle in it. Older Pixel and Galaxy watches have slightly smaller screens. A round photo face scales the image, so the difference does not show.
- Apple does not publish the screen corner radius. The mask preview uses 22% of the short side as a guide only. The saved image has square corners.
- Smart crop finds a subject box only from the Spatial Scenes depth map (nearest quarter of the range). No map, a flat map, or a failed load gives the centre crop.
- iOS: no "Prism" album. Add-only Photos access (`PHAccessLevel.addOnly`) cannot read the library, so Prism cannot find or create an album. A full library permission would be needed and Prism does not ask for it. The files are in Recents.
- Partial failures:
  - If the watch file fails to save after the phone file saved, the spend stays, because the phone file was paid and is kept. `download_result` is `failed` with reason `set_save_failed` and the guide does not open.
  - If the desktop save fails, the desktop grant stays open for 5 minutes, so a retry does not charge again.
  - If the user has exactly one grace download left and the set has a desktop version, the phone uses the grace download and the desktop grant needs coins the user did not confirm. Prism skips the desktop file and says so.
  - If another account signs in during the save, Prism saves no more files. The account that tapped keeps what it paid for.

## Guide facts (external systems)

- iOS: only the Photos app offers **Create Watch Face**. Prism cannot add it to its own share sheet. Steps: Photos, tap the image, Share, swipe up, **Create Watch Face**, **Photos Watch Face**, **Add**. Or in the Apple Watch app: Face Gallery, Photos, Choose Photos, select the image, Add. A Photos face takes up to 24 photos.
- Pixel Watch: Pixel Watch app, **Watch faces**, **Add new**, **Photos**, select the image in Google Photos, **Add**, **Save**. A Pixel Watch photo face uses Google Photos, so back up the image there first if it does not show.
- Galaxy Watch: Galaxy Wearable app, **Watch faces**, **My Photo+**, **Customize**, select from Gallery, **Save**.
- The watch app may crop or dim the image. Each face has its own layout and clock.

## Size sources

Sizes are in `WatchFormat` (`lib/features/watch_set/domain/entities/watch_format.dart`).

- Apple Watch 40 mm (324 x 394), 41 mm (352 x 430) and Pixel Watch 456 x 456 come from third parties (Vodafone, newmobile, carrier spec pages, GSMArena). Google gives only the density, 320 ppi.
- Other Apple sizes come from Apple tech specs and compare pages. Galaxy sizes come from the Samsung Galaxy Watch8 spec table.
- Sources:
  - https://support.apple.com/en-us/125093
  - https://support.apple.com/en-us/125095
  - https://www.apple.com/apple-watch-series-12/specs/
  - https://www.apple.com/watch/compare/
  - https://devices.vodafone.com.au/apple/watch-se-3-watchos-26/specifications/
  - https://devices.vodafone.com.au/apple/watch-series-9-watchos-11/specifications
  - https://support.apple.com/guide/watch/customize-the-photos-watch-face-apd501eb33b3/watchos
  - https://support.apple.com/guide/watch/choose-a-photo-album-and-manage-storage-apde3d82be52/watchos
  - https://developer.apple.com/forums/thread/661196
  - https://support.google.com/googlepixelwatch/answer/12662644
  - https://support.google.com/photos/answer/12776450
  - https://www.gsmarena.com/google_pixel_watch_4-14088.php
  - https://www.samsung.com/sg/support/mobile-devices/how-to-change-watch-face-for-samsung-galaxy-watch/
  - https://news.samsung.com/global/samsung-galaxy-watch8-series-ultra-comfort-from-sleep-to-workout

## Unconfirmed

- Whether a share sheet from another app ever shows **Create Watch Face**. No Apple page says so. Not checked on an iOS device.
- Pixel Watch pixel sizes from Google.
- The Apple Watch corner radius.

## Later: a watch app

A native watch app could put the image on a face with no steps, send new walls daily, and know the exact watch.

1. Wear OS first. A Watch Face Format face with a photo slot, filled by the Data Layer API from the phone app. No code runs on the watch face.
2. watchOS: a small app with a complication and a gallery. watchOS does not let third-party apps make full-screen photo faces, so the face stays a Photos face.
3. Both need store review and a new build target. Measure `watch_set_saved` first. Build the watch app only if many users save sets.
