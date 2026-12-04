# Original access rollout

Protected acquisition by canonical wall identity does not revoke public URLs or erase acquired local copies.

## Rules

- Clearing only the original URL is not enough. Thumbnail paths can reveal the original path, so public reads also require empty `wallpaper_path`, `wallpaper_sha`, `thumb_path` and `thumb_sha`. Reviewed-wall queries include all five empty fields so Firestore can authorize them.
- An issued URL is a bearer credential. Anyone with it can replay it until its 120-second expiry.
- Original receipts get no automatic client-requested refund after URL issuance. A signed URL cannot be recalled when a client reports a failed save.
- An arbitrary image cache entry does not establish acquisition. Saved derivatives do not satisfy an original identity lookup.
- Background rotation and Undo cannot buy access without consent. They reuse local copies or fail closed.
- Onboarding has no purchase consent sheet. Its acquisition ceiling is zero coins.

## Release gates

- Do not deploy tightened public-read rules before the approved metadata migration and a compatible client rollout. Old installed clients query reviewed walls without the new filters and need an explicit rollout decision.
- Do not treat a green PR or a deployed callable as proof that legacy originals are private.
- Deployment needs approved private and preview R2 buckets, scoped R2 credentials, the sibling owned-delivery functions and the indexes. Deploy the original-access callable in both configured app regions, including `us-central1`.
- New original ingest must use private storage, not create another public GitHub original.
- Do not release a new acquisition client before the approved protected-wall catalogue is migrated and verified. The new resolver fails closed for GitHub-only walls. Existing clients and pre-cutover GitHub uploads stay on their compatible flow until the backend, Worker preview-host check and catalogue migration pass their gates. (Delivery and dry-run migration: issue #523.)
- Before any production apply, inspect the pinned GitHub-to-R2 inventory for every retained wall, original object id, preview, owner binding and duplicate identity.
- Get explicit approval for provisioning, secrets, deployment, migration apply and removal of public originals at each final concrete step.
- After migration, verify the app exposes only the public preview and authorized R2 download URLs.
- Existing GitHub URLs stay public until a separately approved source-removal operation. Copying to R2 does not revoke them.
- Inventory Firebase token URLs, collection covers, old short links and cached OG images for historical original exposure. Do not claim original privacy for historical copies until their removal and cache review are done.
- Deleting a public source cannot recall copies already downloaded.

## Not proven

- Local tests do not prove a live bucket policy, object ACL, deployed signer, or old public URL removal.
- An iOS Simulator and Android emulator run remain separate product gates.
