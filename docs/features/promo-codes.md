# Promo codes

## Decisions

- Pro days on iOS: App Review guideline 3.1.1 requires In-App Purchase for Pro access on iOS. The old Enter Code feature was removed for this reason (commit `460bd315a`). The server refuses a `premiumDays` code when the client sends `platform: ios` (`premium_not_on_ios`). Coin codes work on both platforms. On iOS, Pro offers go through App Store offer codes.
- `platform` comes from the client and is not attested. It rejects normal iOS app requests. It does not stop a modified client from claiming Android, or an Android pass from later being used on iOS.
- Farming policy: verified email and optional Auth-age rules slow account creation but do not establish one human per account. The real control is the budget: `maxRedemptions` times the amount. Keep giveaway codes small. No stronger identity or device restriction was added.
- Minimum code length is 10 for all codes (brute force: random codes have about 10^15 values, short vanity codes are the risk).
- The IP rate limit uses the last `X-Forwarded-For` hop. Once the miss limit is reached, all new attempts from that IP are refused, including valid codes. A shared proxy address can block unrelated users.
- `giftPremiumPass` keeps `max(now + 24 h, current end)` so a gift never shortens a longer promo pass. Promo days stack from the current end.
- Document paths, ledger IDs and logs never hold the code. `codeId` is a hash. Analytics carry source, type, reason or platform, never the code.
- A paid subscriber redeeming a `premiumDays` code gets `already_premium`. The code is not used up.
- The old `codes` collection is not used. Its rules stay admin-only.

## Before a giveaway (owner)

- Verify the trusted proxy chain on the real callable deployment. Google's external Application Load Balancer can append both the client IP and its own IP to `X-Forwarded-For`, so its last hop is not always the client. Do not switch to another hop without checking which proxies are trusted.
- After the functions deploy, send wrong-code requests from phones on different public networks and inspect the `promoRedeemRate` document IDs. They must not all share one `ip_` counter. Also check that an attacker-supplied `X-Forwarded-For` prefix does not change the counter for the same client. A shared address blocks unrelated users after 30 misses. A spoofable address lets attackers evade the limit. Fix both before a giveaway. Local mocked headers prove neither.
- Local tests do not prove deployed proxy headers, real Firestore contention, device behaviour or App Review acceptance.

## Batch codes for a giveaway

```sh
cd functions
npm run promo:create -- --project <id> --count 50 --type coins --amount 100 --expires-days 30 --label "Giveaway" --dry-run
npm run promo:create -- --project <id> --count 50 --type coins --amount 100 --expires-days 30 --label "Giveaway" --out codes.csv
```

- A failed batch leaves earlier rows in a partial CSV. Inspect it before retrying. A crash between creating a code and saving its row can leave that code out of the CSV.
- On iOS, the admin form offers coin codes only.

## Deploy order

All of these go before the store build that ships the redeem UI:

1. Firestore rules: server-only `promoCodes`, `redemptions`, `promoRedeemRate`.
2. Firestore indexes: the TTL policy on `promoRedeemRate.expiresAt`.
3. Functions: `redeemCode`, `createPromoCode`, `listPromoCodes`, `setPromoCodeDisabled`, `giftPremiumPass`.
4. Cloudflare Worker: `/redeem` as an app page, and `/redeem` and `/redeem/*` in the Apple app site association.
