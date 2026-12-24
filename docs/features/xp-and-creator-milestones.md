# XP and creator milestones

## Decisions

- XP measures lifetime progress and weekly leaderboard activity. Coins remain a spendable balance. Changing a coin payout, buying Pro, or a larger random payout does not change the XP for the same activity.
- Ads, wheel spins, the legacy Pro spin and daily bonus, referrals, refunds and purchases award no XP. The bonus quest can double chest coins, not chest XP.
- The wheel's former XP slots pay 1 and 2 coins. A configured wheel containing XP slots falls back to the coin-only default table. Replaying a historical spin receipt cannot award XP again.
- The legacy `perCoinEarned` field stays readable for installed clients. The new server and client do not use it to award XP. Rank thresholds are unchanged.
- Creator milestones count historical contributions (approved wallpapers, and unique member accounts that first favourite a creator's work), not current favourites or usage. A member counts once across all of a creator's wallpapers and all weeks.
- No historical totals are imported. The first observed approval after rollout can count once even if the wallpaper was approved before tracking began.
- Older wallpapers without trusted upload ownership evidence do not qualify automatically. A current email address alone cannot prove who uploaded old work.
- Audience members must be another active, verified account with a permanent sign-in provider, at least 7 days old when the favourite was created. At most 20 new creator relationships qualify per member per UTC day. These limits do not restrict saving favourites.
- Account deletion writes a server-only deletion barrier first, so cleanup cannot race a new award. Other creators keep their historical counts and XP. A minimal UID barrier stays to reject delayed events.
- The client uses the server's absolute XP snapshot and never adds the awarded amount locally. A reply from an older backend triggers reconciliation.

## Deploy order

Deploy the `creatorMembers.memberUid` collection-group index and the daily rate expiry policy first. Wait until the index is ready before deploying functions, because account deletion depends on it. Then deploy functions before releasing the client. Deployment and store release are separate actions.

Installed older clients can temporarily show their old optimistic XP estimate until a server refresh corrects it. No production backfill or remote configuration change is included.
