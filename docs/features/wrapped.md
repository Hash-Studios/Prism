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
- The job reads about 9 documents per quiet user plus a shared wall index. For 200,000 quiet users that is about 1.8 million reads. Run the dry run first.

## The job (owner approval for `--apply`)

```sh
cd functions
npm run job:wrapped                     # dry run: reads, writes nothing, prints eligible users
npm run job:wrapped -- --apply          # builds docs; resumes from wrappedRuns/2026
npm run job:wrapped -- --apply --restart  # new build with a new window end; removes docs of users no longer eligible
npm run job:wrapped -- --notify --apply # after a finished build: one push and inbox item for each user
```

It pages `usersv2` and moves its checkpoint (`wrappedRuns/2026`) only after every user on the page is written. If it stops, run it again.

## Remote Config

`wrapped_2026_enabled`, `wrapped_2026_start`, `wrapped_2026_end`. Defaults: off in release builds, 1 December 2026 to 15 January 2027.

## Launch order

1. Deploy `firestore.rules` and `firestore.indexes.json` (the new `entries.creatorUid` collection group index).
2. Deploy functions (`deleteAccount` must remove Wrapped before any doc exists).
3. Deploy the Cloudflare Worker, so `prismwalls.com/wrapped` opens the app.
4. Run the job with `--apply`, after the owner's OK.
5. On 1 December, set `wrapped_2026_enabled` to `true` in Remote Config.
6. Run the job with `--notify --apply`.

## Testing tricks

Debug builds with `--dart-define=WRAPPED_QA_OPEN=true` show the Home card outside the window. `tool/wrapped_qa/seed.cjs` seeds three demo accounts on the emulators.
