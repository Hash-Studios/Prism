# Wallpaper detail

## Decisions

- **Set** and **Download** have the coin or ad gate (`set-wallpaper.md`). The Position studio is free. Only Prism wallpapers can be premium.
- The action row shrinks to 44 point targets at most (`WallpaperActionBar`). When it needs more room (large text, a price, a long language), Download and Set or Save move to a second line.
- When a signed-in user opens a Prism wall that needs a grant, the app sends one empty `OPTIONS` request to `resolveOriginalAccess`, at most every 10 minutes. It wakes the server before the first tap. In the server logs, these 204 rows are not saves.
- A streak-only wall (`isStreakExclusive`) has no server path that grants its original, not even to a streak holder. The detail shows one line in place of Set, Save, Download, Edit, Watch set, Desktop and Make it live. A copy that is already on the phone still works. When the server gets a grant for streak holders, change `_withheld` in `wallpaper_detail_screen.dart`.
- The app never shows an email as the creator. A title that is empty or looks like an email reads "Wallpaper by Prism creator". Raw error text never shows on a load error.
- "Set N times" shows from 5 sets on and is hidden when the read fails.
- Tinted downloads: each colour is its own purchase. A finished tinted download is remembered under `variant.identityOf(url)`, not under the wallpaper link. The identity is a plain file name `<base>_<key>.png`. Characters outside `A-Z a-z 0-9 . _ -` become `_`, because a decoded `#` or `?` would start a fragment or query when the name is parsed again. The base is cut to stay within the 200 bytes the native side accepts.
- A tinted file opened from Library > Downloads is treated as that variation (name ends `_tint-<rrggbb>`), so Download copies the tinted file, not the original.
- The tint blends in HSL and the hue takes the short way round (`lerpHueTint`), so it never fades through grey.
- Clock text colour is measured on the tinted 32 px sample, so it reads on the hue the user sees.
- Recommendations: the ranker reorders inside each page of 24 and does not change the query, page size or cursor, so there are no new reads. Flag: Remote Config `feed_ranker_x2026_enabled`.
- Related walls come only from the wall's own category or tags. A wall with neither gets Discovery, never an invented match.
- Each visit owns its page cursor in memory under a `detail:` key. Wallhaven and Pexels pages of a visit are never written to the durable feed cache.
- On a phone the card spans the screen and runs up behind the status bar. A narrower card (tablet, landscape phone) keeps its four corners and starts under the bar.
- While the wall is behind the status bar, the status icons are white on a fixed dark shade. A colour picked from the wall does not work, because one wall can be white on one side and dark on the other. The Android navigation bar icons follow the page, not the wall.
- Full screen shows the wall behind the lock screen clock, date, widgets and buttons (`LockScreenTryOn`). A swipe shows the next wall the same way. A pinch hides the clock, so the user can inspect the picture. The clock colour comes from the thumbnail that is already on the phone. It is black or white, whichever reads better on the part of the wall behind the date and clock (`lockClockArea`), with the shade that white text gets. A wall with both very light and very dark parts behind the clock can still be hard to read. The Preview screen keeps its older rule, the average of the whole top third, because it uses one colour for its Lock, Home and folded views. So the two can differ on the same wall. It is a mock: the phone's own clock style can differ.
- On a wall with colour variants a tap shows the next colour, so a tap does not open full screen there, and the one-time hint "Tap to see it on your lock screen" waits for a wall without variants. Full screen still shows such a wall when the user swipes to it. Open question for the owner: should a tap open full screen on these walls too, with the dots as the way to change the colour?
- The line under the title says what the size means on this phone. "Sharp on your screen" shows only when the wall fills the screen with no enlargement. "Low resolution for your screen" shows when it needs more than 25 %. Between the two, only the size shows.
- The detail card tap toggles immersive mode. It used to cycle the tint. Immersive ends on route close, a route or sheet on top, or app hidden or paused. A short "inactive" state such as Control Centre does not count.
- Immersive: pinch zoom up to 4x only while immersive, because outside it the card is part of a scrolling page. On iOS the edge swipe back is off while immersive. The clock preview keeps the system status bar on purpose, because a real Lock Screen shows it.
- `PressScale` sets no filter quality, because that would drop the blurred backdrop of any glass inside it. Round buttons scale themselves, so the screen wraps only the Set pill, the Save pill and Favourite. A button never scales twice.
- Guests who tap Report get the sign-in sheet, and the report sheet opens again after sign-in.
- The iOS preview Home view has no dock by design.

## Limits

- "Set N times" needs the deployed `recordWallpaperAction` function and the Firestore read of `wallpaper_stats`. Guests are not counted.
- "Sharp on your screen" and the low-resolution note use the stored size. They cannot tell a true original from an enlarged copy.
- The low-resolution note uses the stored size. It can be wrong when the server data is wrong.
- Pexels walls have no tags, so their grid is always Pexels Curated. For a Pexels wall only creator taste changes the order.
- More like this still queries only the category (Prism) or the first tag (Wallhaven).
- While the Live chip fades, its glass shows the tint without the blur until fully visible.
- The first tinted Set, Download or Edit can take a moment, because it renders the full image. The same colour on the same wallpaper reuses the file.
- The full-image preview decodes at screen width times pixel ratio, capped at 2160 px. The palette comes from a 64 by 64 copy of the thumbnail.

## Open checks

- Ranker weights and the 5 and 15 coin download costs are not diffed against `feed_ranker` and the economy defaults.
