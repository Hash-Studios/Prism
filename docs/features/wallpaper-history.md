# Wallpaper history

## Decisions

- Three lists: applied history (local only), synced history (account copy, restores on a new phone), recently viewed (device only).
- On iOS the first list is **Downloaded**, because the user cannot set a wallpaper there. The Settings row shows on Android only.
- The **Current** badge shows what Prism set last. It cannot see changes made outside Prism.
- A view counts after 2 seconds on screen (`viewDwell`), or on preview, set, save or download. A wallpaper swiped past quickly does not count.
- Recently viewed stores only the public thumbnail URL. No original URL, no signed link.
- Synced history writes only on a set or download, never on a view. Local files do not sync. The 500 cap is a client rule, because Firestore rules cannot count docs.
- A signed-in clear reads the account first. If offline, nothing is cleared.
- A synced row from another device has no **Set again**, because it has no local file.
- The Position studio sets a rendered copy but records the original wallpaper, so a set again works.
- The editor, quick tiles, auto-rotate and live wallpapers do not write history.
- Sign out clears the device copies. The account keeps the synced history. Each list also stores the account it belongs to (`OwnedHistory`), so the next person never sees it when the phone could not clear it. A guest's list goes along to the account they sign in to. A list from before 2026-12-28 has no owner and stays visible until the next set, download or view stores one.
- "Pick up where you left off" shows only views from before the app opened, only on a returning session (`AppSessionTracker.sessionNumber > 1`), and only with 4 or more wallpapers.

## Limits

- If a Prism wallpaper URL stops working, the thumbnail shows a plain placeholder and a set again can fail.
- The History tab does not show a source label, although the item stores one.
- A row is removed with a long press only. No swipe action.
