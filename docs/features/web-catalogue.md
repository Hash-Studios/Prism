# Web catalogue

## Decisions

- Option A: the links Worker builds each page as HTML from a public Firestore projection and keeps it in the edge cache.
- Option B (a nightly static Next export) was not chosen. It cannot return 404 or 410 for a withdrawn wall. The web deploy workflow has no Firestore credentials. The premium gate depends on Remote Config, which a static export cannot read per request.
- The Worker reads Firestore through the REST API with no credentials. Rules make only the catalogue collections public. The public copy never holds the uid, email, original URL, storage path, moderation data or profile links.
- Creator profiles become public on the open web (name, username, bio, photo). The product owner approved this on 2026-11-01. A profile opt-out is not available yet.
- A creator photo is published only from `raw.githubusercontent.com`, `*.googleusercontent.com` or `firebasestorage.googleapis.com`. Other hosts show the initial.
- The original file is never served. The hero uses the 2560 px `wallpaperPreview` derivative.
- Cache: a page is fresh for 10 minutes, stale for up to one day. So the first request after 10 minutes can still get the old page of a withdrawn wall. If Firestore fails during the refresh, the old page can stay up to one day. 404 and 410 are cached for 5 minutes.
- Sitemaps: the website keeps its static `/sitemap.xml`. After the Worker deploy the Worker route takes it, so the website and the Worker can deploy in either order. Shards hold at most 3,000 URLs so each document stays below the 1 MiB Firestore limit.
- Download checks: the Referer check stops hotlinks but not scripts, since a script can send any Referer. The limit is per IP (30 per 10 minutes, 300 per day), so visitors that share an IP share the allowance. Downloads are never cached.
- `web_wallpaper_downloaded` goes to the website's Mixpanel project with no IP. It needs the `MIXPANEL_TOKEN` variable on the Worker. Without it, downloads are not counted.
- Web size stays 1920 x 1200. Tablets get the 2560 x 1600 file in Prism, at the set price.
- Desktop mode `/l/<code>?d=1` reads only the KV record, no Firestore. Only Prism wall shares use `d=1`.
- Pages are English only and use system fonts, not Manrope.
- Wallhaven and Pexels walls are not in the catalogue.

## Limits

- `buildWebCatalog` runs every 2 hours, but builds the pages only when something changed since the last build: a wall copy (`webWalls.updatedAt`), the popular list, a public folder header, the discover lists, the `/folders` page, the premium list, the public profile of a visible creator or folder owner, the number of ready desktop companions, or the number of walls with a creator uid. It also builds after each deploy and once a day.
- So a new public folder or a renamed creator appears at the next run, up to 2 hours later. A hub page can show a withdrawn wall for the same time.
- A gated wall with no blurred preview starts a build at each run for 6 hours after its copy changed. Later it waits for the next build, because some previews never work.
- Only the number of desktop companions is compared, and the same for walls with a creator uid. If one comes and another goes between two runs, the count stays the same, so with no other change the pages wait for the daily build. If a count or another part of the check fails, the run builds the pages. The build needs Remote Config and most of the same reads, so if one of those still fails, the run fails and the next run builds.
- A hand edit of `webWalls` does not start a build, so it waits for the next one, at most about a day.
- `buildWebCatalog` sees a withdrawn wall through its `webWalls` copy, which `onWallWebCatalog` writes and retries. If that trigger is late, the hub pages follow at the first run after the copy changes, or at the daily build.
- A build writes only the pages whose content hash changed, and `/folders`, and deletes the pages that left the catalogue. So it does not repair a hand edit of another `webPages` document. If a build did not end, a wall changed during it, a count failed in it, or a recent gated wall still had no blurred preview, the next build compares every stored page and also deletes pages that no manifest names. To force that, delete `webCatalogState/build` and use **Run now**.
- To make every run a full build again, create the document `webCatalogState/alwaysBuild` (any content, no deploy). Delete it to go back.
- When two builds overlap, the newer one takes over and the older one stops at its next write (`webCatalog: stopped, a newer build took over.`).
- Read cost: a quiet run reads one profile per visible creator, each public folder header and about 12 more documents. A build reads all of `walls` and `webWalls`, those profiles and up to 60 items per folder. A build that compares every stored page also reads all of `webPages`. For one day after a build that changed many wall copies, quiet runs also read those copies.
- Logs: a quiet run writes `webCatalog: skipped (no changes).` and a build writes `webCatalog: rebuilt.`. Many builds a day with `written: 0` mean that an input changes on every run, that a recent gated wall has no blurred preview (up to 6 hours), or that the check fails (`webCatalog: could not count` or `could not check for changes`).

## Deploy order

The website deploys automatically on merge to `master` (`deploy_web.yml` runs on `web/**`). It is safe before the other steps: it only adds `/sitemap-pages.xml`.

1. `firebase deploy --only firestore:rules`.
2. `make functions-deploy`. This deploys `onWallWebCatalog` and `buildWebCatalog`.
3. In Cloud Scheduler, run `buildWebCatalog` once with **Run now**.
4. `npx wrangler deploy` in `infra/cloudflare/worker`. This adds the routes `/creator/*`, `/sitemap.xml`, `/sitemaps/*`, `/desktop-wallpapers*` and `/matching-sets*`.
5. After step 4, add a **Wallpapers** link to the website header (`web/components/sections/header.tsx`) to `/wallpapers`. Do not add it before step 4: until then `/wallpapers` returns 404.

No new Firestore index is needed.

## Testing tricks

Local run: start the Firestore emulator (the Worker reads `http://127.0.0.1:8080`), seed test walls, run `rebuildWebCatalog` once against it, then start the Worker with `npx wrangler dev --local --host prismwalls.com --var FIREBASE_PROJECT_ID:demo-prism --var CATALOG_FIRESTORE_ORIGIN:http://127.0.0.1:8080`.

Worker tests from the repo root:

```bash
node --experimental-strip-types --experimental-loader=./infra/cloudflare/worker/test/resolve-ts-imports.mjs --test ./infra/cloudflare/worker/test/worker.test.mjs ./infra/cloudflare/worker/test/catalog.test.mjs
```
