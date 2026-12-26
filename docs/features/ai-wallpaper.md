# AI wallpapers (app)

## Decisions

- The app spends coins first, then asks the worker for the image. A failed generation refunds through `rollbackAiGenerationReservation`. Worker side: `ai-charge.md`.
- Pro pays half, rounded up, never 0 for a paid tier, only while `EconomyConfig.proDiscountActions` lists `aiGeneration`. Pro has no free runs. The one free trial is in the onboarding AI step (fast tier, one per account), which is not in the default steps.
- "Try another" replaced "Refine". The worker only adds the user's words to the prompt and uses a new seed. It does not keep the old image, so the sheet says the result can look quite different. A true image-based refine needs a worker change.
- Follow-up chips send an English prompt. Only the chip label is translated. They show only when Remote Config `ai_variations_enabled` is true.
- The app never shows worker error text. It maps codes in `ai_error_copy.dart`.
- A timeout retry (60 s) reuses the same `chargeTxId`. It helps only because the worker has the charge check.
- Open: no test checks that every style api value has a `stylePromptSuffix` entry in `infra/cloudflare/worker/src/ai_style_prompt.ts`, or that `VERSION` in `tool/ai_style_samples.mjs` equals `AiStylePreset.sampleVersion`.

## Style samples runbook

- One webp per style and size at `https://prismwalls.com/api/ai/assets/ai/studio/style-samples-v1-<slug>-<tile|sheet>.webp`. The key must be flat (`ai/studio/<name>`), because the worker studio upload route accepts only flat keys. So the version is part of the name.
- Bump `VERSION` in `tool/ai_style_samples.mjs` and `AiStylePreset.sampleVersion` together to replace all samples.
- The script calls `POST /api/ai/studio/generations` with the balanced tier model (Seedream v5 lite). The studio route refuses the fast tier model. About $0.04 an image, $0.52 for 13. It counts against `STUDIO_DAILY_BUDGET_USD` (2 USD a day).
- Needs Node.js 24, `STUDIO_SECRET` and `sharp`. Run `cd functions && npm ci` first.
- It skips files that exist in R2 and reuses raw images in `build/ai-style-samples/raw`. The worker replays a finished generation id, so no second fal call.
- To redo one style, add its slug to `SEED_OVERRIDES`. Seedream 5 Lite takes no seed input. The seed only names the attempt. A seed change does not replace an uploaded sample, because the URL is cached as immutable.
- Before the samples ship, `--replace=<slug,slug>` bypasses the uploaded-file check. Give each a new seed. Keep `--replace` on both the `--skip-upload` run and the upload run. With `--only`, every `--replace` slug must be included.
- Steps:
  1. `node tool/ai_style_samples.mjs --dry-run` (no secret, no spend).
  2. `doppler run --project prism --config prd -- node tool/ai_style_samples.mjs --skip-upload`. Files go to `build/ai-style-samples/v1` for review.
  3. `doppler run --project prism --config prd -- node tool/ai_style_samples.mjs` to upload after review.

## Debug override

- Debug builds only: `--dart-define=AI_STYLE_SAMPLES_LOCAL=true` loads `http://localhost:8765/style-samples-v1-<slug>-<size>.webp`.
- Run `python3 -m http.server 8765` in `build/ai-style-samples/v1`. On the Android emulator also run `adb reverse tcp:8765 tcp:8765`.
- Run the app with `RUN_ARGS='--dart-define=AI_STYLE_SAMPLES_LOCAL=true'`.
