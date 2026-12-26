# Verify offline behavior

Prism's offline promise covers bundled content, saved metadata, and originals available on the device. It does not include the entire remote catalog.

## Rules

- An image preview is not proof that the original is saved. A wallpaper action must resolve a readable local original or explain that a connection is required.
- Temporary-cache cleanup must not delete retained originals, drafts, or account-owned changes waiting to sync.
- A successful native photo save and a retained original are separate results. The app cannot waive a later charge without an exact owner-scoped acquisition record and verified original bytes.
- Pre-upgrade download rows do not identify an owner. They never grant a free repeat acquisition to the current account.
- The previous notification inbox was device-global with no owner. It is not imported into an account. Its old cache is not deleted.
- Guest entry: Android does not permit guests (`lib/core/auth/guest_browsing_policy.dart`). iOS is browse-only. A first offline install uses two bundled wallpapers. Bundled wallpapers have no public server identity, so link-only actions use the Prism landing page.
- Offline premium keeps the last known paid capability. It cannot detect a refund, revocation or clock rollback the device has not received. Retained image bytes never grant premium. Spends, rewards, purchases and restores still need server or store acknowledgement. Ownerless legacy auto-rotate pass records grant nothing.
- Draw, Drops and Leaderboard refreshes wait up to five seconds for a server snapshot before the saved fallback. Cached empty SDK snapshots do not erase saved content. Confirmed absence and permission denial can invalidate saved metadata. Private economy reads clear saved state only on confirmed server absence. A permission error keeps last-known passes and inventory.
- Lists of public walls come from a second Firebase app, `publicWalls`, whose Firestore keeps no disk copy (`openPublicWallsFirestore`). With a disk copy, each new query first reads every wall that the phone has cached. So offline these lists fail with `unavailable` instead of an old or empty answer, and the screen must show its own saved copy. A list that has no saved copy sets `keepOnDevice` on its query and stays on the main Firestore.

## Run the automated checks

```sh
make ci CI=true FLUTTER='fvm flutter' DART='fvm dart' TEST_FLAGS='--concurrency=4'
```

`CI=true` uses the hosted CI lint policy. Without Firebase configuration, use the gitignored stub from `tool/write_firebase_options_stub.sh`. Never commit it. If native code changes, also run the Makefile native checks on a supported host. A Flutter test that reads a native source file does not prove the native action works.

## Verify the app on both platforms

The PR owner supplies local and hosted check results. The reviewer supplies iOS and Android device results and before-and-after screenshots before merging. Keep the same theme, accent, screen size, content and scroll position for each pair.

For each journey, prepare the content online, enable airplane mode, force-stop the app, and reopen it. Then reconnect and inspect. Check light and dark themes where the journey changes visibly.

Journeys to cover:

- New install without a connection reaches bundled content without sign-in.
- Home, categories, providers, collections and trending keep saved metadata after a cold restart and failed refresh.
- Deeper feed pages stay browsable without duplicates inside the retained window. Pages outside it are unavailable.
- Search finds known metadata and says the results are local.
- Detail by source and ID falls back to known metadata. A successful missing or moderated response does not revive an old record.
- WOTD and archive: saved picks stay browsable. With a warm cache and unchanged archive pointers, a server refresh must still resolve and prune a newly unavailable wall.
- Set, crop, position, tint, edit, pair, share and photo motion work with a readable original even when its HTTP freshness expired.
- Download of an acquired original reuses verified local bytes with no new charge when the same owner has an exact source, ID and URL acquisition record. Cache bytes alone do not qualify.
- A saved original survives clearing temporary cache. A file deleted outside Prism is repaired as unavailable.
- Favourites and blocks keep local intent across restart. Pending and rejected writes are not shown as server-confirmed.
- Switching account A to B during a slow request shows none of A's private records, notifications or native favourite choices to B.
- Upload draft: the entry offers the current owner's retained draft after restart. Publication still needs internet.
- AI prompt and history stay usable. Generation needs internet.
- Draw, Drops, Leaderboard and acquired passes, inventory and rank restore for the same owner after a cold offline restart. Expired passes grant nothing. Account switch or deletion exposes nothing.
- Auto-rotate, Android tiles and iOS Shortcuts work with prepared local content, with an honest fallback when it is missing.
- Coins, rewards, purchases, restore, deletion and uploads: cached display state never becomes a new server authorization.

Also test an interrupted transfer, a corrupt record, low storage, a failed durable write, repeated taps, late rejection after a newer change, and Wi-Fi without internet. A retained save must not report offline availability before its durable file and record exist.

## Record the proof

Attach the device model, OS version, app build, journey, screenshot pair and result to the PR. Include native action results, not only app screenshots. Mark untested journeys as untested. Unit tests, a successful build, hosted CI and device verification are separate gates.
