# Search landing pages

Two static pages for people who search for an Android wallpaper app: `/amoled-wallpapers` (six first-party AMOLED walls) and `/open-source-android-wallpaper-app` (licence, features, free and Pro, repository).

Each page is its own static server component. The generic `SeoLandingPage` template still renders `/4k-wallpapers` and `/collections`. Extending its schema would add optional fields for a gallery and screenshots that only one page uses.

## Claims and sources

Checked on 2026-11-08.

| Claim | Source |
|---|---|
| Free to download. Prism Pro is an optional subscription. | Google Play listing (updated 2026-11-07). |
| Pro adds premium wallpapers and collections, free downloads and premium filters, and auto-rotate on Android. | Play listing Pro list; `README.md` Prism Pro lines. No prices on the pages. |
| Browse and search by word, colour or tag; favourites; set on home screen, lock screen or both. | Play listing; `setScreenTargetBoth` and `wallpaperPreviewSetHome` at tag `v3.17.0+356`. 3.17.0 was at 100% on Play on 2026-11-02. |
| Free AMOLED theme with a black background. | `lib/theme/prism_theme_options.dart`: the AMOLED option has no `shopItemId`, at `v3.17.0+356` too. `kDarkTheme2` uses `Colors.black`. |
| BSD 3-Clause covers the code, not the wallpapers. | `LICENSE.txt`. |
| Prism Studio is the Hash Studios account. | `functions/src/studio/account.ts`, `docs/features/studio.md`. |

Not used: ratings, install counts, prices, testimonials, minimum Android version, ad claims, and the "2M+" figure from the Play promo art. Before you edit claims, read the current Play listing again.

## AMOLED walls

`OUUKGMD2GF DPDKYZKHQ4 PJ5XLPYRKQ ZLOHKQ3MLH PGEULKSP1E KHQ6OSMHDS`. Each public record (`/api/v1/wallpapers/{id}`) was `live`, category Dark, tagged `amoled`, creator `PrismStudio`, original 1440 x 3200. The descriptions come from looking at each preview.

- Images load from `/api/catalog/preview/{id}.jpg`. The links Worker checks wall visibility when it refreshes the cached response. Previews have a 600-second fresh cache and stale-while-revalidate, so takedowns are not immediate. No static copies are in the repository.
- Each preview is 1152 x 2560 JPEG, 84 to 309 KB. No smaller checked rendition exists.

## Screenshots

- `public/assets/screenshots/android-set-wallpaper-sheet.webp`: branch `qa/screenshots`, commit `d04e373cf`, `flutter-3478-2026-10-29/android-4-set-screen.jpg` (Android emulator, 540 x 1200). Cropped `506x315+17+842`, lossless WebP, no other edits. The four rounded corners show a few pixels of a third-party wall. The page hides them with a matching `border-radius`. The capture predates the `v3.17.0+356` tag, which has the same strings.
- `public/assets/screenshots/themes-iphone.jpg`: byte copy of `demo/screens/theme-manager.jpg`, an iPhone capture from the PR #438 redesign QA. Captioned as iPhone. The Themes page has no platform branches, so the caption says Android shows the same screen.

Not used: the Play promo images (marketing art, AI art, a collage with old UI and the unverified "2M+" figure), the README widget renders, QA captures that show third-party walls or a real user's name, and the shop capture with coin prices.

## Analytics

`components/analytics.tsx` sends to the existing Mixpanel project only. A new page reports path `other` until its path is added to `pagePaths` in that file. `web_download_clicked` is the link to `/download`. `web_apk_clicked` is the `/download` APK button (`data-analytics-apk`), with `target` (`apk_file` or `releases_page`) and `apk_version`. The privacy page section "This Website" describes the collection, plus the server-side `web_wallpaper_downloaded` count from the links Worker.

## After deploy (manual)

1. Open both routes on `prismwalls.com` and `www.prismwalls.com`. Check the status, the canonical, and that all six previews return `200 image/jpeg`.
2. Check `https://prismwalls.com/sitemap.xml` lists `/sitemap-pages.xml`, and that file lists both routes.
3. Recheck the six walls: `curl -s https://prismwalls.com/api/v1/wallpapers/<id>` shows `"state":"live"`. If one is gone, remove it from `lib/amoled-walls.ts`, update the description in `lib/seo-pages.ts`, and deploy with approval. Until then its card has a broken image.
4. Search Console and Bing Webmaster Tools: inspect both URLs and request indexing. The owner does this.
5. Mixpanel Live View (the APK clicks need `APK_DOWNLOAD_AVAILABLE` set to true in `lib/site-config.ts`): open `/open-source-android-wallpaper-app?utm_source=qa`, click "Download the APK", then the APK button. Expect `web_landing_viewed`, `web_download_clicked`, `web_landing_viewed` on `/download` with `entry_path` of the landing page, and `web_apk_clicked` with `apk_version`. With GPC on, expect no events.

## Open points

- The website analytics notice has its own update date. The shared policy effective date stays unchanged.
- Website clicks measure interest, not attributed app installs. Verify Play Console acquisition reports separately.
- These search topics are hypotheses. No search volume or ranking outcome has been established.
