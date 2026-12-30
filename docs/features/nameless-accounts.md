# Nameless accounts (no sign-in)

The plan: the app makes an account by itself on the first open (Firebase anonymous sign-in), and the person never sees it. Signing in later adds Google or Apple to the same account. Owner decision, 30 December 2026.

Why not keep everything on the phone: originals are private files that the server hands out, and the server counts coins, free saves, ad rewards and AI. In November and December 2026, 37 of 597 signed-in new Play users used something that other people see.

## State

- The server is ready. **The Anonymous provider is off in Firebase, and must stay off until the app work and the merge below ship.**
- `functions/src/callerAccount.ts` tells a nameless caller from a real one. `isNameless` in `firestore.rules` and `isNamelessFirebaseClaim` in `infra/cloudflare/worker/src/firebase_auth.ts` are the same check. A linked account counts as real even when its token still says `anonymous`. Tests pin every token shape in all three places.
- `functions/src/__tests__/callerAccess.test.ts` lists who may call each callable. A new callable fails the test until it has a row.

## Rules

- A nameless account may use only what is private to it or paid with its own coins: set, save, favourites, history, private folders, coins from ads and streaks, AI for coins, Pro.
- It may not do anything other people see, move coins to anyone, or use something that costs money without coins. So these need sign-in: uploads, comments, follows, public and shared folders, votes, tips, gifts, invite rewards, promo codes, coin packs, photo search and the free AI trial.
- `usersv2/{uid}.nameless` is `true` for these accounts. The rules force it on create, and only the server may clear it. With it, there is no public profile, no username and no leaderboard row.
- A nameless caller may report its own AI output. Reports of public content need a real account, because three reports hold a wall.
- `deleteAccount` skips the fresh sign-in check for a nameless account, because it has nothing to sign in with again.
  It asks Firebase Auth first: a token can be an hour older than a link, and an account that has signed in since needs the fresh sign-in.
- Ad coins for a nameless account come only from the sessions that AdMob confirms (`functions/src/rewardedAds.ts`). The old `awardCoins` action `rewardedAd` trusts the client, so it refuses nameless callers.

## Still to do

1. App: make the session on first open, remove the sign-in gates, and split "has a session" from "has a real account" (`loggedIn` means both today).
2. Sign-in later: link the account. A server callable clears `nameless` and reserves the username. When the Google or Apple account already has a Prism account, Firebase refuses the link, so the two must be merged. Never add the coins of nameless accounts without a limit, or people can farm them.
3. Pro: buy and restore without sign-in. RevenueCat must use "Transfer to new App User ID".
4. "Delete my data", and a job that removes nameless accounts nobody uses.

## Limits

- Firebase allows 100 new accounts an hour from one IP address. The app must work when it gets none, and try again later.
- A nameless account is lost when an Android app is removed (`allowBackup` is false). On iPhone it stays in the keychain.
- A reinstall gives new free saves.
