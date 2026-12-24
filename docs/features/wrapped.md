# Prism Wrapped

## Decisions

- Only users with real activity get Wrapped. The app never shows an empty card or a card with a zero.
- Eligibility is 10 actions and 4 stat cards. Ten is the smallest count that fills the colour and category cards with 3 or more walls each.
- A stat whose data starts after 1 January carries `since` (a date), so the copy says "Since Oct 27", not "this year".
- Saves are a lower bound. Before 8 October 2026 a Prism save stored the wall's upload date in `createdAt`, not the save date. If the job is restarted after 2026, a post-year save may be attributed to 2026. Do not treat a post-year rebuild as exact.
- The streak uses the user's currently stored fixed UTC offset.
- A yearly notification marker on `wrapped/{uid}` survives deletion of the year doc, so a user cannot get the launch push twice after losing and regaining eligibility.
- `--notify` atomically claims the marker and creates the inbox item with a fixed id (`wrapped_2026_{uid}`) before it sends. A crash can drop one push, but it cannot send two. The push obeys `marketingPushes`.
- A resumed run keeps the end time of the first run. `--restart` removes docs of users no longer eligible.
- Share images hold no name, email or uid.
- The job builds only candidates: users with one or more saves, AI walls, folders, approved challenge entries or tips sent in the window. A user with no action cannot be eligible, so the job does not read that user's signals. The candidate scan reads all docs of those sources once per invocation, and again on each resume (about 212,000 reads for each scan on 11 December 2026). Run the dry run first.
- Each Wrapped doc holds the `runId` of the build that wrote it. A resumed run does not write a doc that its own run already wrote.

## The job (owner approval for `--apply`)

```sh
cd functions
npm run job:wrapped                     # dry run: reads, writes nothing, prints eligible users
npm run job:wrapped -- --apply          # builds docs; resumes from wrappedRuns/2026
npm run job:wrapped -- --apply --restart  # new build with a new window end; removes docs of users no longer eligible
npm run job:wrapped -- --notify --apply # after a finished build: one push and inbox item for each user
```

It builds the candidates in uid order, a page at a time, and moves its checkpoint (`wrappedRuns/2026`) only after every user on the page is written. If it stops, run it again. A build counts activity up to the time it starts.

## Remote Config

`wrapped_2026_enabled`, `wrapped_2026_start`, `wrapped_2026_end`. Defaults: off in release builds, 1 December 2026 to 15 January 2027. These keys gate only the Home card. The `prism://wrapped` link and the push open Wrapped for any user with a doc.

## Launch order

1. Deploy `firestore.rules` and `firestore.indexes.json` (the new `entries.creatorUid` collection group index).
2. Deploy functions (`deleteAccount` must remove Wrapped before any doc exists).
3. Deploy the Cloudflare Worker, so `prismwalls.com/wrapped` opens the app.
4. Run the job with `--apply`, after the owner's OK.
5. Set `wrapped_2026_enabled` to `true` in Remote Config. Publish `wrapped_2026_start` and `wrapped_2026_end` too.
6. Run the job with `--notify --apply`, after the owner's OK.
7. To count all of December, run `--apply --restart` on or after 1 January 2027, before the window ends. The restart keeps `notifiedAt`, so it sends no second push.

Steps 1 to 6 were done on 11 December 2026 (Remote Config version 100). Step 4: 523 candidates, 21 Wrapped docs, 4 minutes 14 seconds. Step 6: 21 inbox items, 14 pushes delivered.

## Testing tricks

Debug builds with `--dart-define=WRAPPED_QA_OPEN=true` show the Home card outside the window. `tool/wrapped_qa/seed.cjs` seeds three demo accounts on the emulators.
