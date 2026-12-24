# Creator fund

- Each week Prism shares a fixed coin pool among creators by recorded engagement. Roadmap item J1.
- The fund is off when `creatorFund.pool` is 0. The default is 0. A broken config falls back to 0, so it never pays.
- Set the pool: `npm run economy:config -- --set creatorFund.pool=<coins>`. Add `--apply` to write.

## Decisions

- One user can add at most `maxUserSharePercent` (default 10) of a creator's raw score. This limits a small audience or alts. Side effect: five equal users give 50% of the raw score, so a small audience lowers the score.
- Unpaid coins stay unpaid. They do not go to other creators.
- Excluded: Studio walls (`origin == "studio"`), unapproved walls, shared normalized wall IDs, Prism team accounts (`excludedUids`), a creator with a report hold that week, disabled or deleted accounts, own actions on own walls, and actors without a verified email, a real provider, or an age of 7 days when the week ends (same rule as tips).
- A report strike is kept under `creatorDeletionState/{uid}/fundStrikes/{week}`, so deleting or reapproving the wall cannot erase it. Earlier holds are visible only from wall fields that still exist.
- Sets and downloads are authenticated client reports. The server cannot attest an OS action. Independent verified accounts older than 7 days can still be one person.
- Fund coins are earned coins. No XP. No quest, badge, leaderboard or milestone credit. No refund.
- `settleCreatorFund` and `getCreatorFundStatus` run in `us-central1` only. `asia-south1` has no free CPU budget.
- Only Monday 06:00 to 12:00 UTC runs can open a week. Other hours only resume an unfinished week.
- The push uses the **Posts** switch (`postAlerts`). When it is `false`, the inbox item stays and the push does not go.
- Installed builds have no native strings for `creatorFundPaid`. The system banner is English. The inbox shows localized copy.
- Installed builds query inbox items by email. A creator without an email gets the credit and sees it in Creator stats, but not in the inbox.

## Dry run

```sh
cd functions
GOOGLE_APPLICATION_CREDENTIALS=<read credential> GCLOUD_PROJECT=prism-wallpapers \
  npm run creator-fund:dry -- --week 2026-W46 --pool 1000,5000 --top 20
```

- Read only. It prints hashed UIDs, never names or emails.
- `--source legacy` undercounts sets and downloads, because only some app builds send action receipts.

## Deploy order

1. Rules: `firebase deploy --only firestore:rules`.
2. Indexes and TTL: `firebase deploy --only firestore:indexes`.
3. Functions: the event hooks, `settleCreatorFund`, `getCreatorFundStatus`.
4. The store build with the app row.
5. After at least one full week of events: set `creatorFund.pool`.

The pool stays 0 until step 5, so steps 1 to 4 pay nothing.

## Pool size

- The fund mints new coins. Each paid coin adds to supply. Unpaid coins are not minted.
- Users were credited 2,225 coins in 2026-W48 and 1,726 in 2026-W49. A pool of 500 adds about 25% to that. A pool of 2,000 doubles it.
- A lone qualifier gets `min(pool, perCreatorCap)`. With the default cap of 1,000, one creator with five trusted users takes a full pool of 1,000 or less. Set `perCreatorCap` below the pool to limit this.

## Known limits

- The first full week of events starts on the Monday after the functions deploy.
- An event that a trigger retries after Monday 06:00 UTC can miss its week.
- A logical-ID-only action on a legacy mixed-case or padded wall ID can undercount if the wall document changed since. Explicit folder and remix document references do not have this limit.
- If event collection is incomplete when the first events reach their 63-day TTL, settlement stops without paying.
- The census scans every wall each week. The job fails above 100,000 walls or 2,000,000 events in one week.
- Auth and Firestore cannot commit atomically. Payment rechecks the recipient, but an Auth change right after the check can slip through.
