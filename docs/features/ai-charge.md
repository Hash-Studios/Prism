# AI charge check

- The worker runs an AI generation only when `chargeTxId` (the `transactionId` from `spendCoins`) names a valid ledger debit for this user and tier. Flag: `AI_REQUIRE_CHARGE` in `wrangler.toml` `[vars]`. It is `"true"` today.
- Tier prices (fast 10, balanced 75, quality 100) live in three places: `infra/cloudflare/worker/src/ai.ts`, `functions/src/economy.ts`, `lib/core/coins/economy_config.dart`. Change all three together. No test checks parity yet.

## Decisions

- A paid request is never moved to a cheaper tier. If the budget guardrail would lower the tier, the worker returns 429 `budget_exhausted` and marks the charge `failed`. The app must refund it.
- A `failed` charge is closed. The app must refund and spend again.
- Refund rule for `awardCoins`: refund an `aiGeneration` debit only when the worker status is `failed` or `not_started`. Fail closed when the call fails.
- The evidence endpoint `GET /api/ai/charges/{txId}` needs no sign-in. The random id is the key.
- The worker reads the ledger row with the caller's own Firebase token. No secret is needed.

- A blocked prompt is refused twice. The app checks the same rules before it takes coins (`lib/features/ai_wallpaper/domain/ai_prompt_rules.dart`), and the worker checks again. `ai_prompt_rules_test.dart` fails when the two term lists differ, so change both together. Installed apps keep their old list: they still charge, then refund.

## Limits

- `spendCoins` ignores `status` when it replays a request id, so a refunded id can pass a replay. The worker blocks this because it requires `status` `completed`.
- `spendCoins` accepts `allowPremiumBypass` for any action. A bypass leaves no ledger row, so it fails the check when the flag is on.
- The 15 minute window starts at the ledger `createdAt`. A first call after that fails. A retry after a first success works for 24 hours.
- Expired Durable Object records are deleted only when read. Old unread records stay. Each is small.
- One Durable Object (`global`) holds all charge records, as in the quota design.

## Rollout order (history of the flag flip)

1. Worker with the flag `"false"`.
2. Functions with the evidence check on refunds.
3. App that sends `chargeTxId`.
4. Wait until most users run the new app.
5. Set `AI_REQUIRE_CHARGE = "true"` and deploy the worker. Old app builds then get 402 `charge_required`. Owner decision.

## Test trick

- `sh tool/cloudflare-worker-check.sh` runs the worker, catalog, desktop and agent tests.
- Smoke after deploy: `curl -s https://prismwalls.com/api/ai/charges/spend_test_00000001` returns `{"status":"not_started"}`.
