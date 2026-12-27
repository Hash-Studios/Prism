# Folders: private, public and shared

## Decisions

- Folders start private. Public folders are free. A viewer opens each wall through the normal detail page, so the Pro, Drop and streak gates stay in effect.
- Public data is a server projection, never a copy of private docs, and never holds the raw `url`. A folder or item is projected only if the owner is open and the wall passes the free gallery gate (`review == true`, protected original, not streak exclusive, not drop reserved, not in a drop, not in a premium collection). Premium walls do not show in public folders.
- Wallhaven and Pexels items stay private, because the client writes their thumbnails.
- Making a folder private removes its followers. Making it public again starts at 0 followers. The Make public dialog tells the owner that shared links keep their preview.
- A short link keeps the name and image it had when made. After the folder goes private or is deleted, the preview still shows them.
- Android has no guests. On iOS a guest can open public folder links but must sign in to follow.
- Daily pushes: folder digest 13:00 local, follow digest 19:00, so one user never gets both at once. The folder digest has one image, because the daily gallery cap allows one gallery push a day and Wall of the Day or Drop owns it.
- Reports: 3 different reporters with accounts older than 7 days hide the whole folder (`moderationHidden`). An open report removes a folder from discovery at the next job run but leaves it public.
- Prism has no suspension state. A disabled Firebase Auth user counts as suspended at the next sync, follow or digest. No event starts a sync when Auth disables a user. A moderator can hide folders at once with `setFolderHidden`.
- Editors: max 10. An editor can add and remove walls and manage sections. Only the owner renames, makes public, invites, removes people, deletes, and uses auto-rotate and iOS Shortcuts rotation. A private shared folder is visible only to its members.
- Invites: one-time, 10 characters, valid 7 days. A blocked caller or a closed account gets the generic unavailable status, never a status that reveals the block. `folderCreatedAt` binds an invite to one folder generation.
- Shared folder pushes: a burst waits 10 minutes after its first add, one push per folder per hour, never covering a member's own adds or blocked users. Copy is English for now (recipients can be on a build without native keys).
- Deleting an account: the user leaves every folder they edit and the invites they made are deleted. Walls they added stay. When an owner deletes their account, each folder they own is deleted with all items, including editors' items.
- Two editors who block each other both stay in the folder.
- Smart folders: server-filled from rules, 1 to 3 rule kinds (AND), up to 6 values per kind (OR), max 20 per user, max 500 items. Private by default, can be made public. They cannot be shared for editing, have no sections, and cannot be edited by hand. They hold only gated walls, also for a Pro owner. `smartRules` and smart items are server-only.
- Smart folder fill is bounded: 300 followed creators and 1,000 scanned walls per anchor chunk. The globally newest 100 matches are not guaranteed beyond those bounds. Adds are transactions that recheck the live wall, rules and follow edge, so a late or out-of-order event cannot add a wrong wall. There is no global candidate cap, since a cap would skip matching folders.
- A blocked creator in a Creator rule still adds walls. Remove the rule to stop it.
- Sections: up to 20 per folder, name 1 to 40 graphemes (the rules cap 160 UTF-16 units and cannot count graphemes). Stored in the folder doc, not a subcollection (about 11 KB at the cap). Deleting a section writes only the folder doc. Items keep their old `sectionId`, which reads as Unsorted. Concurrent edits: last write of the list wins. Section names are not translated. A wall is in one section only. Auto-rotate from one section is not built (needs a new source in the settings, picker and Android worker).
- "Suggest sections" runs on the device, with no AI call. The mood rules there are a copy of `functions/src/wallMoods.ts` in `lib/features/moods/domain/wall_mood_rules_data.dart`. `wallMoodRulesParity.test.ts` fails when they differ. To rewrite the copy, set `UPDATE_MOOD_RULES=1`.
- Discover: a folder is listed only with 8 or more public walls, a clean name (`publicFolderName` and `hasBlockedWord`, English words only), an owner account 7 or more days old, no open report, and not hidden from discovery. `discoveryEligibleAt` lives on the private folder, so private then public again does not make a folder new again.
- Discover signals: the owner never counts. One account counts once per folder and signal in 7 days. Accounts under 7 days do not count. Folders that cannot be listed do not count, so their score cannot push eligible folders out of the scan. No daily cap on how many different folders one account can signal for. This was a product decision on 2026-11-09.
- "Like your saves" ranks on the device and sends nothing about the user. Each older save counts 0.95 times the one before. "General" counts 0.
- Save all: premium walls are for Pro users only (a user without Pro can still buy one premium wall on its own page). Free saves (welcome and daily) go to the first walls in folder order. There is no batch mode in the coin gate or in `resolveOriginalAccess` (it takes 1 or 2 `set` items), so Save all calls them once per wall, one charge at a time. Planned-free walls finish before any paid wall starts, so a faster paid request cannot take the grace promised to a slower free wall. Each call sends `maxCoins`, to `resolveOriginalAccess` or `spendCoins`. If the server asks for more it charges nothing and the wall fails with "price changed".
- Save all on Wallhaven and Pexels walls (owner's private folders only): the app downloads the file first with no charge, then spends coins through the gate, then saves. If the save fails the gate requests a refund. An unconfirmed refund stays in pending recovery and blocks another charge for the same wall until it settles.
- A Prism wall that is charged but not saved keeps its grant for 5 minutes. In that time Retry failed does not charge again. After 5 minutes a new save charges again.
- Before the first charge, Save all asks for Photos or storage access. If refused, nothing is charged.
- The Save all `FolderSaveBloc` is an app-wide singleton, one save at a time, at most 3 walls at once. If the app is killed, the save stops. Saved walls stay. Pending download recovery returns coins for a Wallhaven or Pexels wall that did not save, 2 minutes after the charge. Tap Save all again to finish. The plan skips walls already in Downloads.
- On a public folder, Save all uses the projected walls, so a follower gets only walls they can open.
- On iOS the Save all album needs full Photos access. Limited or add-only access saves to Photos with no album. On Android files go to `Pictures/Prism/<folder name>` (name at most 60 characters).
- Save all does not save Drop walls the user unlocked. Save those from their own page.
- The shared-folder and "New in" pushes need the R2 secrets for the share image. Functions that render it run with 512 MiB.

## Limits

- Wallhaven and Pexels spending has no server-side price cap. If the price changes after planning, a spend above the plan's cap stops the save and attempts a refund. Preventing the first debit needs a backend change.
- A wall that becomes eligible again (for example approved after a hold) shows in a public folder at the next sync of that folder.
- Only walls approved after the smart folder deploy have `smartWallKeys`. Older walls need the backfill `functions/src/scripts/backfillSmartWallKeys.ts`. Until it runs, a new smart folder finds only new walls.
- A new follow does not add the creator's older walls to a smart folder. Edit the rules to fill again.
- Discover starts empty. Signals count from the functions deploy (follows) and the app release (opens and saves).
- Public folders that had 8 walls before the deploy get `discoveryEligibleAt` at their next header refresh. Until then they are not new.
- One open report removes a folder from discovery until an admin reviews it. A false report hides a good folder for up to a day.
- Discover lists change once a day. A follow count can be a day old. The server lists do not know who blocked the viewer. A folder whose owner blocked the viewer shows on the card, and the folder page shows the private state.
- The web `/folders` page is edge cached, so a hide reaches each edge in about 10 minutes.

## Discovery cost (caps behind `DISCOVERY_LIMITS` in `functions/src/folderDiscovery.ts`)

Most reads for one `computeFolderDiscovery` run at 50,000 public folders:

| Step | Reads |
|---|---|
| `folderStatsDaily` for 7 days | at most 50,000 (cap, with a warning) |
| Headers of scored folders, 100 at a time until Trending is full | at most 1,000 |
| New folders query | at most 300 |
| Open report check, 1 query per candidate | at most 1,300 |
| Traits: 12 items and 12 walls per listed folder | at most 1,440 |
| Owner profiles | at most 60 |
| Final transaction | at most 60 |
| **Total** | **at most 54,160, 1 write** |

Owner accounts use Auth `getUsers` (at most 13 calls of 100). Smart folder cost estimate at 10,000 smart folders: a wall whose anchors select 200 folders reads 200 index entries, not all 10,000.

## Deploy orders

No backfill is needed for public folders, because every folder starts private. The new rules accept every write that shipped clients make, so rules can go before functions. Run `make functions-env` before function deploys: a new function gets its plain env vars (`R2_PREVIEW_BASE_URL` and the R2 buckets) only from `functions/.env`. Without them no wall passes the preview check.

### Public and shared folders

1. Rules and indexes: `firebase deploy --only firestore:rules,firestore:indexes --project prism-wallpapers`. Wait until these are built: `publicFolders` (`ownerId` ASC, `updatedAt` DESC), `folders` (`memberIds` CONTAINS, `updatedAt` DESC), the `followedFolders.folderId` collection-group field, the `items.wallpaperDocumentId` collection-group field.
2. Functions. New: `setFolderPublic`, `setFolderFollow`, `setFolderHidden`, `sendFolderDigests`, `onWallPublicGateChanged`, `createFolderInvite`, `getFolderInvite`, `joinFolder`, `removeFolderMember`, `leaveFolder`, `sendFolderActivityPushes`. Changed: `onFolderWritten`, `onFolderItemWritten`, `projectUserProfile`, `deleteAccount`, `blockUser`, `submitContentReport`, `onContentReportCreated`, `sendFollowDigests`.
3. Cloudflare Worker `infra/cloudflare/worker` (accepts the `invite` query on folder links).
4. App release.

### Sections

1. Rules: `firebase deploy --only firestore:rules --project prism-wallpapers`. No new index.
2. Functions: changed `onFolderWritten`, `onFolderItemWritten`, `buildWebCatalog`.
3. Worker (folder page groups).
4. App release.

### Smart folders

1. Rules and indexes. Wait until built: `smartWallKeys` (`keys` CONTAINS, `createdAt` DESC) and the `items` collection-group index (`wallpaperDocumentId` ASC, `smart` ASC).
2. `make functions-env`. Without `R2_PREVIEW_BASE_URL` the trigger and fill fail and retry, but do not delete data.
3. Functions. New: `previewSmartFolder`, `createSmartFolder`, `updateSmartFolderRules`, `onWallSmartFolders`, `onSmartFollowWritten`. Changed: `onFolderWritten`, `createFolderInvite`, `deleteAccount`.
4. Backfill, only with the owner's OK. Dry run: `cd functions && npm run build && R2_PREVIEW_BASE_URL=<value> node lib/scripts/backfillSmartWallKeys.js`. Then the same with `--apply`.
5. App release.

### Discover folders

1. Rules and indexes. The rules add only a read rule for `folderTrending`. The indexes add TTL policies on `folderStatsDaily.expireAt` and `folderSignalRate.expireAt`. No composite index is new.
2. `make functions-env`.
3. Functions. New: `computeFolderDiscovery`, `recordFolderSignal`, `setFolderDiscoveryHidden`. Changed: `setFolderFollow`, `setFolderPublic`, `setFolderHidden`, `onFolderWritten`, `onFolderItemWritten`, `onWallPublicGateChanged`, `onContentReportCreated`, `deleteAccount`, `projectUserProfile`, `blockUser`, `buildWebCatalog`.
4. Run `computeFolderDiscovery` once from Cloud Scheduler.
5. Worker for `/folders` and its app link.
6. App release.
