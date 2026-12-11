# Legacy wallpaper thumbnail delivery

Old favourites can keep raw GitHub thumbnail URLs after their canonical wall moves to R2. `LegacyThumbnailFileService` fetches them through `https://prismwalls.com/api/legacy-thumbs/<ref>/<path>`. Do not rewrite protected originals to raw URLs. That bypasses `OriginalAccessService` and signed R2 access. See [owned asset delivery](owned-asset-delivery.md).

## Approve the Worker deploy before an app release

1. Review and approve deployment of the Worker in `infra/cloudflare/worker` through the existing release process. The route uses the existing `prismwalls.com/api/*` binding. No new bucket, DNS record or secret is required.
2. Verify `GH_USERNAME` and `GH_REPO_WALLS` match the app's Doppler build configuration. The checked-in Worker values are `codenameakshay2` and `prism-walls`.
3. After deployment, request a known `thumb_*` file through the new route. Check the image bytes and cache headers. Confirm an original filename returns 404 and cannot retrieve the original.
4. Release the app only after that check passes. Shipping the app first breaks uncached legacy thumbnails.
5. Verify a legacy favourite on Jio and Airtel. With raw GitHub blocked, its thumbnail must request only `prismwalls.com`. Verify a protected wall preview, download, apply and share still use their R2 delivery path.

## Limits and rollback

- The proxy serves only `thumb_*` images up to 4 MiB in the configured repository. Not originals, profile photos, cover photos, arbitrary URLs or the changelog. Older installed app versions keep their existing behavior.
- Cached thumbnails survive a GitHub outage while fresh. A cold or expired edge entry still needs GitHub. R2 is the durable store for the current catalogue. This proxy is not a permanent archive.
- Keep the Worker route available after the app ships. To roll back the app, preserve R2 access and the protected-original rules. Do not restore public-original fallback.
- A deleted GitHub thumbnail can stay cached at the edge for up to one day, and an app can cache a late edge response for another day. Commit-ref URLs can still retrieve files deleted from the branch. These are not a deletion guarantee.
- For urgent takedowns, remove access at the source and purge the Worker cache key `https://prismwalls.com/__legacy-thumbs/v1/<owner>/<repo>/<ref>/<path>` for each affected ref and path. An edge purge cannot recall downloaded or offline-retained copies.
