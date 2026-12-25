# Daily moment

## Release flag

- Remote Config key `daily_moment_v1`. It is `true` for everyone: the owner turned it on on 2026-10-31, and it was still on when read on 2026-12-25. Builds before 3.17.0 ignore it.
- Without a Remote Config value the app falls back to on in debug and off in release.
- A change here reaches every user with the next release.
- No device run showed a free Pro spin reveal, because the QA account has no Pro subscription.

## Flow decision

- A design review compared chained legacy pages with one shared sheet. The shared sheet owns the step, primary button, dismissal and continuation. This avoids a navigation stack per reward.
- Order: streak, chest, then an available free spin. Startup keeps its existing streak claim.
- The sheet loads the chest in the background while the user looks at a paid streak, so Continue does not wait for a cold server. It skips this when the streak can be bought back, and a failure stays silent until Continue loads again. If the balance moves during that call, the app reads the balance again.
- The Pro spin can complete the chest bonus, so opening the chest first can forgo that multiplier. The flow keeps the requested order and never promises a doubled chest before the bonus is complete.
- Streak eligibility uses the locked local day. Chest, quests and spin use UTC.
- Closing the sheet does not consume an unclaimed reward.
- The sheet opens on its own once per local day. It opens once more on a later visit that day only when the user closed it with just the streak done and never saw the chest. A user who saw the chest and closed it is not asked again.
- In the first session the reward and badge sheets wait until the user opened a wallpaper. The coins are granted at sign-in either way.
- The daily and badge sheets hold the startup prompt slot only while they are open (`StartupModalSlot.holdWhile`). Keeping it for the whole session would block the rating and notification prompts for people who open Prism once a day.
- A phone ahead of UTC starts its streak day before the chest resets. The Today card then names the next chest instead of "Today is complete".
- "New walls since your last visit" counts reviewed walls by `createdAt`. It includes walls of creators the user blocked.

## Action receipts

- The owner approved the additive `recordWallpaperAction` response change (`questAwards`, `questCoins`, `questReceiptId`, `questReceiptComplete`). Reward amounts, odds, limits and Firestore rules stay unchanged.
- The client shows a positive amount only from a complete, matching receipt. It never computes earnings from a balance difference.
- Approval feedback uses the Creator badge receipt, which has no wallpaper ID. The UI does not attribute it to a wallpaper.
- Receipts stay until account deletion. Expiring them without a request-age contract can let an old request ID count as a new action. Bounded retention needs a separate replay-safe design.

## Deploy (2026-10-30 claim, not re-verified)

- `recordWallpaperAction` and `deleteAccount` were deployed in both regions after owner approval.
- That `deleteAccount` deploy lacks the weekly challenge vote cleanup from master. Deploy `deleteAccount` again from master.
