# Profile

## Decisions

- Pro badge: gifted and promo Pro passes live in `private/economy` and do not set `premium`, so they do not show the badge.
- Pro badge: an expiry removes the badge at the next successful `syncSubscription` or the daily `reconcileSubscriptions` (02:30 UTC). A RevenueCat error delays the removal to the next run.
- `syncSubscription` must not write `profiles` directly. `projectUserProfile` rewrites the whole profile doc, and a direct write could remove a field another writer adds.
- The app never shows an email address as a name (`creatorLabel`: name, username, then "Prism creator").
- Share links never hold an email address.

## Limits

- Follows and lookups are still keyed by email. The email also stays on each approved wall, so it is readable in the wall record. A later server change must add a `uid` field and remove the email.
- The drawer item and the Settings item call `createUserDynamicLink`, which throws when the link fails. Each caller must catch it and show "Couldn't create the link. Try again." Settings does. The drawer does not yet.
- Followers and Following search looks only at the newest 500 edges (`fetchRelationIds`) and the loaded pages.
