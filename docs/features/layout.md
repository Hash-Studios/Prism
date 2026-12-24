# Layout

## Decisions

- Sync with the account (`usersv2/{uid}.layoutPrefs`) is last change wins, the same rule as the theme. The feed tab stays on the device and does not sync.
- The win-back pushes on day 7 and day 14 send `feed: latest` (issue #569). Older builds ignore `feed` and open Home.
- A deep link or a push to a hidden tab still opens that tab. The bar only changes what it draws.
- No layout makes the tab pill or a control smaller. Each target stays 44 points or more.

## Limits

- The pinch position after a density change is approximate. Headers and mood rows change the scroll offset.
- On a narrow screen with one-handed controls, notifications are one more tap away: avatar, then **Notifications**.

## Deploy order

- `layoutPrefs` is an optional field on `usersv2`. Deploy `firestore.rules` (`firebase deploy --only firestore:rules`) before a release that writes it. Else the write is refused. The app only logs the refused write.
- One-handed controls add the optional bool `oneHanded` (issue #587). Deploy the rules first, then release the app. If the app ships first, the account write is refused only while the switch is on. The device copy still works.
- The win-back change in `functions/src/winBack.ts` needs a functions deploy.
- An older app ignores `oneHanded`. When it changes the layout, it writes the map without `oneHanded`, so the switch goes back to off on other devices.
