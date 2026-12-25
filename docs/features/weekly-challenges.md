# Weekly challenges

## Decisions

- Voting closes Monday 00:00 UTC regardless of pending reviews. The server then waits for all pending admitted reviews before it picks a winner and reserves the next free UTC date for WOTD. There is no review timeout, so a backlog can delay the award indefinitely. A late approval can qualify, but no votes can be added after the close.
- Theme source: the ordered `challengeThemes` queue first, else the top visible open wall request created during the prior UTC week (ties: `createdAt` ascending, then document ID). If neither supplies a theme, the week is skipped. A skipped slot cannot reopen after themes change.
- Submissions use the existing wall create with an optional `challengeId`, immutable after creation. There is no submission callable and no client-written admission slot.
- `onChallengeWallSubmitted` is a separate authenticated create trigger. The existing `onWallSubmitted` keeps its original event type, which avoids an event-type replacement migration.
- Three lifetime places per user per challenge. Rejection and withdrawal do not refund places. A fourth entry link is removed asynchronously.
- Admission needs the exact enabled Auth UID and an email match with the original submission. Only `unknown` and `api_key` event labels reach UID resolution. There is no email-lookup or emulator identity fallback.
- Settlement freezes the candidate ranking. An unavailable winner falls back through the frozen ranking. Exhausted candidates produce no winner and normal WOTD selection proceeds.
- `scheduleWeeklyChallenges` does not read archived challenges again unless `winnerNoticePending` is true. Code that sets `winnerEntryId` must set `winnerNoticePending` in the same write. It turns false when the notice is sent, or when the winner's account or wall is gone. Deploy `scheduleWeeklyChallenges` and `wallOfTheDay` together, because both write it.
- The `challenge_winner` badge carries zero coin and XP rewards.
- A crash after FCM accepts a push can still cause duplicate delivery. Stable inbox IDs do not give exactly-once FCM. Native winner pushes use English fallback for installed clients without the new resource keys.
- Global WOTD topic pushes cannot filter each viewer's blocks.
- `challenge_entered` needs fresh server admission confirmation, not the initial wall save. `challenge_shared` needs a successful native share result.

## Release requirements

Deploy order: rules, indexes (ready before functions and client use the new queries), functions, then the reviewed seed, all before a store build.

- Functions include `onChallengeWallSubmitted`, `onChallengeWallWritten` (moderation reconciliation), the challenge callables, `scheduleWeeklyChallenges`, the approval integrations and the WOTD exports.
- Deploy both new challenge triggers before enabling submissions. Historical creates do not replay when a trigger is added. Check live deployment state separately if an intermediate trigger version was deployed.
- Deploy the web challenge routes, Worker, and link association files before sharing challenge links.

Seed (six themes: Quiet horizons, Light through glass, Shapes in nature, After the rain, Small worlds, Night colours). It creates missing records without overwriting.

```sh
cd functions
node lib/scripts/seedChallengeThemes.js --dry-run
node lib/scripts/seedChallengeThemes.js --apply
```

Run `--apply` only after explicit deployment and seed authorization. Deploys, seed application and store uploads need explicit final authorization. As of the last record, no deployment or real seed has occurred (dated claim, not verified).

## Open gates

- Production CloudEvent UID mapping and a successful authenticated upload admission are unproven. The emulator sends `fake-auth-id@gmail.com`, which admission correctly rejects.
- Not proven: upload-byte transport, AI generation, R2 delivery, native purchases or push delivery, production scheduling, native share completion, measured native zero-egress.
- The WOTD proof clip used the historical fixture `qa-wall-3`, not the newly closed winner. It does not prove the newly selected winner became WOTD.
- iOS proof is unavailable on the Linux host that did the QA.
- Large-cohort workload performance of the entry scans is unverified.
- Live pagination is not an immutable snapshot.
