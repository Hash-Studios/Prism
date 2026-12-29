# Coin packs (roadmap J2)

- Users buy Prism Coins with real money. Each pack is a consumable in-app purchase sold through RevenueCat. The server grants the coins. The app never does.
- Remote Config flag `coin_packs_enabled`. The code default is `false`. Remote Config sets it to `true` for everyone.

## Packs

| Product id | Coins granted | Price (US) | Price (IN) |
|---|---|---|---|
| `prism_coins_100` | 100 | $0.99 | ₹29 |
| `prism_coins_300` | 330 | $2.99 | ₹89 |
| `prism_coins_700` | 840 | $6.99 | ₹199 |
| `prism_coins_1600` | 2080 | $14.99 | ₹449 |

- The id names the base coins. The bonus (0, 10, 20, 30%) is on top.
- Prices keep one base rate: about $0.99 or ₹29 per 100 base coins.
- `docs/REVENUE.md` caps packs at $6.99 or ₹199. `prism_coins_1600` cannot fit at the same rate, so it is $14.99. To keep the cap, do not create that product. The sheet shows only packs that exist in both RevenueCat and server config.
- Prices come from the store through the RevenueCat offering `coins`.

## Decisions

- The webhook body is not trusted for a grant. The grant always comes from a RevenueCat REST read, so a leaked webhook header can at most trigger a check.
- A refund must carry a valid `X-RevenueCat-Webhook-Signature`. Grants do not need it. Refunds cannot be re-checked by REST, so the signature stops a leaked Authorization header from taking coins away.
- A refund takes back the full pack, even when the coins are spent. The balance can go negative.
  - Coins can leave for value that cannot be taken back (tips, gifts, Drops, boosts). Stopping at 0 would let a user buy, spend, refund and keep the value.
  - Every spend checks `balance >= cost`, so a negative balance heals itself.
  - The Rewards page and the coin price sheet say that a refund caused it. Nothing else takes a balance below zero.
  - `resolveOriginalAccess` quotes a negative balance as 0. When the app remembers a debt, it reads the account's real balance once, so the price sheet asks for enough coins and a paid debt does not stay.
  - A flag needs someone to read it. There is no ops queue for coin abuse.
- A refund before its grant writes a `revoked` tombstone, so a late grant never lands.
- Bought coins grant no XP and no quest progress. They spend like earned coins.
- Guests cannot buy.

## Sandbox risk

- Sandbox purchases grant only when `COIN_PACKS_ALLOW_SANDBOX=true`. `make functions-env` always writes `false`. Only `make functions-deploy COIN_PACKS_ALLOW_SANDBOX=true` on the command line writes `true`. The local emulator sets it in `functions/.env.local`.
- Admins are the exception. `verifyCoinPurchase` grants a sandbox purchase to an admin caller (`isAdminCaller`) even when the flag is `false`, so the owner can test the full purchase in TestFlight. The webhook never does this.
  - An admin is a caller with the `admin` claim, or with a verified email that is in `admin_users` or in `config/adminNotifications`. Every email in those two lists can get free coins this way, so keep both lists short.
  - The coins are real production coins. The ledger row and the receipt say `environment: sandbox`. Remove them after the test.
  - The webhook is no backup for an admin's sandbox purchase. If the app shows "pending" and the coins never come, buy again.
- Everyone else gets `refused/sandbox_not_allowed` for a sandbox purchase that the normal lookup finds, such as a TestFlight purchase. App builds with the test purchase message show "This was a test purchase. You were not charged, and no coins were added." Older builds show the general "could not add coins" message. App Review buyers see this message too.
  - An Xcode StoreKit purchase is different, because the normal lookup does not find it. The server answers `not_found`, and the app tries again and then shows "Your purchase is pending." The coins never come.
- With sandbox on, or for an admin, a lookup that misses reads RevenueCat once more with `X-Is-Sandbox: true`. RevenueCat shows Xcode StoreKit purchases only to that read. For everyone else, the server never sends this header.
- A refund ignores the flag. A sandbox receipt stays refundable after sandbox goes off.
- Apple App Review buys with sandbox accounts against the production backend. With sandbox off, a reviewer gets no coins.
- Before you submit the consumables for review, either keep the flag off for the review build (the reviewer then cannot find the packs, and Apple may ask for them), or turn sandbox on in production only for the review window. The ledger row keeps `environment`, so sandbox grants are easy to find and remove.
- The first review (3.36.1, 2026-12-12) kept sandbox off. The review notes said that a review purchase gets no coins. Apple approved the 4 packs.

## Limits

- `REFUND_REVERSED` (App Store only) is ignored. A refund Apple reverses stays revoked. Grant it back by hand on request.
- The webhook does not sync subscriptions. `syncSubscription` and `reconcileSubscriptions` own premium.
- The RevenueCat v1 customer record must list `store_transaction_id` on non-subscription entries. Without it the purchase stays `not_found` (pending).
- A refund for a deleted account marks the receipt `revoked` and writes no ledger row.
- Xcode StoreKit test webhooks send `transaction_id` as `StoreKitTest_Transaction_<hash>_<n>`. RevenueCat REST lists the same purchase as `store_transaction_id` `<n>`. These webhooks never match, so they get `503` until RevenueCat stops retrying. The callable grants Xcode purchases. Real App Store and Play events use the real store id. With sandbox off, these events get `200`.
- Xcode StoreKit transaction ids are small numbers (`1`, `2`). They start again after you delete the test transactions in Xcode. A reused id hits the old receipt in production Firestore and grants nothing.
- Keep a pack in `coinPacks` until it is gone from the stores and the `coins` offering and no purchases or refunds are in flight. A refund for a no-longer-configured product that arrives before its grant leaves no tombstone.
- Open owner decision: when RevenueCat merges two real Prism accounts (aliases), the v1 record can list one purchase for both. Today the first eligible account is paid, once. Option 1: keep that. Option 2: hold such purchases as pending for manual reconciliation. Recommended: 2.

## Owner setup

Do these in order. The PR does none of them.

1. App Store Connect: create 4 consumable in-app purchases with the product ids and prices above, a display name and description in each store language, and a review screenshot.
2. Play Console: create 4 one-time products with the same ids and prices. Activate them.
3. RevenueCat: import the 8 products. Create the offering `coins` with 4 packages, one per pack (custom package ids, for example `coins_100`). No entitlement is needed.
4. Generate a long random string. Store it in Doppler `prd` as `REVENUECAT_WEBHOOK_AUTH`.
5. RevenueCat: Integrations, Webhooks, add `https://us-central1-prism-wallpapers.cloudfunctions.net/revenueCatWebhook`. Set the Authorization header to the string from step 4. Environment: both. Turn on HMAC signing and copy its signing secret into Doppler `prd` as `REVENUECAT_WEBHOOK_SIGNING_SECRET`. Without it, every refund gets `401` and refunded coins stay with the user.
6. Run `make functions-secrets-sync`. It syncs every name in `FUNCTIONS_SECRETS`, including both new ones.
7. Write `coinPacks` into `economyConfig/current` (or keep the defaults in `economy.ts`).
8. Deploy functions: `make functions-deploy`.
9. Ship the app.
10. Run the sandbox proof gate below. A RevenueCat dashboard test event is not proof: its type is `TEST`, so the webhook returns `200` without a grant or a refund.
11. Turn on `coin_packs_enabled` in Remote Config.

## Local test tricks

- Local QA uses no real store and no real RevenueCat. Use a checkout without real native Firebase config (`ios/Runner/GoogleService-Info.plist`, `android/app/google-services.json`). The QA preflight in `prepare` refuses them.
- `node tool/coin_packs_qa.cjs` runs the real callable and webhook in the Functions emulator. Run `seed` only while no checkout or webhook is in flight. It deletes only `qa-viewer`'s pack rows, receipts and throttle.
- Real store from Xcode: `ios/Runner/PrismCoins.storekit` lists the 4 consumables. Select it in the Runner scheme (Run, Options, StoreKit Configuration) and run from Xcode. `flutter run` does not apply a StoreKit file. RevenueCat accepts these local transactions only for allowlisted users: Project Settings, General, Sandbox testing access, "Allowed App User IDs only", then add the Firebase uid. Put the setting back after the test, because it also refuses TestFlight sandbox purchases from users not on the list.
- `simslim` turns StoreKit off on pool simulators. Run `simslim enable <udid> store` first.

## Sandbox proof gate

Run this before `coin_packs_enabled` goes on.

1. Deploy the two functions with sandbox on: `make functions-env COIN_PACKS_ALLOW_SANDBOX=true`, then `firebase deploy --only functions:verifyCoinPurchase,functions:revenueCatWebhook`.
2. Buy one pack in the app. The app shows the new balance. Exactly one `coinTransactions/ctx_coinpack_<tx>` row and one `granted` receipt with `environment: sandbox` exist.
3. Replay the purchase event to the webhook. It returns `200`. The balance and the rows do not change.
4. Send a refund without a signature: `401`. Send it signed: `200`. The balance drops by the pack, `ctx_coinpack_refund_<tx>` exists, and the receipt is `revoked`. A second signed refund and a later purchase replay change nothing.
5. Keep one granted sandbox purchase. Deploy with `make functions-env` (sandbox `false`). Send a signed refund for it: `200`, `revoked`. A sandbox receipt stays refundable.
6. Turn on `coin_packs_enabled` only after steps 2 to 5 pass.

## Live state (2026-12-24)

| Part | State |
|---|---|
| App Store Connect | The 4 consumables are `APPROVED`. They were submitted with 3.36.1 (382). |
| Play Console | The 4 one-time products are active. |
| RevenueCat | Offering `coins` has the 4 packages on iOS and Android. Webhook URL, Authorization header and HMAC signing are set. Sandbox testing access is back to its old value. |
| Secrets | `REVENUECAT_SECRET_KEY`, `REVENUECAT_WEBHOOK_AUTH`, `REVENUECAT_WEBHOOK_SIGNING_SECRET` are in Doppler `prd` and Firebase. |
| Functions | `verifyCoinPurchase` and `revenueCatWebhook` are live in `us-central1`, deployed from PR #959. |
| Sandbox | `false` in production, except for admins once this change is deployed. It was `true` only for the proof. |
| Proof | Steps 1 to 5 passed on the iOS Simulator with an Xcode StoreKit file. Android is not verified. |
| Flag | `coin_packs_enabled` default is `true` (template v103). The old conditions for Android and for iOS 3.36.1 and later also give `true`. 3.36.0 (381) and later read the flag. |
| Sales | No real purchases from 2026-12-12 to 2026-12-24. `coinPackReceipts` has only the 2 sandbox proof receipts. |
