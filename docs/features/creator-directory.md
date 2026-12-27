# Creator directory

## Decisions

- Ranking favours recent wall activity (favourites 2, sets 3 over the last 7 days) and new follows (4 each), with a daily decay and a boost for creators under 30 days old. Ties go to more followers, then the lower `uid`.
- Eligibility keeps dead or opted-out creators out: 3 or more public walls, one from the last 60 days, profile not deleted, Auth user not disabled, no opt-out (Settings: **Show me in Creators to follow**).
- The directory does not filter blocks per viewer. The app hides blocked creators.
- `getFollowedBy` never returns a uid. It lists only people the viewer follows. Cap: 300 lookups per viewer per day.
- The app hides the row while the directory is empty, so the app can ship before the first job run.

## Cost

- Measured 2026-12-25 with 2 listed creators: about 11,000 reads a day, under $0.01 a day. That is about 2,800 walls, 900 daily stat docs, 120 recent follow edges and 7,200 followers of listed creators.
- At every cap below: about 140,000 reads a day, plus about 7 per candidate, about $0.08 a day.
- A `getFollowedBy` cache miss costs at most about 500 + 17 reads, plus about 10 checks and about 8 reads per named person.

## Limits

- The directory updates once a day. A new wall or follow shows after the next run.
- The job reads at most 50,000 walls, 50,000 daily stat docs, 20,000 follow edges from the last 7 days, and `floor(20,000 / listed)` followers per listed creator (only when 2 or more creators are listed). It warns once per run at each cap. Data past a cap does not count.
- "Followed by" reads only the viewer's newest 500 follows.
- The More like offer shows once per app session and is not saved.

## Deploy order

Before the store build. Do not deploy from this doc.

1. Rules: `firebase deploy --only firestore:rules --project prism-wallpapers`.
2. Indexes: `firebase deploy --only firestore:indexes --project prism-wallpapers`. Wait until the index is built.
3. Functions: `firebase deploy --only functions:buildCreatorDirectory,functions:getFollowedBy,functions:projectUserProfile --project prism-wallpapers`.
4. One manual run of the job: `gcloud scheduler jobs run firebase-schedule-buildCreatorDirectory-asia-south1 --location asia-south1 --project prism-wallpapers`.

## Local proof

- Device run against local emulators: `tool/creator_directory_qa/README.md`.
- After the manual run, check in the console that `creatorDirectory` docs exist and rank 1 has the most activity.
