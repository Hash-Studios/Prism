# Prism Place

The code is in `functions/src/place.ts` and `lib/features/place/`.

## What it does

Prism Place is one shared pixel canvas for all Prism users each week. A signed-in user places one pixel at a time. Each placement starts a cooldown, which is the wait before the same user can place again.

When the week ends, the server freezes the canvas. A frozen canvas accepts no placements. The server makes a final wall image of 1440 x 3120 pixels. This size fits a 19.5:9 QHD+ screen. Each canvas pixel becomes a 16 by 16 block, using nearest-neighbor sampling. Nearest-neighbor sampling copies the closest source pixel and does not blend colours.

The final wall shows in the Drops screen. Contributors get the "Pixel Artist" badge. They can use "Find my pixels" on the final wall.

## Flags

Remote Config is the Firebase service that sends settings to the app. Both flags are off by default. A missing or unreadable value means off.

| Flag | Effect |
|---|---|
| `prism_place_enabled` | The app shows the Home card, the Drops section and the Place page. The server accepts placements and opens a canvas each week. With the flag off, the app makes no reads and sets no listeners. |
| `prism_place_push_enabled` | The server can send one push when the final wall is ready. |

The push goes to the `drops` topic. It sends at most one push for each canvas. The 6-day gap counts only sends that the server recorded as successful. If the send fails, the server does not try again for that canvas, because a failed send may still have reached some phones. It records `pushFailedAtMs` on the canvas. Such a send does not start the 6-day gap, so in that rare case the next canvas can push sooner.

## Data

Firestore is the Firebase database. A week key is the ID of the canvas for one week. The canvas is 90 x 195 pixels, which is 17,550 pixels. It uses 24 fixed colours, stored as the letters `a` to `x`. Index 0, which is white, means blank. The canvas has 15 bands of 13 rows each. A band is one strip of rows. A chunk is the Firestore document for one band, with 1,170 pixels.

| Path | Holds | Read by |
|---|---|---|
| `placeCanvases/{weekKey}` | Status (`open` or `frozen`), start and end times. After the freeze, the final pixels, wall and thumbnail URLs, contributor count and placement count. | Anyone |
| `placeCanvases/{weekKey}/chunks/{0..14}` | `base`: 1,170 letters. `d`: pixels placed since the last compaction, as offset to letter. An offset is the position of a pixel in its chunk. | Anyone |
| `placeCanvases/{weekKey}/owners/{0..14}` | Offset to user ID of the last placer. | Server only |
| `placeCanvases/{weekKey}/snapshots/{hour}_{chunk}` | Hourly copy of a chunk and its owners. The freeze deletes these for its canvas. | Server only |
| `placeUsers/{weekKey}_{uid}` | Time of the next allowed placement (`nextAtMs`), count, last request. | The owner |
| `placeBans/{uid}` | A ban that an admin writes. | Server only |
| `placeRollbacks` | Audit log of rollbacks. | Server only |
| `placeState/push` | Global 6-day push rate-limit state. | Server only |

The server writes every document. The rules refuse all client writes to Place collections. The app listens to the 15 chunk documents with one query listener. A listener is a live connection that sends each change to the app.

## Placing a pixel

The app calls `placePixel` with `x`, `y`, `colour` and `requestId`. A request ID is a unique value that the app sends with each call.

The server makes sure that each of these is true, in this order:

1. Make sure that `x` is 0 to 89, `y` is 0 to 194, `colour` is 0 to 23, and `requestId` is set.
2. Make sure that `prism_place_enabled` is on.
3. Make sure that the account is verified and is not anonymous.
4. Make sure that the account is at least 24 hours old.
5. Start one transaction. A transaction is a group of reads and writes that all succeed, or none does. Inside it:
   - If the `requestId` was used before, return the first result.
   - Make sure that the account is not deleted or closing.
   - Make sure that the account has no ban.
   - Make sure that the canvas is open.
   - Make sure that the cooldown has ended.
6. Write the pixel, the owner and the cooldown in the same transaction.

The server writes to a chunk without reading it first. Placements in the same band do not wait for each other.

## Cooldown and the no pay-to-win rule

The cooldown is the wait between two placements by one user. The base cooldown is 180 seconds. A 7-day streak reduces it by 15 seconds. A 30-day streak reduces it by 30 seconds. At most, this lets a user place 1.2 times as many pixels.

This is the no pay-to-win rule. Coins, Pro (the Prism Pro subscription), purchases and ads never change the cooldown. A pixel cannot be bought. Shop items never change the cooldown. Do not add a shop item that changes the cooldown.

Pixels carry no names, so user-to-user blocks do not apply. Bans do.

## The hourly job

The `placeTick` function runs at 5 minutes past each hour, in UTC. It does these steps in order:

1. Freeze an ended canvas. Run the last compaction, make the wall image and thumbnail, and upload both to the R2 preview bucket at `place/{week}/wall.png` and `place/{week}/thumb.png`. Then write the final pixels, URLs, contributor count and placement count in one write.
2. Delete the snapshots of the frozen canvas. They hold user IDs and only a rollback needs them, and a rollback needs an open canvas. The freeze sets `snapshotsPending: true` on the canvas, and the purge clears it only after the delete finishes. If the delete fails, the flag stays and the next tick tries again. Each tick retries last week and this week, and also up to 5 older frozen canvases that still have the flag, so a purge that fails for weeks is not forgotten. The query has no order: if 5 old purges keep failing, a sixth pending canvas waits behind them. Each failure is logged; fix the cause, or delete the snapshots by hand and remove the flag. A canvas taken down to `removed` is purged too, and its flag clears. Canvases frozen before the flag existed are still purged in their first two weeks.
   Then send the final wall push, if `prism_place_push_enabled` allows it.
3. Open this week's canvas, if `prism_place_enabled` is on.
4. Compact each chunk. Compaction folds the pixels in `d` into `base`.
5. Write the hourly snapshot of each chunk and its owners.

## End of the week

The week ends at Monday 00:00 UTC. The hourly job then freezes the ended canvas. The server refuses placements on a canvas that is not open.

After the freeze, the final wall shows in Drops. It shows credits as counts only, for example "N people placed M pixels". It shows no names.

The counts only include accounts that still exist at the freeze. A deleted account has no `placeUsers` row, so it adds nothing. A wall whose only contributor left can say 0 people. This is accepted.

`findMyPlacePixels(weekKey)` returns the pixel indices of the caller on a frozen canvas. An index is the position of a pixel. The function makes 16 reads (the canvas document plus 15 owner chunks).

## Abuse and moderation

- Bots and alt accounts (extra accounts for one person): the server requires a verified email and a non-anonymous account. The account must be 24 hours old or more. Each account has its own cooldown. All these checks run on the server.
- App Check: App Check is a Firebase feature that tells the server whether a request came from the genuine app. App Check is not set up in Prism. The app has no `firebase_app_check` dependency. Adding App Check is a go-live option that the owner must approve.
- Bans: an admin writes a ban in `placeBans/{uid}`. A banned user cannot place pixels.
- Offensive drawings: an admin calls `rollbackPlaceArea` with the week key, an area (`x0`, `y0`, `x1`, `y1`) and `hoursAgo` from 1 to 48. The area and its owners return to the newest hourly snapshot at least that old. The rollback runs in one transaction and writes an audit row. Only an open canvas can roll back.
- Takedown of a frozen wall: the normal wall takedown does not work, because a final wall has no `walls` document, and rollback refuses a frozen canvas. Do these steps by hand:
  1. In the Firestore console, open `placeCanvases/{week}`. First set `status` to `removed`. The push only claims a canvas whose status is `frozen`, so this blocks any later push. A push that was already claimed may still go out. Check `pushSentAtMs`. A sent push cannot be recalled.
  2. On the same document, delete the fields `final`, `wallUrl` and `thumbUrl`. The app then does not show the wall in Drops or in shared links, and `findMyPlacePixels` refuses it.
  3. The pixels are also in the public `chunks` documents. Delete every document in the `chunks`, `owners` and `snapshots` subcollections of that canvas. Use the Firestore console, or run `firebase firestore:delete --recursive placeCanvases/{week}/chunks` and the same for `owners` and `snapshots`. Do not run it on the canvas document itself.
  4. In the Cloudflare dashboard, delete `place/{week}/wall.png` and `place/{week}/thumb.png` from the R2 preview bucket. Then purge both URLs from the Cloudflare cache.
  5. Mark the content reports for that week as reviewed. Copies that people already saved on their phones cannot be removed.
- Account deletion: `deleteAccount` removes the user ID from the `owners` documents of every canvas and from every snapshot that still exists. The pixel keeps its colour but has no owner. A later rollback restores the colour with no owner, because the snapshot entry is gone. The cost is one read per canvas, 15 owner reads per canvas, and one read per snapshot document. Normally only the open week has snapshots, up to 2,520. A frozen canvas whose purge keeps failing also keeps its snapshots, so the total can be higher. The scrub writes only the documents that hold the user ID, and it is safe to run again. A canvas that held the user ID is read a second time. This catches a rollback that ran during the scrub and copied the user ID back from a snapshot. If the user ID is still there after 3 passes, `deleteAccount` fails and the user can try again. Each snapshot is scrubbed in a transaction that reads it again, so a user who took the same pixel after a compaction keeps it. Up to 50 of these transactions run at once. This keeps a full week well inside the 300-second limit of `deleteAccount` under normal load, but it is not a guarantee. If the limit is reached, the deletion fails and the user can try again; the scrub is safe to repeat. `deleteAccount` also deletes the `placeBans/{uid}` document.
- Reports: reports use the content report flow with contentType `place`. The target is the week key.

## Guests

Guests can view the canvas. Guests cannot place pixels. Android has no guests.

## Cost

Costs use the Firestore list price in the nam5 location: $0.06 per 100,000 reads and $0.18 per 100,000 writes. DAU means daily active users.

- An active user watches 10 minutes a day, opens the canvas twice, and places a pixel every 3 minutes while watching (3.3 a day).
- Average concurrent viewers: C = DAU x 10 / 1440. Placements per minute: P = C / 3.
- Each listener on the 15 chunks gets one read for each placement on any chunk. So reads per viewer per minute equal P.

| | 1,000 DAU | 10,000 DAU |
|---|---|---|
| Concurrent viewers (avg) | 7 | 69 |
| Placements per minute (avg) | 2.3 | 23 |
| Reads per active viewer per minute (avg / 3x peak) | 2.3 / 6.9 | 23 / 69 |
| Writes per placement | 3 (chunk, owner, cooldown) | 3 |
| Listener reads per day (placements + 15/hr compaction) | 25.6k | 2.34M |
| Open reads per day (17 per open, 2 opens) | 34k | 340k |
| Server reads per day (5 per placement + tick reads) | 17.5k | 167.5k |
| Writes per day (placements + 720 tick writes) | 10.7k | 100.7k |
| Firestore per day (avg) | about $0.07 | about $1.89 |
| Firestore per day (all use in 1/3 of the day, 3x concurrency) | about $0.09 | about $4.67 |
| Per week (avg) | about $0.46 | about $13.20 |

Reads grow with DAU squared because every viewer sees every placement. Home adds 1 read per Home load and Drops adds up to 2 reads per Drops load while the flag is on.

A hot document is a document that gets many writes at once. The Firestore guideline is 1 write per second for each document. A band gets P divided by 15 writes per minute on average, which is 1.5 a minute at 10,000 DAU. Even with 30% of placements in one band at 3x peak, the band gets 0.35 writes per second. That is under the guideline.

Cost is fine up to 10,000 DAU, so neither option is built. The ceiling options are changes for a larger scale:

1. A chunk diff log. Each placement is a small log document. Viewers listen to the log. It has the same read count and about 10 times fewer bytes per update. It does not cut cost.
2. Snapshots every 10 seconds. A Cloud Function writes one snapshot every 10 seconds into one canvas document. Each viewer reads at most 6 times per minute, even when many people place. It saves reads when P passes 6 (about 2,600 DAU). At 10,000 DAU it cuts placement listener reads by about 74% (about $1.03 a day). The trade-off is a 10 second lag and an always-on loop.

Choose option 2, and only when DAU passes about 30,000. At that scale, placement listener reads cost about $12.50 a day on average (about $37.50 a day at 3x concurrency). Do not build it at this time.

## Go-live steps

1. Deploy the functions `placePixel`, `findMyPlacePixels`, `rollbackPlaceArea` and `placeTick`. Also deploy the changed `submitContentReport`, `checkBadges` and `deleteAccount`.
2. Deploy the Cloudflare link worker (`infra/cloudflare/worker`) so `prismwalls.com/place` links open the app.
3. Deploy the Firestore rules and indexes (including the composite index on `placeUsers` for `weekKey` ASC and `count` ASC required by `freezeCanvas`).
4. Release an app build that has the feature.
5. Publish Remote Config `prism_place_enabled` as `true` on a Monday, after 00:00 UTC. The next hourly tick (at minute 5) opens this week's canvas. Do not publish it earlier: the first tick with the flag on opens the canvas of the current week, so a Sunday publish opens a canvas that freezes less than a day later.
6. Read the log of the first hourly tick. Make sure that the canvas document exists.
7. Decide on `prism_place_push_enabled` before the Monday that freezes the canvas.
8. To end the event, set `prism_place_enabled` to `false` after the final wall shows in Drops.
