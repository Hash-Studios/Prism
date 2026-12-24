# Daily moment

## Release flag

- Remote Config key `daily_moment_v1`. Local default is on in debug and off in release.
- Keep it off in release until the owner accepts the mobile proof.
- No device run showed a free Pro spin reveal, because the QA account has no Pro subscription.

## Flow decision

- A design review compared chained legacy pages with one shared sheet. The shared sheet owns the step, primary button, dismissal and continuation. This avoids a navigation stack per reward.
- Order: streak, chest, then an available free spin. Startup keeps its existing streak claim.
- The Pro spin can complete the chest bonus, so opening the chest first can forgo that multiplier. The flow keeps the requested order and never promises a doubled chest before the bonus is complete.
- Streak eligibility uses the locked local day. Chest, quests and spin use UTC.
- Closing the sheet does not consume an unclaimed reward.

## Action receipts

- The owner approved the additive `recordWallpaperAction` response change (`questAwards`, `questCoins`, `questReceiptId`, `questReceiptComplete`). Reward amounts, odds, limits and Firestore rules stay unchanged.
- The client shows a positive amount only from a complete, matching receipt. It never computes earnings from a balance difference.
- Approval feedback uses the Creator badge receipt, which has no wallpaper ID. The UI does not attribute it to a wallpaper.
- Receipts stay until account deletion. Expiring them without a request-age contract can let an old request ID count as a new action. Bounded retention needs a separate replay-safe design.

## Deploy (2026-10-30 claim, not re-verified)

- `recordWallpaperAction` and `deleteAccount` were deployed in both regions after owner approval.
- That `deleteAccount` deploy lacks the weekly challenge vote cleanup from master. Deploy `deleteAccount` again from master.
