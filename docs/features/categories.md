# Categories and wallpaper tiles

## Decisions

- Categories are never premium. Prism walls come first only on page 1, and only when the category name is a classifier name.
- Remote Config `categories_v1` replaces the full built-in list. To add one, copy the built-in list, add the entry, publish. To go back, delete the key or set it empty. The upload picker and the quick tile default stay on the built-in list.
- A set `categories_v1` hides the Desktop tile. Remote Config cannot express it. Leave the key empty to show the built-in list.
- A changed `categories_v1` shows after one or two cold starts (release builds fetch at most once an hour).
- Blender-style 3D got no new tile because **3D Render** exists. It got a better search term and cover.
- A category page with fewer than 12 walls (`minimumCategoryWalls`) is hidden. Today only Desktop is affected. The count query has a 3 second limit, so slow checks do not hold other tiles.
- Desktop shows Prism walls only. Its walls need the desktop backfill (owner OK, see `desktop-companions.md`) before the tile reaches 12.
- Stock-only categories (AMOLED, Aesthetic, Forest) and Desktop cannot be followed. No new Prism walls land there.
- The web catalogue groups walls by stored `category`, so `/wallpapers/gaming` and `/wallpapers/pastel` appear at the next build after a wall has the category.

## Search terms, picked 2026-11-03

- Pastel uses Pexels `pastel aesthetic`. `Pastel` gives pastries. `pastel wallpaper` repeats Gradient. Wallhaven `pastel` has 8 results.
- Gaming uses Pexels `gaming wallpaper`. `Gaming` gives people holding controllers. Wallhaven `video games` repeats one fan-art series and shows bodies only.
- 3D Render uses Pexels `3d render abstract`. The old term gave dim room interiors. `blender 3d` gives interiors. Wallhaven `3D` gives game screenshots and fan service.
- Wallhaven sorts newest first in the app, so its first 20 change daily. Pexels is more stable.

## Classifier (`functions/src/wallCategory.ts`, #538)

- The most specific tier that a label matches wins. Tiers: subject, then style, then last (Pastel only). In a tier the best-ranked label picks the category. If a label matches two rules, the rule first in the list wins.
- Reason: a backdrop label like `sky` must never beat a subject like `car` or `anime`.
- **Gaming** does not match a plain `game`, because Vision also uses it for dice, cards and ball games.
- Prism Studio walls get their category from `functions/src/studio/plan.ts`. The classifier does not change them.
- The app list in `lib/features/folders/domain/entities/smart_rule.dart` must stay the same as `CATEGORY_NAMES`.
- Open: no test checks that `prismClassifierCategories` (`lib/data/categories/category_definition.dart`) equals `CATEGORY_NAMES` minus General, or that `REQUEST_CATEGORIES` (`functions/src/wallRequests.ts`) equals `wallRequestCategoryTags`.

## Recategorize script

- `cd functions && npm run recategorize:walls` is a dry run. It reads stored `visionLabels`, calls no paid service, writes nothing.
- `--apply` writes `category`, `aiCategorized`, `categorizedAt`. Get the owner's OK first.
- It skips Studio walls, walls with a creator or admin picked category (no `aiCategorized` and not General), walls without valid labels, and Gaming or Pastel walls.
- An admin who edits `category` in the console does not clear `aiCategorized`, so the script cannot see that edit. Checked on 2026-11-13: none existed.
- The 2026-11-13 dry run found 67 moves, 2 of them worse: `ekfFrL8tagUJIpVDgG5i` (anime, "Moon" ranks above "Anime") goes to Space, and `mGo0EYRjYKdloYy20iNP` goes to Galaxy. Check those before `--apply`.
- Dated claim: on 2026-11-03 Pastel had 0 Prism walls and Gaming 0 (4 after backfill). Desktop had 6.

## Deploy order

1. `firebase deploy --only firestore:indexes`. Wait until `walls (review, desktopVariant.v)` is ready.
2. `make functions-deploy`. Deploy before the app release, because the server refuses a request tag it does not know.
3. Recategorize dry run, then `--apply` with the owner's OK.
4. If `categories_v1` is set, add the Pastel, Gaming and Desktop entries with their `query` values.
5. Release the app.
6. Run the desktop backfill with the owner's OK. The Desktop tile shows at 12 or more desktop walls.

## Limits

- A remote category gets Prism walls first only when its name is a classifier name. A new classifier name needs a functions change and an app update. A remote category can be followed only when its name matches a classifier name, in any letter case.
- The Prism-first list has no second page. After the first 24, the grid continues with the provider.
- The AMOLED tile is a plain Wallhaven search. Pure black walls are not guaranteed.
- The long-press menu has no analytics event.
