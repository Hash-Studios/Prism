# Creator stats backend

## Design decisions

- Ownership is `walls.creatorUid == request.auth.uid` and `review == true`. Email is not ownership proof.
- Lifetime counters live in `wallpaper_stats/{normalizedId}`, shared by case and whitespace aliases. A transactional `walls` lookup must prove that one current wall stores the ID. Else counters are `null`.
- The lookup matches exact spellings: the normalized ID, the `RS` plus lower-case hex of a resubmitted wall and, in `getCreatorStats`, the creator's own stored spelling. So a client copy of an ID in another case gets `null` and does not block the real wall. An exact copy blocks both. If one creator owns both spellings, `getCreatorStats` shows `null` counters for both. The creator fund still scans every wall and drops both.
- Rejected: an asynchronous identity index. A foreign alias can commit while the index trigger is delayed, so a backfilled index does not prove uniqueness.
- Daily counters expire after 14 days. A durable batched queue projects them into weekly history. Per-event projection cost was too high. Queue, checkpoints and history have no TTL.
- Never return partial totals. A capacity limit returns `resource-exhausted`.
- Folder additions have no backfill. Weekly remix credits are counted once per remix path and incarnation.
- The weekly inbox has no push (`pushHandled: true`). The app owns localization.

## Limits

- 500 approved walls per creator. No limit on all walls.
- Each lookup reads and locks only the walls that match, 30 IDs per `in` query.
- Nothing sets a processor cooldown now. A stored `notBefore` still ends normally.
- Production event volume, latency, lock contention and billing are not measured. Local emulator runs are not production proof.
- The daily queue runs every 5 minutes. Most runs find nothing to do: on 2026-12-25, 1,167 one-minute runs served 296 source writes.
- Pending queue items do not count as Monday activity. A creator can miss a week if projection lags. No catch-up policy exists. A rerun for the original schedule time can deliver it.
- The Monday scan can need partitioning for very large walls collections.
- Legacy folder triggers have no durable queue. Recovery after a lost event depends on a later source event.
- The lookup cannot repair legacy shared counters that already hold contaminated alias data.

## Deploy order

1. Firestore rules.
2. Indexes and TTL. Wait until the queue composite index is ready.
3. Functions.
4. Cloudflare deep-link bindings.
5. The store build that calls `getCreatorStats`.

- The rules deny direct reads and writes for all eight private creator stats collections.
- No existing client write is tightened.
