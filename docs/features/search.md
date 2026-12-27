# Search

## Decisions

- Search is free. No premium or coin gate.
- Wall tags are in English. In another app language, `englishSearchQuery` changes the category, colour and AI style words the app has translated to their English names before the search. There is no translation service. Other words go out as typed, so Search always says that English words find more.
- When the user clears or leaves a search, its filters go too. Filters set on Discover before a search stay for that search.
- No watch version filter: `showsWatchSet` returns true for every Prism wall that is not a Duo pair, so a filter would hide only Duo pairs.
- A kind filter, Depth Effect, Spatial Scene or **Prism walls only** makes the search Prism only. Wallhaven and Pexels are not called and there is no next page.
- The colour filter state is not kept across app restarts. `/search` is not an app path. The link path is `/dashboard/search`.
- A text query with a colour cannot use one Firestore query (two array filters are not allowed). The Prism search runs the tag and category queries with limit 48, then filters by colour on the device. A wall without `walls.colors` matches no colour filter.
- A photo search clears selected kinds and resets the source to All when it starts.
- A link with only `source`, `sort`, `res` or `portrait` sets filters but loads no results. When `depth` and `spatial` are both true, Depth Effect wins.
- A Prism query failure never makes the whole search fail. Search fails only when both Wallhaven and Pexels fail.
- Prism reads are a bounded window, not a complete scan. Device checks can reject every wall in the window, so a first page can be empty even when an older matching wall exists. There is no automatic retry with a larger window.
- The **Live walls** discover row checks only the newest live wall. If it belongs to a blocked creator, the row stays hidden even when an older visible live wall exists.

## Search by photo

- Only a signed-in user gets labels. A guest's photo never leaves the phone.
- The photo is downscaled on the phone to a long side of 512 px and rebuilt from decoded pixels. That fresh image is the privacy boundary, because picker output can still contain metadata. `test/features/user_search/photo_search_service_test.dart` proves EXIF and location are gone.
- A small copy goes to Google Cloud Vision, is not stored, and the callable writes it nowhere (no Firebase Storage, no R2). The one-time sheet and the note under the chip say so. The privacy page (`web/app/privacy/page.tsx`) lists Google Cloud Vision.
- Failure logs contain no exception messages, error objects or stacks that could hold image data.
- App Check is not used. No other callable uses it.
- Limit: 20 labelled searches a UTC day per user. Every Vision call counts, including a search whose client timed out after the claim. A `requestId` replay the same day returns the same labels and costs nothing.
- Inline photo calls disable SDK retries and use a 20 s RPC timeout. The app waits 30 s (`photoLabelsTimeout`), so a search the server counts is not dropped by the app. A `requestId` that stopped while running for over 90 s makes a new Vision call that counts again.
- If caching the labels fails, the callable still returns them, but a replay can stay pending until the stale window ends.
- `photoSearchRate/{uid}` holds no image data. `expireAt` is two days after the last photo search. `deleteAccount` deletes it.
- Cloud Vision labels are in English. "Matches for" shows them in English in every language.
- Cost: Cloud Vision label detection list price is USD 1.50 per 1,000 units after the first 1,000 free each month (check the Google Cloud pricing page before release). Worst case is 20 units per signed-in user per day, USD 0.03. 1,000 users at the cap is USD 30 a day, 10,000 users USD 300. Guests, capped searches, refused images and replays cost 0. Each search also costs one Functions call and up to three Firestore transactions.

## Deploy order

- Deploy the three kind indexes in `firestore.indexes.json` before the client release. Each has the six protected-wall fields, then `review`, then the kind field, then `createdAt`. Until built, a kind browse fails with an empty list, a log line, and the **Live walls** row hidden.
- The colour-only Prism query needs the `colors` (array contains), `review`, `createdAt` (descending) index. The tag query needs `tags` (array contains), `review`, `createdAt` (descending). Without the tags index, `PrismWallSearch` logs "tags index is not deployed yet" and returns no tag matches. Category and provider results still work. Whether the tags index is deployed is not shown by the code. A person must deploy it.
- Deploy the `photoSearchLabels` callable before a release that ships photo search. Until then a signed-in user gets the unavailable note and colour matches.
- The TTL policy on `photoSearchRate.expireAt` takes effect only after `firestore.indexes.json` is deployed.
- `walls.colors` is written by the backend. An old wall has it only after the backfill script runs (see `docs/features/backend-deploy.md`). Until then the "From Prism" row has few walls for a colour.

## Limits

- Sort changes only the Wallhaven results.
- Pexels filters resolution only on the client after the page loads, so a page can have fewer items than the page size. Pexels matches colour with its own model, so results can include photos with a different main colour.
- The cursor key `search:<query>` does not include the filters. The repository cache scope does.
- The "From Prism" row opens a wallpaper without a hero animation and reports index 0 in analytics for every tile.
- Grid tiles use the Wallhaven `lg` thumbnail, so a tile can look softer than the detail view.
- Creator name search depends on `nameLower`. Profiles without it match only by exact-case name or username until the backend writes it.
- A colour-only search sends no search analytics event (the event needs a query) and is not saved in recent searches.
- `SearchSubmittedEvent` always names Wallhaven as the provider.
- A photo label that Wallhaven does not know falls back to colour only. The label still ranks the Prism row.
- The photo picker can exhaust native memory on very large photos (including HEIC) before `preparePhoto` runs. The Android picker can decode the full bitmap before resizing, and the iOS picker creates a `UIImage` first. The 512 px bounds apply only after the picker returns. A fix needs native picker changes.

## Testing tricks

- Screen renders with the real photo pipeline and ranking (stub labels): `fvm flutter test --no-pub test/qa_render/photo_search_render.dart --dart-define=QA_RENDER=true`. Files go to `build/qa_render/photo_search_*.png`.
- Local emulator QA: `tool/photo_search_qa.cjs` (`prepare`, `emulators`, `serve`, `seed`, `build-apk`, `cap`, `uncap`). It uses the weekly challenge QA runtime, which blocks all nonlocal network, so a stub replaces Cloud Vision. The stub names the photo from its mean colour.
