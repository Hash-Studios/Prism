# Creator tips

## Decisions (farming check)

- Tips mint no coins. Alts must earn coins first (ads, streak, quests).
- The receive cap is 100 coins a creator a UTC day. It is cut from 300. 100 is below the 210 coins one honest account earns a day from ads alone, so a ring of alts cannot out-earn a real user. Raise it with real data.
- No fee and no burn. Nothing pays out for a received tip. A burn would tax honest creators and leave the faucet the same.
- `tipCreator` never calls `grantXp`. A received tip counts for no quest, badge, leaderboard, rank or creator milestone.
- `tipSent` is not refundable.
- "Tipped by N" shows only at 3 or more, with no names or amounts. Senders must be verified, not anonymous, and 7 days old. 3 alts can still fake it for 30 coins. Accepted.
- The app turns off the Send button for an account under 7 days old and shows when it opens (`lib/core/coins/coin_send_age.dart`, also used by Pro gifts). It reads the Auth creation time, the same source as the server. An unknown age leaves the button on, and the server decides.
- Caps reset at 00:00 UTC. A burst across midnight can reach 2 times a cap. Accepted.
- Prism Studio has no Auth user, so it cannot get tips.
- UID parts in tip, ledger and rate doc IDs are escaped with `encodeURIComponent`, and `_` as `%5F`, so UIDs with underscores stay apart from the key delimiters.
- Cash revenue share is out of scope. It needs payouts, tax forms and KYC per country, and a ledger that can convert coins to money. Track it as its own project.

## Deploy order

- No rules or index change.
1. Functions: `tipCreator`, `getCreatorStats`, `deleteAccount`.
2. Then the store build.

## Local proof

- Use `tool/creator_stats_qa/`.
- Start: `bash tool/creator_stats_qa/start.sh demo-prism`.
- Seed: `QA_IMAGE_HOST=127.0.0.1 node tool/creator_stats_qa/seed.cjs demo-prism`, then `node tool/creator_stats_qa/seed_tips.cjs demo-prism`.
- Build the fan app with `CREATOR_STATS_EMULATOR_ACCOUNT=other` and the creator app with `creator`.
- Open the wall with `prism://share/qa-creator?source=prism` and the profile with `prism://user/qa-stats-creator`.
- firebase-tools 15.15 binds `admin.firestore` in the functions emulator, so `admin.firestore.Timestamp` is undefined and the callable fails. Patch `functionsEmulatorRuntime.js` to `return target.firestore;` for the run, then restore it.
- FCM does not run in this harness. Prove the push on the iOS Simulator with `xcrun simctl push` and the APNs payload that `fcmMessage` builds.
