# Weekly Drops

## Goals

1. A Drop must look like a limited, collectible object, not a list row.
2. Users must know that a Drop exists: push, inbox, the home carousel and the top of Rewards.
3. A user can see a locked wall full size before they pay. They cannot save or set it.

## Decisions

- Wall selection is round-robin by series, so one series cannot fill every Drop. Before this rule, Studio reserved the first wall it published each day, After Dark always published first, and all Drops were dark. Studio now limits reserves at the source (`STUDIO_DROP_SERIES_CAP`, see the Studio doc).
- If only one series has ready walls, that series fills the Drop. A week with 4 or more ready walls always gets a Drop.
- A reserve the Drop does not use keeps `dropReserved: true` and is first of its series in the next Drop, so it cannot wait forever.
- Theme week: `studioConfig/current.dropSeries[weekKey] = seriesId`. If the theme series has fewer than 4 ready walls, the planner logs `drops: the theme series has too few ready walls; using the mixed pick` and uses the normal pick. The plan transaction rereads the theme. If it changed, the run fails, writes nothing, and the scheduler retries once.
- The theme does not change prices or pushes. Name a Drop with `setDropTitle` (week key, for example `"Winter Drop"`). The last call push shows the title. The live push title stays "A new Drop is live", because installed apps localize it from a fixed key. Its body shows the 3 tags most walls share. For a Winter Drop these are likely snow labels, but no test proves it.
- Push copy intent: `live` says a new Drop is live, how many walls, ends Sunday. `lastCall` says last call, with the real hours left (at least 1).
