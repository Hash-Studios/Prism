# Spatial Scenes

## Decisions

- The detector downloads the wall itself (https, allowed host, redirects checked) and sends fal a JPEG data URI. A URL passed to fal would make fal fetch the source and bypass Prism's redirect checks.
- A missing `spatial` field means nobody checked the wall. On any detector failure the wall keeps no field, so a backfill can try again.
- The tier thresholds in `functions/src/wallSpatial.ts` are a first guess. Tune them against real iPhones.
- Maps get a content-hashed R2 URL, so caches cannot serve stale bytes after a force run or retry.

## Backfill

- A dry run writes nothing to Firestore and, without `--map-prefix`, nothing to R2. It still downloads each source image and calls fal for every wall it checks, so it costs money.
- `--apply` with `--map-prefix` is refused, so test URLs never reach Firestore.

## Cost

fal bills Depth Anything v2 at $0.00125 per compute second. One call took 3 to 4 seconds in the sample run, so a wall costs at most about $0.005.

## Limits

- An open depth model only approximates Apple's own. iOS can refuse a `great` wall or accept a `none` wall.
- Older `spatial` documents written before `clockProfile` do not include server-side clock-zone scores. New runs attach `spatial.clockProfile` (`clockNearRatio`, `clockEdgeOverlap`, `fgThreshold`, `clockSafeTier`, `suggestedOffsetY`) at zero extra fal cost, and the client Lock Screen Composer (`docs/features/lock-screen-composer.md`) evaluates the cached depth map locally.
- The iOS Simulator has no tilt sensor. A drag tilts the preview instead.
