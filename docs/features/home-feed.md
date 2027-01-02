# Home feed

## Decisions

- The home feed has no premium or coin gate. A guest sees every tab except Following (sign-in prompt, no Firestore read).
- A boost pays for the top of Trending for 24 hours. Boosted walls also show in the For you carousel right after the Wall of the Day, so users see them early. The carousel finds boosted walls in the Trending week list only. At most 10 show, and the server allows at most 10 active boosts.
- A carousel page is 0.48 times as tall as it is wide, so a phone shows part of the second row of walls.
- A wall shows once. The carousel preview pages and the For you grid skip walls the boosted pages already show.
- The mood rows use only walls the free daily pick can use (`isWotdEligible`): reviewed, protected original, not reserved for a Drop, not in a Drop, not streak exclusive, not in a premium collection.
- The Remote Config key `feed_ranker_x2026_enabled` turns the new ranker rules on. The in-app default is true. False gives the old ranker, order for order.
- The "This or that" quiz does not set the "seeded" flag of `TasteSignalStore`. That flag means the app already read the user's favourites into the signals. The quiz signals and the favourites import add to each other. The retake adds to existing signals and does not clear them.
- Signals stay on the device only. When the store is full, the oldest `scrolledPast` signals drop first, so they never push out a favourite or a set.
- An impression counts when a tile is first built, not when its page loads.
- Popular reads `popular/current`, which `computeTrending` refreshes once a day (when missing, malformed, empty or at least 23 hours old). If the doc is missing, unreadable or empty it falls back to the walls with most views in `wallpaper_stats`. Ids are upper case and must match the wall `id` field. Walls whose `id` is not upper case drop out.
- Offline: only page 1 falls back to the cache. A later page that fails shows "Couldn't load more. Try again" and the feed does not say "You're caught up".
- The offline ranker check is `fvm flutter test test/features/personalized_feed/replay/`. It fails when a metric falls below its floor.

## Limits

- Moods get new walls once a day, when `refreshCollections` (04:00 UTC) runs. Before the first run the app shows no moods.
- The mood rules use palette colours and Vision labels. A wall with wrong labels can show in the wrong mood.
- Popular is all time until `computeTrending` has run once.
- Following does not page by cursor. Page N loads the first N pages again from Firestore.
- Undo of Show less like this does not remove the "fewer like this" taste signal. It only shows the wall again.
- The image prefetch ignores the low data setting for now. The Data saver setting will replace the placeholder.
- Each tab keeps its scroll position until the app closes, the content settings change or, for For you, a fresh first page replaces the cached one. The position is an offset, not a wall. When a row above it has a different height on return, such as an inline ad that has not loaded again, the feed is off by that height.
- The Pexels path of the feed asks for 30 photos per query. Category grids still ask for 80.
