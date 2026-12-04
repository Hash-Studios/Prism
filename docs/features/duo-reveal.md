# Duo reveal wallpapers

## Sources and the crop decision

- Apple iPhone Duo specs (checked 2026-10-30): https://www.apple.com/iphone-duo/specs/. Outer display 1398 x 2034. Inner portrait display 1878 x 2670. Prism uses the landscape size 2670 x 1878 for one full original.
- No verified Apple wallpaper crop contract exists. The owner approved Prism's own `prism-right-v1` preset. It is a Prism preview, not Apple's automatic crop. The quiet top quarter is a composition choice, not an Apple safe area.
- Saving always keeps the full original. After a Photos save, the app guide explains manual alignment. Android can crop differently.
- Apple Device Hub fold controls: https://developer.apple.com/documentation/Xcode/interacting-with-your-app-in-device-hub.md. In Xcode 27.1 a fold command produced a wide screenshot (2853 x 2007) but hinge readback failed. That does not prove the panel size or the fold.
- fal Z Image Turbo accepts custom edges up to 14142 with no alignment multiple (schema only, not live proof). Fast requests keep the canonical target.

## Studio and cost

- Only an explicit manual series selection plans `duo-reveal`. It shares the 30-candidate UTC daily cap. It never gets an automatic Drop reservation. Approval is a separate human action.
- Reviewers check both views for the reveal, composition, text, logos, people, brands and existing characters. Reject weak reveals and copied subjects. The approved count can be under 24. The app can ship with no approved walls.
- Check the plan without writes: `cd functions && npm run studio:run -- --count 24 --series duo-reveal --dry-run`. The dry run reads no production config, capacity or recent subject use. Do not run it without `--dry-run` as a local check. A real run needs separate approval, an enabled `studioConfig/current`, budget and at least 24 daily slots.
- GPT Image needs multiples of 16, so Duo candidates ask for 2688 x 1888. Keep the portrait config dimensions intact.
- Estimate: 24 images at $0.07 = $1.68 before extras (code-configured, not an invoice). Studio defaults cap spend at $2 a day and $60 a month. A dispatched call can use budget even if later processing fails.
- Consumer AI: the exact original is normalized with the worker Browser Rendering screenshot API. `BROWSER_RENDERING_ACCOUNT_ID` and `BROWSER_RENDERING_API_TOKEN` are prerequisites. Missing config fails before the provider runs.

## Website

- `/iphone-duo-wallpapers`. `web/lib/duo-approved.json` starts empty. Empty means `noindex`, no sitemap entry, no navigation link.
- After explicit publication approval, add only reviewed public Studio originals with the canonical size and preset ID. Deploy the site only after that.

## Deploy order

Every step needs explicit approval. Nothing is authorized by the implementation task.

1. Local checks and independent reviews, then device proof.
2. Deploy the worker changes before shipping Duo AI. Verify the renderer config and quotas.
3. Deploy Functions before the new Studio series runs.
4. Run the manual Studio batch. Wait for processing. Review both views in the normal queue.
5. With publication approval, fill the approved manifest. Then deploy the website.

## Open proof gates (as of 2026-10-30)

- Live dev AI generation needs an owner-authenticated QA session and a way to hit the changed worker. The app endpoint is the production URL. No auth bypass was used as proof.
- iOS Photos save followed by the three-step Duo guide needs a device run.
- Native share-sheet export needs a device run.
- Android wallpaper apply is not proven (the helper timed out after Set as wallpaper).
- iOS hardware fold and system wallpaper alignment are unverified. The in-app Fold toggle is not proof.
- Proof evidence: https://github.com/Hash-Studios/Prism/tree/qa/screenshots/qa-2026-10-30/duo-reveal. It used a local fixture, not approved catalog content. Web screenshots are static SSR renders, not hydrated-route proof.
- Video share export is a follow-up. The share artifact is a still card.
