# Notifications

## Platform notes

- Prism asks for the permission after a set or a save, on the first Home after an onboarding wallpaper, and on Home after the third wallpaper page of a session (`askAfterBrowsing`). The last one is there because most new people set nothing: in December 2026, 62 of 80 new Android users were never asked. After "Not now", browsing does not ask again for 14 days. It waits 2 minutes after another prompt, and the daily sheet stays closed for the rest of that day. Someone who goes back to Search or Collections is asked the next time they close a wallpaper onto Home.
- Android: the OS permission can be `denied` before the first ask, so the app can ask again. The banner opens the app notification settings.
- iOS: `provisional` access delivers quietly, so the app can still ask for full access. The banner opens `app-settings:`. The app badge clears natively when the app becomes active (`ios/Runner/AppDelegate.swift`). The server no longer sets `aps.badge`.
- Every notification type is free. Campaign pushes can target the `premium` or `free` topic (`syncPushTopics`).

## Decisions

- Topic digests, folder digests and the follow digest are single daily pushes at fixed local times: folder 13:00, topic 16:00, win-back 18:00, follow 19:00. So one person never gets two at once.
- The day 2 win-back push goes out only when a wall that a free user can open went public after the person's last open. It names up to 3 picked interests and opens the category page of the first one. Without a match it opens Latest. Gaming and Pastel open Latest too, because builds before 3.20.0 have no page for them and show another category. Walls tagged `anime` never count, because the app hides them by default and the server cannot read that setting. With no new wall it sends nothing and tries again the next evening. One person gets it at most once in 7 days, because each open restarts the sequence.
- The day 2 push reuses shipped copy keys, so it needs no app release. The interest names are English in every language.
- Gallery push cap: at most 1 gallery push a day from Wall of the Day and Drop. On the UTC day a drop goes live, the Drop push is the gallery and Wall of the Day keeps a single image (`dropOwnsGallery`). The follow digest always uses a single image. The topic digest is a personal opt-in push with its own gallery, so a user who follows topics can get 2 gallery pushes on one day.
- Gallery pushes show only approved walls a free user can open. The Drop live push is the exception: it shows the walls of that drop.
- Follow digest replaced per-upload posts topics for builds that have it. Older builds keep the per-upload topic pushes from `onWallApproved` (unchanged). Scoreboard 2026-10-17 to 2026-10-28: `post` had 13,194 sends and 0 taps (all on 2026-10-20 and 21). `wotd` had 1,916 sends and 13 taps. Topic sends count once per message, not per device. The data does not show that per-upload pushes work better for users who follow one creator, so every build with the digest gets it.
- Topic pushes reuse shipped native copy keys so builds without new keys still work. Wall of the Day uses `notif_push_wotd_for_audience_*`. Drop uses `notif_push_drop_live_title`.
- Native FCM resources do not evaluate Flutter ICU plurals, so count-bearing copy uses count-neutral sentence templates with the number as a placeholder.
- Topic digest push text has no generic Portuguese (`pt`) version. Those devices get the English text. Background banners show the English topic name. The inbox and foreground banner show the localized name.
- The remix and Editors' Choice notices have no native localization keys. Their inbox copy is localized in `lib/features/in_app_notifications/domain/notification_copy.dart`.
- Posts topic uid lookup needs one profile read. If it fails, the app keeps the email prefix topic only and retries at the next sync. The email prefix topic is shared by creators with the same prefix, so old creators can leak another creator's pushes through the legacy topic.

## Personal pushes and token binding

- `sendToUser` sends only to a token in `usersv2/{uid}/private/session` that is a string with `fcmTokenBindingVersion: 1` and `fcmTokenBindingToken` equal to `fcmToken`. No UID or email-prefix topics carry personal payloads.
- Legacy tokens (`usersv2.fcmToken`, or private-session tokens without the marker) fail closed. There is no safe server backfill, because a stored token cannot prove which account owns the device. Users need a client that rotates and binds the token.
- Legacy inbox nudge (temporary, for builds up to v3.9.0): when a recipient has no bound token, `sendInboxNudge` sends one push to `'u_<uid>' in topics || 'u_<uid>_loc_v1' in topics`, with text "Prism" and "You have a new notification.", only `route: announcement` and the collapse key `prism_inbox_nudge`. It carries no content. It is not on the scoreboard. Remove it after a release or two of adoption.
- The token-binding client and this backend gate must both ship. No function deploy or app release was run as part of that change. Older registrations get only the legacy nudge until an updated app refreshes its token.
- Direct-token localization is on only when `private/session` has `notificationLocalizationVersion: 1` and `notificationLocalizationToken` equal to the current `fcmToken`. The marker token avoids treating a token from an older client as capable when a stale version field remains.
- Topic localization: topics use the `_loc_v1` suffix for clients with native notification resources. During the migration Functions send each topic push to both the legacy topic and its `_loc_v1` topic. The app subscribes to the localized topic, then removes its legacy subscription. Deploy the Functions update before releasing the app, so new clients never depend on a server that only sends to legacy topics.
- Topic digest: the token sync writes the session on each app start, so the device that opened the app last gets the digest pushes. Sign-out clears the token only when it is still this device's token.
- Wall of the Day: the 09:00 local push goes to bucket topics. Devices east of about +05:30 get the previous day's pick (their 09:00 is before 03:30 UTC). The bucket job accepts a pick up to 30 hours old (`MAX_PICK_AGE_MS`). This follows from the code and was not confirmed on a live device. The legacy topic `wall_of_the_day` still gets the 03:30 UTC send for old clients, and only that send writes an inbox doc.
- Win-back: deploy the `usersv2` index on `appOpenTimezoneOffsetMinutes` + `lastAppOpenAt` before it, or the job fails.
- Topic digest cost at 10,000 followers (an estimate, not a measurement): worst case about 155,000 reads a day. A test runs 10,000 users in one offset on the fake database. The real time limit is not measured. To watch the job on the Firestore emulator, run `firebase emulators:exec --only firestore --project demo-prism "node tool/qa_topic_digest.mjs /tmp/topic-qa"` after `cd functions && npm run build`. The second run must send nothing.

## Creator news (rejection, undo, hidden comment)

- `rejectWallForReview`, `undoWallRejection` and `setCommentState` write the inbox entry in their own transaction (`queuedNotificationDocument`). `onNotificationCreated` claims it and pushes once. If an undo deletes the entry before the claim, no push goes out. If the push has gone out, the undo writes a `wallRestored` entry with the same collapse key, which replaces the banner.
- A phone that already synced the rejection keeps that row in its local inbox until a full refresh. The `wallRestored` row above it explains the change.
- Admin apps from 3.18.0 to 3.41.0 also write their own "Wallpaper Rejected" entry. `onNotificationCreated` deletes an entry with `push_kind: rejection` and no `message`. It keeps and pushes the entry when the archived wall has no `rejectionOperationId`: an app older than 3.18.0 rejected it without the callable, so no other notice exists. Remove these rules when no admin uses such builds.
- The hidden comment notice names no reporter and leaves out the comment text.
- `sendReviewQueueSummary` (04:30 UTC) sends each admin one count of the creator walls that wait. Prism Studio walls, Drop walls and approved scheduled walls do not count. Pro walls still get their own ping on upload. A wall held after reports counts its wait from the hold.
- Deploy `rejectWallForReview`, `undoWallRejection`, `setCommentHidden`, `onContentReportCreated` and `sendReviewQueueSummary` first, then `onNotificationCreated`, all before the app release. In the other order, `onNotificationCreated` deletes the admin app's entry while the old callable writes none, so a rejection in that gap reaches nobody. In this order the worst case is two messages. The new admin app writes no rejection entry of its own.

## iOS Notification Service Extension

- TestFlight needs the GitHub secret `IOS_NOTIFICATION_SERVICE_PROVISIONING_PROFILE_BASE64`: an App Store profile for `com.hash.prism.NotificationService`. `.github/workflows/testflight.yml` needs it.
- The iOS 27.0 Simulator cannot make notification thumbnails (QuickLook error 102) for any attachment. The collapsed gallery thumbnail is not proven on a simulator. The expanded image and the clipping rect values in the system log are proven.

## Deploy order

Deploy the backend before the client. The dual-topic sender must be live before clients switch to `_loc_v1`. Commands are in `docs/features/backend-deploy.md`.

1. Firestore indexes.
2. Cloud Functions (`sendWallOfTheDayBuckets` is new).
3. Cloud Functions for gallery pushes and the follow digest. `sendFollowDigests` is new. `wallOfTheDay`, `sendWallOfTheDayBuckets` and `sendDropPushes` now need the R2 secrets. Deploy them before the client release, because new clients leave the posts topics.
4. Cloudflare worker, then web.
5. Client release.

If the client ships first, new builds leave `wall_of_the_day`, and the bucket topic gets no push until `sendWallOfTheDayBuckets` is live. Those users get no Wall of the Day push.

Topic digest order:

1. Firestore rules.
2. Indexes: the composite index `topicAlerts` + `followedTopicsOffset` and the field index `followedTopicsOffset`, both on the collection group `private`. Wait until ready.
3. Functions (adds `sendTopicDigests` and the topic token to `sendToUser`).
4. Release the app.

## Limits

- Win-back pushes reach only signed-in accounts, because only a signed-in open writes `lastAppOpenAt`.
- An inbox row of a gallery push opens the lead wall, not the gallery page.
- Pushes that open as a deep link (a `url` in the payload) are counted by `push_opened` only when the app calls `trackPushOpened` for them.
- Tombstones and the clear time are local to one device. A second device shows the item again. After 500 deletes the oldest tombstones drop, so a forced or first sync (30-day backfill) can bring back an old item.
- Old clients that only know the email-prefix topic get no personal pushes when a user doc exists for the email. Shipped clients subscribe to `u_<uid>`.
- Push delivery, the OS permission banner, the OS prompt and the app badge clear need a real device. Automated tests use fakes.
