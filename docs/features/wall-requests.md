# Wall requests

## Decisions

- Votes go through `setWallRequestVote`, not client writes. A callable lets the server check blocks and a daily limit, which a rule cannot do.
- A request doc holds uids, so clients cannot read it directly. Everyone reads through `listWallRequests`, which returns only the display name and avatar and applies the block and hidden filters.
- Accounts must be 10 days old (`MIN_ACCOUNT_AGE_MS`, Firebase Auth creation time) to request or vote. With the per-account limits, this makes a burst of new accounts useless for vote rigging.
- Studio takes a request only when it is visible, has at least 3 votes, is under 30 days old, passes the text checks, and was not given to Studio in the last 7 days. Studio takes up to 3 a day and these count against `maxCandidatesPerDay`.
- Close requests: token sets overlap by 0.6 or more (Jaccard). An exact match never makes a second request.
- Filled push: once per request (`notifiedAt` set in a transaction before the sends), 1 request push per user per UTC day, and the Wall of the Day push owns the one gallery image of the day. A failed push still uses the daily request push.
- The text checks use a short word list. Reports (3 reporters with accounts over 7 days old) and admin hiding catch the rest.
- A filled request cannot be reopened. An admin can hide it.
- The admin review card shows "Fills request" so the admin checks the wall matches. The swipe review screen does not show it.
- Desktop, Gaming and Pastel categories are not part of this feature. See issue #574.

## Deploy order

1. Firestore indexes (7 `wallRequests` indexes and the `votes.uid` collection group index). Wait until they are built.
2. Firestore rules.
3. Cloud Functions: run `make functions-env` first, then `make functions-deploy`. New: `createWallRequest`, `setWallRequestVote`, `listWallRequests`, `setWallRequestHidden`. Changed: `onWallApproved`, `planStudioBatch`, `runStudioBatch`, `processStudioCandidate`, `onStudioWallApproved`, `onWallSubmitted`, `onWallModerate`, `awardCoins`, `deleteAccount`, `submitContentReport`, `onContentReportCreated`.
4. Cloudflare worker (`infra/cloudflare/worker`): the `/requests` routes and the AASA path. Without it, `https://prismwalls.com/requests` links do not open the app.
5. Client release.

If the client ships first, the requests page shows the error state, and requests cannot be made.

## Limits

- Top reads the 200 most voted open requests and keeps the last 30 days. If more than 200 old requests have more votes, Top can show fewer rows.
- Each tab shows at most 50 requests. No paging.
- The filled push reads all protected walls once to find similar walls. Same read as the Wall of the Day pick.

## Testing tricks

- Both test accounts must be at least 10 days old, or requests and votes fail with `account-too-new`. On the Auth emulator, import test users with an old `createdAt` (`firebase auth:import`), because `createUser` makes a new user.
- Commands: `cd functions && npm run build && node --test lib/__tests__/wallRequests.test.js lib/__tests__/wallRequestsStudio.test.js`, `make rules-test`.
