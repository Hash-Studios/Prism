# Editors' Choice

## Decisions

- `editorsChoiceBy` holds the admin uid, never an email, because walls are public.
- The Home row hides when there are fewer than 4 picks.
- The creator notice has no native localization keys, like `wallRemixed`. The inbox copy is localized in `lib/features/in_app_notifications/domain/notification_copy.dart`.
- If the original is not ready, **Approve and pick** approves only. The admin picks the wall later from the wall page.

## Deploy order

Do not deploy from this doc. Commands are in [backend-deploy.md](backend-deploy.md).

1. Rules: `firebase deploy --only firestore:rules --project prism-wallpapers`.
2. Indexes: `firebase deploy --only firestore:indexes --project prism-wallpapers`. Wait until the `walls` index for `review` and `editorsChoiceAt` is `READY`.
3. Functions: `setEditorsChoice`, `onWallApproved`, `projectUserProfile`.
4. Run the `byStudio` backfill dry run. Run it with `--apply` only with the owner's OK. See [studio.md](studio.md).
5. Ship the app.

## Manual QA

- Pick the same wall again after a clear. The creator must get no second inbox item and no second push.
