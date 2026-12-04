# Grant test coins

This operator-only Admin SDK CLI adds exactly 1000 coins to one existing test user. There is no amount flag. Do not export it from `functions/src/index.ts`.

- Use Node 24 and authorized Application Default Credentials. Admin SDK access bypasses Firestore rules. Restrict it to trusted operators.
- The CLI cannot tell whether a UID is a test account. The operator must confirm the identity and get approval before applying.
- An explicit Google Cloud project ID is required, not a Firebase alias, project number or `.firebaserc` selection.

```sh
cd functions
npm ci
npm run build
node lib/scripts/grantTestCoins.js --project PROJECT_ID --uid TEST_UID --grant-id QA_GRANT_ID
```

- The default is a dry run. Check `projectId`, `identity.uid`, Auth email and profile username, `grantId` and `transactionId` in the JSON. Stop if the project or identity is not the intended test account.
- Only after explicit approval, repeat the exact command with `--apply`.
- Keep the same grant ID for retries, including after a timeout or lost response. A new grant ID authorizes another 1000 coins. Re-run the dry-run command to check the receipt, then refresh the QA app and confirm the balance and Activity.
- A dry run is a snapshot, not a reservation. Apply re-reads the current balance.
- The grant ID is unique across the project. A matching receipt returns `already-applied`. Never delete a receipt by hand to retry.
- Auth lookup is outside the Firestore transaction. Auth and Firestore have no shared atomic transaction.
