# Wallpaper comments

- Text and emoji only. No stickers or GIFs. Guests can read, not post.
- The server owns every write.

## Why the count is not on the wall

- Every write to a `walls/{id}` doc starts 12 Firestore triggers. One of them, `onOwnedWallWritten`, runs with 1 GiB and concurrency 1, and retries a GitHub and R2 conversion for each approved wall that is not protected. A count on the wall doc would start all of them for each comment.
- The count lives in `wallpaper_stats/{wall id field}.comments`. That doc has no triggers, and the app already reads it for favourites.

## Open product decision

- A delivered push or stored inbox preview can keep comment text after the comment is hidden. A delivered push cannot be recalled.
- Option A: keep previews with this limitation. Option B: remove comment text from push and inbox bodies.

## Push localization

- The push sends English title and body. Installed builds that advertise localization version 2 lack the native keys `notif_push_wall_commented_title`, `notif_push_wall_commented_title_untitled` and `notif_push_wall_commented_body`. The keys ship in this build.
- Turn on native localization for `wallCommented` only after a new localization version is advertised.

## Kill switch

- Remote Config `comments_enabled` (string). Default on. `false` or `0` hides the comments button and `addComment` returns `comments_disabled`. The server caches the value for 60 seconds.

## Deploy order

1. Firestore rules.
2. Firestore indexes. Wait until the `comments` index is ready.
3. Functions: `addComment`, `deleteComment`, `setCommentHidden`, `submitContentReport`, `onContentReportCreated`, `deleteAccount`.
4. Then release the app.
