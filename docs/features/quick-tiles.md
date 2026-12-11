# Quick tiles

## Decisions and limits

- Quick tiles are Android only. No Pro gate.
- If the user closes the shade, the tile finishes the work that runs. If Android kills the Prism process, the work is lost. A fix needs WorkManager, which is a new dependency (owner approval needed).
- The Wall of the Day tile needs the app to cache the URL first. Open Prism once a day.
- The Random Favourite tile needs a signed-in user with favourites.
- The Pexels tile needs the Pexels key. Prism writes it to the preferences when it caches a URL (`persistPexelsApiKey`).
- Protected walls have no public original. The tile sets the downloaded original (key `wotd:<wall document id>`, same as iOS). If none exists, it opens Prism at the wall through `quick_tile.wotd.open_link`. It opens only links that start with `prism://share?`.
- `WallpaperTileService` is the shared base class, not a fourth tile.

## Device proof

- Emulator, 2026-10-29, API 36. Add and tap tiles with `cmd statusbar add-tile` and `cmd statusbar click-tile`.
- A toast shown while the shade is open is hidden by the system. It shows after the shade closes.
- Shuffle shows unavailable ("Open Prism to set up") until the Quick tiles screen seeds a category.
