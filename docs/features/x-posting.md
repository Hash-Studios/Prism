# X posting

Backend only. Scheduled functions post wallpapers to the @PrismWallpapers account on X. The owner sees each post in a private Telegram chat an hour before it goes out and can skip it. The code is in `functions/src/social/`.

## Decisions

- Posts carry no link and no link reply: X bills a post with a URL at about $0.20 against about $0.015 for a plain post. Links live in the account bio and a pinned post.
- Automatic retries never intentionally resend a possibly accepted create. X provides no exactly-once guarantee. Owner-requested retries can duplicate a post if the owner misses it on the account.
- A network error or 5xx on the create call can mean X made the post, so the doc stays `posting` and is reconciled against the account's own posts. With no match after 30 minutes it becomes `uncertain` and the owner gets **Post again** and **Leave it**.
- Posts go out without an approval (owner decision, 2026-12-24: 176 approvals and no skip in six weeks, and 20 posts lost to a missed press). `requireApproval: true` brings the Approve button back for posts prepared after the change.
- The preview arrives about an hour before the post, with a **Skip** button. With `requireApproval` it arrives when the post is prepared, because the owner needs the time.
- No image is flagged, because X hides a flagged post ("Content warning: Nudity") and its reach drops to almost zero. Vision still rejects the walls closest to nudity.
- With no review, `sketchyPerPost` walls reach the account unless the owner presses Skip. Tags and Vision cannot prove what is in a picture. Set it to `0` for SFW grids only.
- The bot sends a Telegram message when X refuses a post, when a post expires, and after the 10:00 run for slots that could not be built. A failed message about a post is sent again by the next publish run.
- A post built after its slot time (the 10:00 run can still build the 09:30 slot) goes out at once, with no preview.
- A Wallhaven wall with no tags is never used, because the tag checks prove nothing about it.
- Wallhaven captions name the theme without claiming the image is available in Prism.
- Hashtag test, from 2026-12: one of the day's two stills carries `#wallpaper`, and the slot alternates daily (`hashtagLine` in `content.ts`). The Sunday Wall of the Day post is not part of it. Compare `metrics.post` of stills with and without `#`.
- Theme list: minimalism, city, night (mixed styles) and cars (neon cities, not cars) were dropped after a look at their top walls.
- Franchises get the most views (star wars 2.3 times a normal post of the same format, batman 1.7, on data to 2026-12-22), so the 17:00 still comes from `FRANCHISES` (a Studio wall fills in when Wallhaven fails) in `content.ts`, and half the set themes are franchises. Dragon ball, one piece, lord of the rings and dark souls are new and unmeasured: check their numbers before you add more.
- A set uses one art style (medium from tags), so a Batman set becomes a comic-art set. Nature themes marked `untagged` may also use walls with no style tag: those are nearly all photos. Subject themes may not, because their untagged walls mix styles.
- A Wallhaven wall can return after 90 days, a Prism wall after 60.
- Takedown: delete the post on X and add the Wallhaven id to `blockedIds`.
- Telegram albums take 10 images, so a 12-wall set preview arrives as 2 albums. X takes up to 20.
- The Wallhaven rate limiter (45 requests per rolling minute) is process-wide. Separate function instances do not share it.

## Setup (owner)

1. Secrets (Secret Manager): `X_API_KEY`, `X_API_SECRET`, `X_ACCESS_TOKEN`, `X_ACCESS_SECRET` (OAuth 1.0a user tokens for @PrismWallpapers, Read and Write), `SOCIAL_TELEGRAM_BOT_TOKEN` (a new bot, not the channel bot), `SOCIAL_TELEGRAM_OWNER_CHAT_ID` (the owner's private chat with that bot). All six must exist before deploy, even in dry run.
2. Deploy `socialPrepare`, `socialPublish`, `socialMeasure`, `socialTelegramWebhook`. Then force-run `socialPrepare` once, so it registers the Telegram webhook.
3. Create `socialConfig/current`:

   ```json
   {"enabled": true, "dryRun": true, "slots": {"am": true, "noon": true, "set": true, "eve": true, "night": true},
    "sketchyPerPost": 2, "requireApproval": false, "blockedTags": [], "blockedIds": []}
   ```

4. Dry run. Every post previews in Telegram and ends as `dry_run`. Nothing goes to X. Each `socialPrepare` run rebuilds the prepared day's never-attempted posts with new walls and sends new previews. Attempted posts stay intact. A live run keeps existing content but retries empty or failed builds (`no_content` or `build_failed`).
5. Set `dryRun` to `false`.

Kill switch: `enabled: false`.

## Before going live (phase 0)

- Post a test panorama from a test account. Check that X shows the 3 panels in order after a tap, on iOS and Android.
- Check the `sensitive_media_warning` payload of `POST /2/media/metadata` on a test image. `x.ts` sends `{adult_content: true}`.
- Check the pay-per-use price: about $0.015 a post (no URLs, so about $2.25 a month at 5 posts a day).
- Calibrate `FLAT_PANEL_STDEV` in `content.ts` on real After Dark companions.

The sensitive metadata payload remains a launch blocker until phase 0 validates that X applies the warning. Offline tests prove fail-closed handling of metadata errors, not that X honors the payload.

## Not built yet

Lock screen setup (P3), creator spotlight (P4), video (P6), weekly report. See the plan in `docs/growth/x-posting-plan.md` (local only).
