# Upload

## Decisions

- Wall id: 10 characters. Four characters gave about 700,000 values, so two walls could share an id. The app does not check for a repeat, because a creator cannot read the pending walls of other people. Old walls keep 4 character ids. A script that lists repeated ids is a follow-up for the backend owner.
- A wall that stays in category **General** is filed by the server classifier later. A wall with a chosen category is not changed.
- Size warnings never block an upload.
- Live walls: only the `thumb_` file counts against the weekly quota (`isWallSubmissionUpload` in `functions/src/githubContent.ts`), so a live wall uses one weekly upload. Every file counts against the daily cap (`MAX_UPLOADS_PER_DAY`, 30), so a live wall uses 6 calls. A live wall is never drafted or batched.
- Withdraw: a wall from this week gives the weekly slot back on the server and in the app. A wall saved before file details were stored has no file paths. The app deletes only the record, and the weekly slot stays used.
- Resubmission lineage: three lifetime linked admissions per original, enforced by a private root record. It limits only callable-admitted resubmissions. General-create rules still permit an unrelated upload of the same artwork, so it is not a universal duplicate-image limit.
- A raw `resubmitOf` value is not proof of a resubmission. The review queue trusts only the admin callable that verifies the private admission record.
- Approved-wall edits: ten changed saves per owner per UTC day. Revert does not change the image, category, approval, credit or rewards.
- Admin undo of a rejection preserves the previous approval state but does not restore deleted image files.
- Pending client text checks are feedback, not a rules boundary. Pending-write rules stay broader than a four-field allowlist. Withdrawal keeps the files-before-document workflow, which is not atomic with a concurrent approval.
- Scheduled release time must be 15 minutes to 30 days after the save. The picker starts 20 minutes ahead as a cushion for slow uploads. The check uses the device clock, so skew can still make the server refuse a boundary value.
- A scheduled wall keeps `review == false` until `releaseScheduledWalls` publishes it. Old clients, the web catalogue, the public API, search and every push skip it. Rules refuse `review: true` while `releaseAt` is in the future, also for admins and old admin builds.
- Release push is at-most-once. It is claimed before it is sent, so a crash after the claim can lose all or part of the fan-out. Choosing retries that may send a duplicate needs a product decision.
- All due walls of one creator publish in one transaction. A set too large for Firestore transaction limits fails and retries without partial publication. Splitting would change the all-at-once contract.
- A colour variant waits while its parent is not public, unless both release in the same run. A desktop version cannot be added to a wall that is not public.
- Desktop version upload counts against the daily limit, not the weekly wall quota.

## Deploy and backfill (owner approval for each step)

Deploy rules, indexes and functions before a store build that uses the new callables. Each deploy and the store upload need separate explicit approval.

Scheduled release order:

1. Firestore indexes (`walls`: `review`, `releaseAt`).
2. Firestore rules.
3. Functions: `releaseScheduledWalls`, `onWallApproved`, `submitWallResubmission`, `onReviewQueueChanged`, `registerReviewLiveActivity`, `planWeeklyDrop`.
4. Backfill dry run, then with `--apply`.
5. Release the app.

Before deploying rules, any admin build that restores entire rejected records must use the callable-based restore flow. Legacy direct restores containing server-owned `publishedAt` or `releaseNotice` are refused.

Backfill: approved walls from before scheduled release have no `publishedAt`. `functions/src/scripts/backfillPublishedAt.ts` sets it to `reviewedAt`, or `createdAt` when `reviewedAt` is absent.

- Dry run: `cd functions && npm run migrate:published-at`.
- Write: add `-- --apply`. Only with approval.

## Limits

- The AI wallpaper submit step does not use the shared metadata form. It sends the title, category and tags that the server suggests.
- The photos of a batch that wait are copied into the draft store, and the Create sheet offers the newest batch. They share the draft limits (10 files and 60 MB per account, 15 MB per file). A photo that does not fit stays unsaved, and the exit question says how many would be lost. A crop or a release time chosen for a photo that waits is not saved.
- Walls saved with `aiOriginalImageUrl` before it was dropped still hold the field. A one-off script must unset it. The script does not exist yet.
- The local weekly counter uses durable receipts. They do not replace server quota checks.
- `getUploadLimits` reads the server counts, so the app can show them before the work starts: weekly uploads used, resubmissions used and whether the account can sell. If it fails, the app shows the written rule and the server decides at the end.
- The app shows the higher of the two weekly counts. It never lowers its own count to the server's, because only the app counts AI wallpapers. A wall withdrawn on another device therefore frees its slot on this device only on Monday.
- A closed account-deletion fence blocks admin rejection and undo for identifiable owners. Creator edits and resubmission admission need an active verified owner.
- Production deployment of these callables is not done by this doc. Live behavior still needs post-deploy checks.
