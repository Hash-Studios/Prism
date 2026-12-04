# Remix

## Decisions

- A remix never generates by itself. The user taps Generate and spends normal coins.
- Privacy: the app did not show `aiPrompt` before this feature. Now a remix shows the prompt of any AI wallpaper to every user, Studio prompts included. The submit sheet says so: "Anyone can see your prompt and remix this wallpaper."
- The server never trusts the client `remixOf`. `onWallSubmitted` removes it when invalid.
- The inbox notice has no push.

## Deploy order

Do all three steps before the store build that writes `remixOf`.

1. Firestore rules.
2. Firestore indexes.
3. Cloud Functions (`onWallSubmitted`, `onWallRemixWritten`).

Use `docs/features/backend-deploy.md` for the commands. Do not deploy without the owner's yes.

## Open checks

- `wallRemixes` and `wallRemixNotices` are server only (default deny). No rules smoke test covers this yet.
