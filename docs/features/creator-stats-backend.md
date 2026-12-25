# Creator stats backend

## Design decisions

- Ownership is `walls.creatorUid == request.auth.uid` and `review == true`. Email is not ownership proof.
- Lifetime counters live in `wallpaper_stats/{normalizedId}`, shared by case and whitespace aliases. A transactional `walls` lookup (`where("id", "in", chunk)`, up to 30 IDs per chunk after expanding `/^RS[0-9A-F]{40}$/` IDs to also query their stored `RS` + lower-case hex form) must prove one current wall owns the ID. Else counters are `null`. Duplicate document paths are ignored so a wall never collides with itself. `getCreatorStats` includes each wall's raw stored ID so a legacy non-normalized wall still resolves its own stats and detects a collision with its normalized form. A client-stored mixed-case spelling of an existing non-`RS` ID is not matched by exact `in` queries and does not block the real wall's stats.
- Rejected: an asynchronous identity index. A foreign alias can commit while the index trigger is delayed, so a backfilled index does not prove uniqueness.
- Daily counters expire after 14 days. A durable batched queue projects them into weekly history. Per-event census cost was too high. Queue, checkpoints and history have no TTL.
- Never return partial totals. A capacity limit returns `resource-exhausted`.
- Folder additions have no backfill. Weekly remix credits are counted once per remix path and incarnation.
- The weekly inbox has no push (`pushHandled: true`). The app owns localization.

## Limits

- 500 approved walls per creator. There is no global wall cap for identity lookup.
- Each identity lookup reads only wall documents whose `id` matches the requested IDs (30 IDs per parallel `in` query) and locks only those query ranges until commit.
- `creatorStatsProcessorState/daily` keeps the `notBefore` field for schema compatibility, though the identity lookup no longer triggers a 15-minute capacity cooldown.
- Production event volume, latency, lock contention and billing are not measured. Local emulator runs are not production proof.
- Pending queue items do not count as Monday activity. A creator can miss a week if projection lags. No catch-up policy exists. A rerun for the original schedule time can deliver it.
- The Monday scan can need partitioning for very large walls collections.
- Legacy folder triggers have no durable queue. When `wallpaperDocumentId` is present, the trigger reads that document directly; otherwise it looks up only the folder item's wall ID.
- The census cannot repair legacy shared counters that already hold contaminated alias data.

## Deploy order

1. Firestore rules.
2. Indexes and TTL. Wait until the queue composite index is ready.
3. Functions.
4. Cloudflare deep-link bindings.
5. The store build that calls `getCreatorStats`.

- The rules deny direct reads and writes for all eight private creator stats collections.
- No existing client write is tightened.
