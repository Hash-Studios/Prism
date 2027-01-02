# Creator premium walls

- A creator prices one of their own uploads. A buyer pays once for the full-quality original. The creator gets 70% rounded down. The rest leaves circulation. Roadmap row "Premium Creator Content" in `docs/REVENUE.md`.
- Prices change only through `setWallPrice`. Clients cannot write `creatorPrice`, unlock markers, sales totals or caps.

## Decisions

- Pro, premium passes and grace downloads do not unlock a priced creator wall. Buyers pay the displayed price.
- The price list max is 715. 715 pays a creator share of 500 = the daily creator cap. 716 pays 501 and could never sell.
- The buyer sends `expectedPrice`. A mismatch returns `creator_wall_price_changed` and moves no coins, so a buyer never pays a price they did not see.
- Buyer rule is the tips rule (verified, not anonymous, 7 days old). New accounts get free coins (profile, first upload). Without the age gate, a creator could farm those through fresh alts.
- Caps: buyer 10 unlocks a UTC day, pair 3 a day, creator 500 coins of share a day. Caps reset at 00:00 UTC, so a burst across midnight can reach 2 times a cap.
- A sale mints no coins and at least 30% is burned, so a ring of alts loses coins on every pass. `unlockCreatorWall` never calls `grantXp`.
- A purchase is not a Creator fund event. A sale already pays the creator. Counting it again would pay twice and let alts buy walls to pull from the pool. A later download or set is a normal fund event.
- The unlock is an entitlement, not a file. A failed download is never a reason to refund. `creatorWallUnlock` is not in `REFUNDABLE_ACTIONS`.
- Wall deleted (for example by admin rejection): active buyers are refunded in full. Held for review: it cannot sell and new original requests are refused. Only an admin can delete a held wall or its files, so a creator cannot spend a sale, delete the wall and leave Prism to pay the refund. Re-approval gives buyers access back. Price removed or changed: buyers keep unlocks.
- A hold or removal cannot recall a signed URL already issued or erase a saved file.
- Reusing a wall ID does not carry an unlock or refund to the replacement. The marker binds the wall document path and creation time.
- Creator account deleted: walls stay as "Deleted Account", buyers keep access, new unlocks are refused.
- The upload screen saves the wall first, then calls `setWallPrice`. If the price write fails, the wall exists unpriced. The creator retries in the metadata editor.

## Rollout (live since 2027-01-02)

Both switches are on. Remote Config gives `true` to Android and iOS builds 3.42.0 or later, the first with the owned-wall label fix, and `false` to older builds. To stop sales, set `flags.creatorWallsEnabled` to `false` first. Each function instance caches the switch for a minute, so sales can continue for up to a minute, or longer while config reads fail. One refused purchase does not prove that every instance has the new value.

- Server switch `economyConfig/current.flags.creatorWallsEnabled`. App switch Remote Config `creator_premium_walls_enabled`.
- The refund query needs the ascending collection-group index on `creatorWallUnlocks.pendingRefundKey`.

1. Deploy rules and the index. Wait until the index is ready before enabling refunds or sales.
2. Deploy the purchase, delivery, refund, eligibility, public catalog, preview, creator stats and account deletion functions together.
3. Deploy the Cloudflare Worker before enabling sales. The phone preview route reads `webWalls/{id}` before it serves a cached image. A priced wall is not `live` there, so the route returns 404 with `no-store` and deletes the cached copy.
4. Release the app and allow time for adoption. Older clients cannot show the unlock flow.
5. Enable `flags.creatorWallsEnabled`, then `creator_premium_walls_enabled`. Both are necessary. With the server switch off, a new price and a new purchase return `creator_wall_disabled`. An owner can still remove a price.

Builds before 3.36.0 do not know `creator_locked`. They show a priced wall as a normal wall, and download, set and edit fail with a generic error. No coins move. Check the share of users on 3.36.0 or later before step 5.
