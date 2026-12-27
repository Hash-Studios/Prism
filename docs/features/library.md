# Library: Favourites, Folders, Downloads and History

## Decisions

- The Library has no premium or coin gate.
- The heart sends the state it will show (`toggleRequested(wall, desired: !isFavorite)`), so a stale list cannot turn a save into a removal.
- Long press does not start multi-select on a normal Favourites tile. Use **More favourites actions** > **Select**.
- Pinned favourites: max 12 (`maxPinnedFavourites`). Pins are an optional `pinnedAt` timestamp on `usersv2/{uid}/images/{id}`. Removing a favourite loses its pin. Undo brings the wall back unpinned. Folder items never store `pinnedAt`.
- **Clear all favourites** reads the server list first and clears what the server holds, not the device list. If that read fails, nothing is removed.
- An offline save writes the local heart first, waits at most 8 seconds for Firestore, then reports success and lets the SDK queue the write.
- Guest favourites: adding one needs an account. A guest can still see, share, export and remove the favourites an older version kept on this device. The merge at sign-in keeps the server doc when the account already has the wall.

## Deploy order

- Deploy the Firestore rules before a build that writes `pinnedAt`. The `validFavourite` rule allows `pinnedAt` only as a timestamp: `firebase deploy --only firestore:rules --project prism-wallpapers`.
- Older app versions ignore `pinnedAt`. An older client that saves the same favourite again writes the doc without it, so that wall loses its pin.

## Traps

- `DownloadedWallIndex.has(link)` says a link was downloaded before. The file may be gone, so a caller that charges for a download must also check the file list.
- A snapshot from the local cache with no items is ignored. A cold cache must not wipe the hearts. Only an empty snapshot from the server counts.

## Limits

- The Favourites query has no limit and no pagination. It loads every favourite in one read.
- The guest list keeps at most 200 walls and drops the oldest. A guest who never signs in loses the list when the app is removed.
- An offline save shows as saved at once. If the user clears the app data before the network returns, the save is lost.
- The guest merge cannot see server docs missing from the device cache when offline. It then writes the guest doc over a server doc with the same wall id. The wall data is the same.
- Downloads sort uses the file modified time, not the download time. A file copied back keeps its old time. The sort choice is not saved.
- Downloads delete runs one file at a time through the host API.
- The Offline chip trusts the connectivity check, which runs every 20 seconds, so it can lag.
- **Export favourites** has no import.
- The Folders tab has no pull to refresh, sort, search or multi-select.
- The History tab removes a row by long press only, and does not show a wallpaper's source.
- Downloads has no **Favourite** action for a selected file.
