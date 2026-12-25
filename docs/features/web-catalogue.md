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

- A new public folder, a creator rename/username/bio/photo change (or profile deletion), or an updated `popular/current`, `folderTrending/current`, `webPages/folders` or Remote Config `premiumCollections` appears at the next 2-hour run.
- Rare out-of-band writes to `webWalls`, status-only `desktopCompanions` flips without touching `walls`, and partial `publicFolders` item writes whose header update never retried heal at the daily full rebuild, up to 24 hours later.
- A hub page can show a withdrawn wall until the next build (at most 2 hours).
- Read cost: `buildWebCatalog` still runs every 2 hours (`20 */2 * * *`). Quiet runs check `webCatalogState/build`, 8 sharded dirty markers (`webCatalogState/dirty~0..7`), `popular/current`, `folderTrending/current`, `webPages/folders`, `publicFolders` headers, and the `username`/`name`/`bio`/`profilePhoto` fields of visible creator and folder-owner profiles stored in `build.profileUids` (about 306 reads at 293 visible creators and 1 public folder). Above 2,000 tracked profiles (or 200 KB of UIDs), it omits `build` and falls back to full rebuilds. A dirty run or the daily healing run (every 23 hours) scans all `walls` and `webWalls` (about 7,200 reads) plus visible profiles and up to 60 items per folder.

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
