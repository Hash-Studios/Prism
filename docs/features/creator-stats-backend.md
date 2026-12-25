# Creator stats backend

## Design decisions

- Ownership is `walls.creatorUid == request.auth.uid` and `review == true`. Email is not ownership proof.
- Lifetime counters live in `wallpaper_stats/{normalizedId}`, shared by case and whitespace aliases. A global identity census must prove one current wall owns the normalized ID. Else counters are `null`.
- Rejected: an asynchronous identity index. A foreign alias can commit while the index trigger is delayed, so a backfilled index does not prove uniqueness.
- Daily counters expire after 14 days. A durable batched queue projects them into weekly history. Per-event census cost was too high. Queue, checkpoints and history have no TTL.
- Never return partial totals. A capacity limit returns `resource-exhausted`.
- Folder additions have no backfill. Weekly remix credits are counted once per remix path and incarnation.
- The weekly inbox has no push (`pushHandled: true`). The app owns localization.

## Limits

- 500 approved walls per creator. 20,000 global walls plus one overflow sentinel for the census. Overflow fails even for a warm cache.
- Each census can lock up to 20,001 wall documents until commit.
- Capacity overflow in the processor keeps the batch and sets a 15-minute cooldown.
- Production event volume, latency, lock contention and billing are not measured. Local emulator runs are not production proof.
- The daily queue runs every 5 minutes. Each run with queued items reads every wall for the census, so a shorter interval multiplies the reads.
- Pending queue items do not count as Monday activity. A creator can miss a week if projection lags. No catch-up policy exists. A rerun for the original schedule time can deliver it.
- The Monday scan can need partitioning for very large walls collections.
- Legacy folder triggers have no durable queue. Recovery after a capacity overflow depends on a later source event.
- The census cannot repair legacy shared counters that already hold contaminated alias data.

## Deploy order

1. Firestore rules.
2. Indexes and TTL. Wait until the queue composite index is ready.
3. Functions.
4. Cloudflare deep-link bindings.
5. The store build that calls `getCreatorStats`.

- The rules deny direct reads and writes for all eight private creator stats collections.
- No existing client write is tightened.
