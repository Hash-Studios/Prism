# Home screen setups

A setup is a home screen design that a user shares: the screenshots, the wallpaper, the icons, the widgets and, on Android, the launcher. Setups are for Android and iOS. The feature is behind the Remote Config flag `setups_enabled`, which is off by default. Admins always see it, so there are good setups before everyone gets the tab.

## Decisions

- Owner, 2026-12-31: Setups has its own bottom bar tab, next to Home. Old setups are not imported. An approved setup earns no coins.
- New collection. `homeSetups` holds the new setups. The old `setups`, `draftSetups`, `rejectedSetups` and `setupsv3` collections stay as they are for old app builds. The app does not read them. An old setup link opens the Setups tab.
- No links from users. A setup holds the names of its parts. The app makes a store search from the name. A user cannot send people to a web page.
- Hidden parts leave the phone only as a blur. The user taps a widget or a square to hide it, and the squares cover the whole screen, with the status bar and the dock. The app draws the hidden part from a copy that is 14 pixels wide, before the upload. The server never gets the original.
- The server re-encodes each screenshot. This removes the metadata, which can hold a place.
- A person checks every setup. Approve and reject are in Admin moderation, on the Setups tab. A reject also takes down a setup that is live.
- Three reports from accounts older than 7 days take a setup back to review, the same rule as for wallpapers.
- Deleting an account deletes its setups. A screenshot of a home screen is personal. This is different from wallpapers, which stay as "Deleted Account".
- "Get the look" is a checklist. No app can place icons or widgets for the user on iOS or Android. The progress stays on the phone.
- A setup from the other kind of phone gives only its wallpaper.
- One array field, `facets`, serves every filter. Firestore allows one `array-contains` in a query, so one filter is active at a time next to the phone.

## Limits

- Prism cannot recognize a wallpaper in a screenshot. The share page suggests the last Prism wallpaper that the user set or downloaded, and says so.
- Widget detection uses the Home fit grids (`docs/features/home-fit.md`). It can miss a widget. The user can hide any square by hand.
- Two widgets that touch each other are hidden together.
- Tablet screenshots are refused (height divided by width must be 1.6 to 2.6).
- A setup has no web page and no share link. This needs a page in the links Worker.
- Setups are not in the Search tab. The Explore page has its own search.
- Explore counts styles, icons and apps in the newest 60 setups only.
- Installed builds have no native resources for `setupApproved` and `setupRejected`. The system banner uses English. The in-app inbox uses the app language.
- The share page does not keep a draft. Leaving it asks first.

## Quotas

- 5 setups in review for each user.
- Each submission counts as one upload in the daily limit of 30. It does not count against the 3 free wallpapers a week.
- 200 save changes for each user a day.

## Deploy order

Do not deploy without the owner's OK. Deploy before a store build that has the new screens:

1. Indexes: `firebase deploy --only firestore:indexes`. Wait until the 7 `homeSetups` indexes are built.
2. Rules: `firebase deploy --only firestore:rules`. This adds read access to `homeSetups` and `savedSetups`, and accepts the `setups` tab in `layoutPrefs`. It refuses nothing that installed builds write.
3. Functions: `submitHomeSetup`, `withdrawHomeSetup`, `setHomeSetupSaved`, `reviewHomeSetup`, `deleteAccount`, `submitContentReport`, `onContentReportCreated`, `onFollowCreated`. Use `make functions-deploy`.
4. The links Worker, so `/review?tab=setups` opens from the web too. The app does not need it.
5. The store build.
6. Share and approve the first setups with an admin account.
7. Set `setups_enabled` to `true` in Remote Config.
