# Prism verification map

Per feature: how to reach the screen fast, the preconditions, and the quirks. Labels and routes are in `lib/l10n/app_en.arb` and `lib/core/router/app_router.dart`. Confirm each label with `describe` before tapping.

## Baseline

- Run `bin/verify-prism doctor` and require a clean exit. Device rules are in `SKILL.md`.
- A cold state after `launch --fresh` is Welcome (`/onboarding/v2`). A signed-out user on a `_signedInGuard` route lands there too. Report that as the guard working.
- Never type real credentials. Following, blocking or reporting a real account, or anything that pushes to a real user, needs the human's go-ahead.
- Never tap a button that spends coins or money, posts content, or deletes data unless the human approves. Prefer asserting the label only.
- Do not delete proof artifacts.

## Features

| Feature | Reach it | Preconditions | Quirks |
|---|---|---|---|
| [Onboarding and sign-in](./onboarding-signin.md) | `/onboarding/v2` | `launch --fresh` | see file |
| [Home feed](./home-feed.md) | default tab | none for browse | see file |
| [Deep links](./deep-links.md) | `prism://...` | none | see file |
| [Upload](./upload.md) | `Upload` FAB; `/review` | signed in | see file |
| Wallpaper detail | tap a tile; `prismwalls.com/share/<id>` | a feed or search result | Set and Download change the QA device: assert labels only. Report and Block creator show on Prism walls only. Share, Set and preview labels differ by platform. iOS has `Save` instead of `Download`, and no `Make it live`. Android image label is `Wallpaper, Hold for favourite, share, and reset actions. Scroll for details.` Share sheet pages are swipe pages: the tree shows only the selected page and its neighbour. `Instagram` shows only when installed. |
| Search | `/dashboard/search`; `/dashboard/search/users` | none (user search needs sign-in) | A colour chip clears only by tapping the selected chip, not its tooltip node. `Find creators` is a text node, not a button. `Depth Effect` is iOS only. Empty sections under `SKIP_FIREBASE_INIT`. |
| Profile and edit profile | `/user/<id>`; `/edit-profile` | signed in | Edit panel has no Close: use `Back` (asks to discard). Follow, block, report, gift and save change real accounts. Never tap drawer `Log out`. Bio hint ends with a real ellipsis character. Share profile is not `/share-prism`. |
| Rewards and coins | `/dashboard/rewards` | signed in | Never tap `Watch a video` (real ad), `Get one`, `SPIN`, a paid chest `Open`, or a draw ticket. `See all` on Activity shows only after load: wait before calling it empty. `STREAK` eyebrow is not in the tree. `/daily-chest`, `/spin-wheel`, `/leaderboard`, `/draw`, `/coin-history` are guarded. Under `SKIP_FIREBASE_INIT` there is no balance. |
| AI wallpaper | `prism://ai` | signed in; coins for a real run | Never tap `Generate`, `Generate another` or the submit button unless approved: they spend coins or post to moderators. `Set as wallpaper` is hidden on iOS. The sheet button and icon button share the label `Submit for community review`: use `describe`. A blocked-state page is a report, not a pass. Onboarding has its own separate AI step. |
| Notifications inbox | `/notifications` | signed in; Doppler data for push routing | `Clear inbox` and swipe delete remove items: `Undo` at once or use a disposable account. A deleted wall is not a bug. On iOS the `Wall of the Day` preference switch is announced as `1`, not by its title. An empty inbox under `SKIP_FIREBASE_INIT` is not a bug. |
| Settings | `/settings` | works signed in or out | Never drive `Log out`, `Delete account` or the confirm of `Clear cache?`. `Clear all downloads` and `Clear favourite wallpapers` remove real data: cancel the confirm. Row presence depends on platform, sign-in and admin flag. Seasonal decorations can overlap the top right corner. |
| Library and Folders | drawer, `Library` row; `/library?tab=folders` | signed in; a favourite | The bottom-nav `Collections` tab is not the Library. `History` is hidden on iOS. `Make public` is a real public write: stop at its confirm. Delete only a Folder this run made. Long-press the Favourite heart on detail opens `Save to folder`. `/folder/<id>` is guarded. |
| Drops, Shop and Premium | `prism://drops`, `prism://shop`, `prism://premium` | signed in for `/shop` and unlocks; Doppler data | Never tap `Unlock ...`, `Buy for` or any plan or purchase button: real coins or money. Settings `Buy premium` shows the RevenueCat paywall, not `/premium`. With no real offerings `Plans are not available right now...` is expected. Off-season shows `No Drop right now`. |
