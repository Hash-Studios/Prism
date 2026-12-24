# Desktop companions

## Decisions and limits

- The server makes a companion only for approved Prism Studio walls. Duo reveal walls are skipped.
- No human reviews a Studio companion. Cloud Vision and the size check decide.
- The flag `studioConfig/current.desktopCompanions` is off by default. New approvals get a companion only after the owner sets it to `true`.
- GPT Image 2.5 has no seed, so its companion is a sibling of the wall, not a pixel match.
- The server never enlarges an image. A creator upload 1920 px wide is enlarged to 2560 px and can look less sharp.
- The Studio daily cap ($2) is shared with the daily candidates.
- Creator upload: the server does not write `desktopVariant` before an admin approves.
- Installed builds have no native resources for the `desktopVersionApproved` and `desktopVersionRejected` kinds. The system banner uses English. The in-app inbox uses the app language.
- Deleting an account keeps an approved desktop version on the wall, because the wall stays as "Deleted Account".

## Cost

- Per wall: GPT Image 2.5 $0.0745. Seedream 4.5 or Seedream 5 Lite $0.0445 (including $0.0045 Vision).
- Backfill dry run on 2026-11-01 (production): 167 Studio walls, 129 eligible, 38 not approved. Total $9.61. At $2 a day it takes about 5 days and competes with the daily candidates.
- The owner must agree before anyone runs the backfill with `--apply`.

## Backfill

- Only a wall approved after the flag is `true` gets a companion from the trigger. Older walls need the backfill.
- `cd functions && npm run studio:desktop-backfill -- --limit=N`. The default is a dry run and calls no paid service. `--apply` spends the Studio budget and needs `STUDIO_SECRET` and the R2 environment variables.
- Resume with `--start-after=<id>` (the last line prints `last=`).

## Deploy order (desktop companions)

1. Rules: `firebase deploy --only firestore:rules`. This makes `desktopVariant` server-only.
2. Functions: `onStudioWallDesktop`, `wallpaperPreview`, `resolveOriginalAccess`, `onWallWebCatalog`, `buildWebCatalog`. Use `make functions-deploy`.
3. Backfill with `--apply`, only with the owner's OK and the cost above.
4. Links Worker: `npx wrangler deploy` in `infra/cloudflare/worker`. Set the `MIXPANEL_TOKEN` variable to the website's public Mixpanel token, so downloads count. Then run `buildWebCatalog` with a force run. This also turns on desktop mode and the `?d=1` link hint.
5. Website. The header links to the desktop pages.
6. Set `studioConfig/current.desktopCompanions` to `true`.

## Deploy order (creator desktop versions)

Do not deploy without the owner's OK. Deploy before a store build that has the new screens:

1. Indexes: `firebase deploy --only firestore:indexes`. Wait until the `desktopSubmissions` index is built.
2. Rules: `firebase deploy --only firestore:rules`. This adds read access to `desktopSubmissions`. No client write changes.
3. Functions: `submitDesktopVersion`, `reviewDesktopSubmission`, `onDesktopSubmissionWallDeleted`, `deleteAccount`. Use `make functions-deploy`.
4. The store build.
