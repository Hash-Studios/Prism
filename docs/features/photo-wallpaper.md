# Photo to wallpaper

## Models and price (external facts)

Models were selected on 2026-11-06 (Restyle on 2026-11-14) from the fal model pages. Prices are list prices there, not a check of the Prism fal account's billing.

| Mode | Model | fal price | Why |
|---|---|---|---|
| Extend | `fal-ai/bria/expand` | $0.04 per image | Accepts an exact canvas size and exact photo position. Bria trains only on licensed data. |
| Upscale | `fal-ai/seedvr/upscale/image` | $0.001 per output megapixel | High detail at a very low price. |
| Restyle | `fal-ai/bytedance/seedream/v4/edit` | $0.03 per image | Lowest price of the edit models that keep faces and layout. Accepts an exact output size. |

Models not selected:

| Model | Price | Why not |
|---|---|---|
| `fal-ai/ideogram/v3/reframe` | $0.03 to $0.09 | Preset sizes only. No photo position. |
| `fal-ai/image-apps-v2/outpaint` | $0.035 per MP | Margins of 0 to 700 px only. A landscape photo on a phone needs more. A phone canvas costs over $0.04. |
| `fal-ai/recraft/upscale/crisp` | $0.004 per image | Good, but SeedVR2 costs less at phone size. |
| `fal-ai/clarity-upscaler` | $0.03 per MP | Too expensive for the gain. |
| `fal-ai/flux-pro/kontext` (Restyle) | $0.04 per image | Preset aspect ratios only, about 1 MP. A phone screen needs more pixels. |
| `fal-ai/flux-kontext/dev` (Restyle) | $0.025 per MP, rounded up | A 9:16 output of about 1 MP can bill as 2 MP ($0.05). Small output. |
| `fal-ai/bytedance/seedream/v5/lite/edit` (Restyle) | $0.035 per image | Minimum output 3.7 MP, larger than a phone screen. Costs more than Seedream 4. |
| `fal-ai/nano-banana/edit` (Restyle) | $0.0398 per image | Preset aspect ratios only. Costs more. |

References: https://fal.ai/models/fal-ai/bria/expand, https://fal.ai/models/fal-ai/seedvr/upscale/image, https://fal.ai/models/fal-ai/bytedance/seedream/v4/edit.

## Cost and caps

- The content filter is Cloud Vision SafeSearch: $0.0015 per image after the first 1000 each month. Each job checks 2 images (input and result), so $0.003 per job.
- Provider cost per job: Extend $0.043. Upscale about $0.007 (bounded worst case under $0.011). Restyle $0.033. Coins: 75 / 10 / 75 (Pro pays half, rounded up).
- Coin prices match the AI tiers with the same provider cost: Extend and Restyle match the balanced tier ($0.04), Upscale matches the fast tier.
- Upscale output is bounded under 7.83 MP: the largest phone target is 1600 x 3840 (6.144 MP), shape drift is at most 5%, and the factor rounds up to the next 0.1 (capped at 4).
- Caps: 10 jobs per user per day, 400 for all users per day. Worst case at the cap is $0.43 per user and $17.20 per day.
- A refused job (bad input, cap, not enough coins) does not count. A job that fails after it starts counts, because the provider can charge for it.

## Traps

- Restyle: when the input had another shape than the target, the model drew a phone mockup in about half of the device test runs. So the server crops the photo to the centre part in the target shape (`cropToShape`) before the call, and the prompt names no phone or wallpaper.
- Seedream 4 makes at least 0.92 MP, so a small phone target can come back larger. The server resizes to the exact target.
- `getPhotoWallpaper` is a status lookup with side effects: it ends and refunds a job that stopped while running, and it closes an unknown request id so a create still on its way cannot charge later (at most 20 closures per account per day, then `resource-exhausted`). `unknown` is final: a later create for that id refuses with `request_closed` and charges nothing.
- SafeSearch blocks an image when `adult` or `violence` is LIKELY or more, or `racy` is VERY_LIKELY. A missing result also blocks. The two Vision checks are required regardless of model-side filtering.

## Privacy and provider data

- The user-facing note: "Your photo goes to our AI provider, fal.ai, and to Google Cloud Vision for this job only. Prism keeps the finished wallpaper, not your photo, and asks fal.ai to delete the photo after the job." The privacy policy (`web/app/privacy/page.tsx`) lists fal.ai and this use, including "extend, upscale or restyle".
- Prism sends `X-Fal-Store-IO: 0` and `sync_mode`, then attempts to delete the fal request data (`DELETE /v1/models/requests/{id}/payloads`). Retention controls and deletion are provider-side behaviour, not a Prism guarantee. A provider outage or missing key permissions can prevent deletion. The fal key needs the payload-deletion permissions.
- A crash before the provider request id is recorded, or a missing response header, prevents explicit cleanup. The retention controls still apply.
- The server keeps the input photo only in memory. The app deletes the gallery picker's temporary copy, never the user's original photo.
- Account deletion refuses to finish while a job is running and not stale (10 minutes). The caller retries.

## Limits

- Results do not show in the "Recent" strip of the AI tab. "Save to folder" keeps them.
- A desktop version is one fixed size, 2560 x 1600.
- Models and prices were not checked against the Prism fal account before the change.
- No Dart and TypeScript parity test covers the price defaults (75, 10, 75).

## Deploy order

Do not deploy without the owner.

1. Deploy functions: `createPhotoWallpaper`, `getPhotoWallpaper`, `sweepStalePhotoJobs`. `createPhotoWallpaper` and `sweepStalePhotoJobs` need the secrets `FAL_API_KEY`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, and the R2 environment values that `r2Storage.ts` reads.
2. Optional: set `spend.photoExtend`, `spend.photoUpscale`, `spend.photoRestyle` and `proDiscountActions` in `economyConfig/current`. Without them the defaults apply (75, 10, 75).
3. Release the app.

- Restyle needs the new `createPhotoWallpaper` deploy (and shared economy defaults) before the app release that shows Restyle. An older server refuses `mode: "restyle"` with `invalid-argument` before any charge.
- No Firestore rule or index change is needed. The app does not read `photoJobs`, `photoJobDaily` or `photoJobBudget`.
