# Prismwalls Deep Links (Cloudflare)

The Worker in `worker/` serves short links, link preview cards, the app-link association files and the AI generation API. Routes are in `worker/src/index.ts`.

## Worker setup

1. Install Wrangler and authenticate: `npm i -g wrangler`, then `wrangler login`.
2. Ensure KV namespace IDs and optional R2 bindings are set in `worker/wrangler.toml`.
3. Ensure route bindings include `prismwalls.com/.well-known/*`, `prismwalls.com/apple-app-site-association` and the existing API and deep-link routes.
4. Set required secrets:

```bash
cd infra/cloudflare/worker
wrangler secret put BROWSER_RENDERING_API_TOKEN
wrangler secret put FAL_API_KEY
wrangler secret put GEMINI_API_KEY
wrangler secret put STUDIO_SECRET
wrangler secret put STUDIO_FAL_API_KEY  # optional: a separate fal account for Studio
```

Without `STUDIO_SECRET`, the studio routes return `503 service_disabled`. Their spend has its own caps: `STUDIO_DAILY_BUDGET_USD` and `STUDIO_MONTHLY_BUDGET_USD` in `wrangler.toml`. They call fal with `STUDIO_FAL_API_KEY` if set, else `FAL_API_KEY`.

5. Deploy: `cd infra/cloudflare/worker && wrangler deploy`.

## Association files

The Worker serves them from `worker/src/association_files.ts`. No static hosting step. Before deploying, verify:

- Android package name `com.hash.prism`.
- Android SHA-256 fingerprint: the Play App Signing fingerprint (production), not the local debug keystore.
- iOS appID `X2955Z4CKQ.com.hash.prism`.

## Deploy and validation runbook

1. Deploy the Worker from `infra/cloudflare/worker` with `wrangler deploy`.
2. Purge cache for `https://prismwalls.com/.well-known/assetlinks.json`, `https://prismwalls.com/.well-known/apple-app-site-association` and `https://prismwalls.com/apple-app-site-association`.
3. Validate the three endpoints:

```bash
curl -i https://prismwalls.com/.well-known/assetlinks.json
curl -i https://prismwalls.com/.well-known/apple-app-site-association
curl -i https://prismwalls.com/apple-app-site-association
```

Expect HTTP `200`, `content-type: application/json; charset=utf-8`, no `Location` header.

4. Validate the short-link API:

```bash
curl -i -X POST https://prismwalls.com/api/links \
  -H "content-type: application/json" \
  -d '{"type":"user","canonical_url":"https://prismwalls.com/user/test_user"}'
curl -i https://prismwalls.com/api/links/<code>
```

The response must contain `route`, `route_v2` and `canonical_identifier`.

5. Validate on a device.
   - Android: `adb shell pm verify-app-links --re-verify com.hash.prism`, then `adb shell pm get-app-links com.hash.prism`.
   - iOS: uninstall and reinstall the app. Open a Prism link (`/l/*`, `/share/*`, `/user/*`, `/refer/*`) from Notes or WhatsApp and check it opens the app directly.
6. Rollback: roll back to the previous Worker deployment in Cloudflare, then purge the same three association endpoints.

## Troubleshooting

1. Association endpoint returns non-200: confirm Worker routes include both `/.well-known/*` and `/apple-app-site-association`, DNS for `prismwalls.com` is proxied via Cloudflare, and the SSL/TLS mode gives a valid edge cert.
2. Association endpoint redirects: check Cloudflare Redirect Rules, Page Rules and Transform Rules. Exempt the three association paths from redirects and rewrites.
3. Android app links not verified: confirm `assetlinks.json` has the Play App Signing SHA-256. Run `adb shell pm get-app-links com.hash.prism` and read the status.
4. iOS universal links not opening the app: confirm the `apple-app-site-association` appID matches Team ID plus bundle ID, and both paths return `200` JSON without a redirect.

## Notes

- Set `FIREBASE_PROJECT_ID` (`prism-wallpapers`) for auth verification. `FIREBASE_AUTH_DEBUG=true` is for non-prod only.
- If Browser Rendering is unavailable, `og:image` falls back to the source image, else to `OG_FALLBACK_IMAGE` (the website home card).
- Setup links (`/setup/<name>`) are still parsed by the Worker (`index.ts`), but the app removed Setups (unverified whether the route is still needed).

## Link preview cards

- Fonts, the logo and the invite wallpapers load from `master` on GitHub (`assets/` and `web/public/assets/og/`). Merge them before you deploy.
- To change the design, edit `src/og_card.ts` and increase `OG_CARD_VERSION` in `src/index.ts`. Old links then render the new card on their next preview request, under a new image URL.

## AI routing

- The active routing config is read from KV key `ai:routing:active` (JSON). If missing or invalid, a safe default is used. KV can override the default models. Per-model request bodies, size rules and cost estimates come from `FAL_MODELS` in `worker/src/ai.ts`.
- Seedream 5 Lite took 24 to 35 seconds in an October 2026 test, so its fal timeout is at least 45 seconds.
- Z-Image is consumer-only. The Studio route rejects it before a provider call or budget reservation.
- A tier downgrade under cost guardrails never raises the cost estimate. Paid requests are never downgraded.
- The shared 50-second provider deadline does not bound authentication, KV, Durable Object or R2 calls. It is not a hard 60-second end-to-end guarantee.

## AI watermark backfill

To migrate existing AI community walls to watermarked publish URLs:

```bash
node tool/backfill_ai_watermarked_walls.mjs --dry-run
node tool/backfill_ai_watermarked_walls.mjs
```

The script is idempotent and marks migrated records with `aiWatermarkMigratedAt`.
