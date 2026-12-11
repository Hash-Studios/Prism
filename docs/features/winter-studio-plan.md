# Winter Studio series and December Drop (plan)

Status: code is ready (series, `startsOff`, Drop theme). Nothing is generated or deployed. A paid run needs the owner's OK. Delete this doc after 6 Jan 2027.

## Goal

Give the Winter theme (1 December to 6 January) fresh walls that match it: a "Winter" Studio series and a December Drop made from it. The copy stays neutral. It says "winter" and "holidays". It shows no religious symbols.

## Decisions

- The scheduled and unfiltered manual planners omit `winter-light` by default. A manual run with `seriesId: "winter-light"` selects it. `npm run studio:run -- --dry-run --series winter-light` does the same and starts no run.
- The first subject is `winter-frozen-lake`, not `frozen-lake`, because Paper Worlds already has `frozen-lake` and the 21-day cooldown is keyed by subject id.
- Keep `STUDIO_SUBJECT_COOLDOWN_DAYS` at 21. Each subject runs at most twice from 17 November to 6 January.
- Weight 2 from 17 November to 31 December. A plan takes at most 2 walls of one category a day and every subject is `Nature`, so the series gets at most 2 slots a day. After the first 15 days the cooldown limits it to about 1.4 a day. On days it takes 2 `Nature` slots, other series' `Nature` subjects wait. Set the weight to 0 on 1 January.
- December Drop: week `2026-W50` (Monday 7 to Sunday 13 December 2026), `studioConfig/current.dropSeries = {"2026-W50": "winter-light"}`. Walls published from Monday 30 November to Sunday 6 December go to it (Studio publishes about 20:00 UTC). In those 7 days only `winter-light` walls get a reserve, up to 10 waiting.
- `dailyDropReserves` stays 1, so the week gives at most 7 Winter reserves. With weight 2 and about half passing, about 7 (guess).
- Fallback: with fewer than 4 ready Winter reserves on 7 December, the Drop uses the normal mixed pick and the log says why.
- A Drop wall never goes through admin approval. Approval makes it public and takes it out of the Drop. Look at reserved walls in the review list without approving. Delete a bad one.
- Title: `setDropTitle` with `weekKey: "2026-W50"` and `title: "Winter Drop"`. The live push title stays "A new Drop is live", because installed apps localize it from a fixed key.
- The old trick "run Winter first each day so it takes the reserve" no longer works: since PR #881 a series with 3 waiting reserves gets no more. The `dropSeries` theme replaces it. Do not set the weight to 0 before deploy: `startsOff` does that.

## Cost (guesses)

- About $0.075 per candidate: image $0.070 (GPT Image 2.5 Sunburst, high) plus Vision 3 features about $0.0045.
- Pass rate is not measured for a new series. At a 50% guess: December Drop 12 candidates, about 6 usable, about $0.90. Season 17 Nov to 31 Dec about 60 candidates, about 30 usable, about $4.50. About $0.15 per approved wall.
- At 30% pass the season costs the same and gives about 18 walls, about $0.25 per wall.

## Steps after the OK

Each date is UTC.

1. Merge the PR and deploy functions (`processStudioCandidate`, `planStudioBatch`, `runStudioBatch`, `planWeeklyDrop`). No cost.
2. One manual run with `seriesId: "winter-light"` and `count: 4`. Review the 4 candidates. About $0.30.
3. From 17 November, if the walls look right, set `studioConfig/current.seriesWeights["winter-light"]` to 2. About $0.15 a day. A few get a reserve and go to the Drops of 23 and 30 November, at most 3 at a time.
4. Before 20:00 UTC on 30 November, set `studioConfig/current.dropSeries` to `{"2026-W50": "winter-light"}`. Call `setDropTitle` with `2026-W50` and `Winter Drop`.
5. On 4 December, count ready Winter reserves in the review list. With fewer than 4, set `dailyDropReserves` to 2 for the rest of the week. Set it back to 1 on 7 December.
6. On 7 December at 00:30 UTC, `planWeeklyDrop` plans the Winter Drop. Check `drops/2026-W50`. If the log says "too few ready walls", the Drop is mixed.
7. On 1 January 2027, set `seriesWeights["winter-light"]` to 0.
