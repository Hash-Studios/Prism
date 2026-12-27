# Owned wallpaper asset delivery

Originals live in `R2_PRIVATE_BUCKET`. Public thumbnails are served only from `R2_PREVIEW_BUCKET` through the `R2_PREVIEW_BASE_URL` custom domain. Profile photos, covers and other public uploads keep GitHub delivery. R2 cutover shipped (project memory: 2026-10-21, 3.8.0). The rules below still hold for any further migration or rollout.

## Rules

- Cloudflare presigned URLs use the S3 API endpoint and cannot use a custom domain. Protected originals use presigned URLs. Previews use the custom domain.
- Never place an original in the preview bucket. Keep the private bucket non-public, disable public `r2.dev` access, and enable custom-domain access only for the preview bucket.
- The access key is scoped to the two named buckets. Do not add lifecycle deletion that could remove objects referenced by ready manifests.
- Any partial R2 routing configuration fails closed. With no routing configuration, uploads use GitHub. Credentials alone may be staged before routing is enabled.
- Each function that accesses R2 must bind both R2 secrets. Do not print or check in secret values. Do not create placeholder secrets or enable routing as an unapproved workaround.
- Do not run a full Functions deploy for an unrelated hotfix before the R2 secret versions exist and are approved. The Makefile `FUNCTIONS_ENV_KEYS` and `FUNCTIONS_SECRETS` defaults hold the R2 keys. Do not run `make functions-env` or `make functions-secrets-sync` until the user approves the concrete production step.
- Mobile builds need `R2_PREVIEW_BASE_URL`, `GH_USERNAME` and `GH_REPO_WALLS` as Dart defines. The Doppler-to-Dart helper must exclude R2 credentials, account id and bucket names.
- The Worker needs no private-bucket credentials or second R2 binding. Set its `R2_PREVIEW_BASE_URL` to the same HTTPS base URL as Functions and the app before migrated walls appear in share and OG cards. Set its `GH_USERNAME` and `GH_REPO_WALLS` to keep safe legacy GitHub thumbnails. Deploy the Worker change before metadata migration.
- Put all three public Worker variables under `[vars]` in the Wrangler config (examples in `infra/cloudflare/worker/wrangler.toml`; for a named environment use that environment's `vars` table). Do not rely on dashboard-only variables: a Wrangler deploy can remove variables absent from its config. Do not put bucket secrets in `wrangler.toml`.
- Existing GitHub-backed assets keep their GitHub receipt provenance. A migration must not claim them as new private-origin uploads or fabricate creator receipts. Legacy rows need explicit reviewed-legacy opt-in and a reserved migration identity.
- Preview keys end in `.img` and are immutable by object id. Set `Content-Type` to the detected image MIME type. Cloudflare does not cache this extension by default, so the cache rule below is required. A preview delete does not purge edge or browser caches. Any approved preview removal needs a Cloudflare cache purge plan.

## Cache rule for previews

In the Cloudflare dashboard, open the `prismwalls.com` zone, then **Caching > Cache Rules > Create rule**:

| Field | Value |
|---|---|
| Name | `Prism previews` |
| When | Hostname equals `img.prismwalls.com` and URI Path starts with `/previews/` |
| Cache eligibility | Eligible for cache |
| Edge TTL | Ignore cache-control header and use this TTL: 1 day |
| Status code TTL | Greater than or equal to 300: No-store |
| Browser TTL | Respect origin |

The status code line stops the edge from keeping a "not found" for a picture that is still uploading.

The edge keeps a deleted preview for up to 1 day. For an urgent takedown, purge the URL in **Caching > Configuration > Custom Purge**. Phones and browsers that already have the picture keep it, with or without this rule.

To check the rule, ask for one preview twice. The second answer must say `cf-cache-status: HIT`. `DYNAMIC` means that the rule does not work.

```sh
url=$(curl -s https://prismwalls.com/wallpapers | grep -oE 'https://img\.prismwalls\.com/previews/[a-f0-9]{64}\.img' | head -1)
curl -s -o /dev/null "$url"; curl -s -o /dev/null -D - "$url" | grep -i cf-cache-status
```

## Delivery and deletion

- A storage deletion must verify the expected object id and mark affected manifests before retrying. It must not fall back to deleting the GitHub asset.
- Deleting a wall tombstones each unshared asset so a delayed upload cannot republish it. An unshared preview is deleted at once. The tombstone sweep reclaims private copies after the grace period. Shared assets stay active.
- Uploads that never bind have no manifest. Use authorized path-mode cleanup with the uploader receipt. Do not infer ownership from a filename.
- Deleting an imported identity prevents re-import of that same identity. New user uploads use a fresh incarnation so an authorized re-upload can reuse a file path.
- The daily tombstone sweep creates recurring Firestore reads and R2 requests. Monitor cleanup failures and pass duration.

## GitHub-to-R2 inventory and migration

The operator host needs Node.js, built Functions, read access to the public GitHub repository, and Application Default Credentials for the approved Firestore project. Apply also needs scoped R2 credentials and Firestore write access. Do not use a production credential for local tests. Keep reports (private source paths) outside the repository.

Metadata-only dry run (downloads no bytes, writes nothing):

```sh
cd functions
npm run build
node lib/scripts/migrateGithubToR2.js --ref master --report /secure/path/wall-assets.json
```

- Apply requires the exact commit SHA from the reviewed report. It rebuilds inventory and refuses if paths, hashes, counts or wall identities differ. Reports made before source fingerprints need a new dry run. Apply needs explicit operator approval at the final concrete step:

```sh
node lib/scripts/migrateGithubToR2.js --ref <commit-SHA-from-report> --report /secure/path/wall-assets.json \
  --apply --confirm-approved-migration
```

- Add `--allow-reviewed-legacy` only with separate explicit approval, in both the dry run and apply. It creates no GitHub receipts and claims no uploader identity.
- Apply touches only walls in the reviewed report. A wall added after the dry run is skipped (`onOwnedWallWritten` converts it at approval). A deleted wall is skipped. A reviewed wall whose source changed stops the run.
- An interruption after retention but before manifest binding can leave active unbound registry rows and R2 objects. The tombstone sweep does not reclaim them. A separate reviewed orphan inventory and approved cleanup are needed.
- The script never deletes, privatizes or edits GitHub files. It does not revoke GitHub URLs, prior downloads, Git history, forks, mirrors or caches. A separate removal inventory must check shared-path references and get explicit approval before any source removal.
- A permanent conversion failure is logged as `owned wall conversion blocked`. The wall stays hidden from 3.8.0 until a later write retries it or the bulk script converts it.

### User AI community walls

- Owner proof is the server-owned Worker record `ai:gen:{generationId}`, read with `STUDIO_SECRET` through `GET /api/ai/studio/generation-records/{generationId}`. Deploy the Worker route before the dry run. The dry run needs `STUDIO_SECRET` in its environment, or AI rows are blocked.
- Worker records expire after 90 days. A wall can wait longer for approval. `onWallSubmitted` copies the owner fields to the server-only `aiGenerationReceipts/{generationId}`. Walls submitted before the receipt existed have none.
- Order: deploy the receipt trigger, then run the one-off backfill (`cd functions && npm run migrate:ai-receipts`, dry run by default, `-- --apply` to write) before the oldest pending AI wall passes 90 days. It needs `STUDIO_SECRET` and Application Default Credentials. Failures exit 1. Pagination is not a snapshot, so rerun if new walls may have appeared.
- A wall with no live record and no receipt converts only through the bulk script with `--allow-reviewed-ai-legacy` (owner `ai-legacy-migration`, provenance `{kind: "ai-legacy", generationId}`), only if the wall is approved, the generation id is older than 91 days, the Worker still serves both images, and no conflicting `aiGenerations` document exists. Client-writable `aiGenerations` is only a veto, never proof of ownership. The trigger never applies this policy.
- AI provenance creates no GitHub receipt, creator credit or creator XP.
- As of 2026-10-20, 12 user AI walls (generations 2026-02-19 to 2026-06-13) had expired Worker records and needed `--allow-reviewed-ai-legacy`. One Firebase Storage wall (`P4EM`, 2020) needed `--allow-reviewed-legacy`. Dry run that includes them: add `--allow-reviewed-legacy --allow-reviewed-ai-legacy`. Apply must use the same policy flags as the reviewed dry run.

### Legacy Firebase Storage originals

- The original sits in `prism-wallpapers.appspot.com`, the thumbnail on GitHub. The dry run pins the object's generation, MD5 and size. Apply refuses bytes that differ. Firebase Storage has no upload receipts, so the wall needs `--allow-reviewed-legacy` and gets `{kind: "legacy"}` provenance. The trigger does not convert these walls. The Firebase object stays unchanged.

## Rollout gates

- Wall of the Day needs a pool of ready eligible walls. If it is empty, the picker logs an error and sends no pick or push. Verify the pool during rollout.

1. Approve and create separate private and preview R2 buckets, scoped credentials and the preview custom domain.
2. Configure runtime secrets and deploy Functions through the approved process.
3. Verify new uploads keep the private original and a public-only preview. Test entitlement denial, acquisition, presigned URL expiry, retry, object integrity and missing-object errors. Verify profile and cover uploads still return usable public URLs and both wallpaper upload roles use the explicit wallpaper purpose.
4. Keep the GitHub upload path until R2 configuration and delivery are verified. Deploy the Worker preview allowlist and set the app preview base before exposing migrated walls. Do not release a client that requires grants for a cohort until that cohort has ready manifests and its checks pass against the deployed backend.
5. Run and review a dry-run inventory. Approve and apply separately. Inspect every blocked or partial result and rerun safely.
6. Approve any GitHub removal as a separate operation.

Rollback: if a pre-cutover check fails, keep routing absent so uploads continue on GitHub. After a wall is protected and its GitHub URL redacted, do not remove R2 routing or secrets, or roll back to a binary that cannot read R2. Protected originals must fail closed, not fall back to a still-public GitHub URL. Keep R2 delivery configured. Pause migration and new protected uploads, or deploy a compatible fix.

## Cost

Cloudflare R2 pricing (check the current page before approval, <https://developers.cloudflare.com/r2/pricing/>): storage $0.015/GB-month, Class A $4.50/million, Class B $0.36/million, no egress charge, free monthly allowances of 10 GB-month, 1 million Class A and 10 million Class B. No usage estimate exists: corpus bytes, request rates and cache hit rates were not measured. Functions execution and Firestore operations stay billable. Zero R2 egress is not zero total cost.
