# Nameless accounts (no sign-in)

The plan: the app makes an account by itself on the first open (Firebase anonymous sign-in), and the person never sees it. Signing in later adds Google or Apple to the same account. Owner decision, 30 December 2026.

Why not keep everything on the phone: originals are private files that the server hands out, and the server counts coins, free saves, ad rewards and AI. In November and December 2026, 37 of 597 signed-in new Play users used something that other people see.

## State

- The server and the app are ready, and both are off. **The Anonymous provider is off in Firebase, and must stay off until the merge below ships.**
- `Env.namelessSession` (`--dart-define=NAMELESS_SESSION=true`) is off in every released build. Why: the provider is one switch for all versions. A version that cannot take a nameless account along at sign-in must never make one, or people lose their coins and favourites. Turn it on by default together with the merge.
- Before that, measure the first open on a real phone. A refused request took more than 4 seconds on the simulator (30 December 2026), and the splash waits for it.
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

## App

- `NamelessSession.ensure` (`lib/auth/nameless_session.dart`) makes the session. `completeSignIn` then does the same setup as for a real account, without a name, a username, follows or anything public. While the provider is off, `ensure` answers false, asks no more until the next start, and the app asks for sign-in as before.
- `PrismUsersV2.loggedIn` means "has a session", also a nameless one. `hasAccount` means "signed in with Google, Apple or email". Use `requireSignedInAction` for what is private to the person, and `requireAccountAction` for what other people see. Social pages treat a nameless person like a guest.
- Routes: `RouteAccess.session` and `owner` let a nameless session in, `account` does not.
- Google, Apple and reviewer sign-in run inside `NamelessSession.holdFor`. It waits for a running attempt, and no attempt starts before the sign-in ends. Firebase can finish an anonymous sign-in after the 10 second limit: when the person has a real account by then, the app ends that late session, and the person signs in again.
- A nameless person who signs in for a page keeps that page: the session change is not "another account" (`sessionOwnerLeft` in `lib/main.dart`).
- The Leaderboard opens for a nameless person. The Following tab is empty for them and shows the global top rows.
- A new install waits up to 4 seconds on the splash for the session, then opens on Home. When it gets none, it shows the welcome page. `onboarded_v2_new` is stored as false after sign-out and account deletion, so those people get the welcome page and can pick another account. A guest from an older version gets a session in the background at the next start.
- The welcome page no longer shows the terms to everyone, so the sign-in sheet has the terms sentence (App Review 1.2).
- When Firebase ends a nameless session, the app makes a new one and says nothing.
- `nameless_session` has the source, the result, the reason and the time. `auth_provider` is `nameless`, and `logged_in` stays 0.

## Still to do

1. Sign-in later: link the account. A server callable clears `nameless` and reserves the username. When the Google or Apple account already has a Prism account, Firebase refuses the link, so the two must be merged. Never add the coins of nameless accounts without a limit, or people can farm them.
2. Pro: buy and restore without sign-in. RevenueCat must use "Transfer to new App User ID".
3. "Delete my data", and a job that removes nameless accounts nobody uses.

## Limits

- Firebase allows 100 new accounts an hour from one IP address. The app must work when it gets none, and try again later.
- A nameless account is lost when an Android app is removed (`allowBackup` is false). On iPhone it stays in the keychain.
- A reinstall gives new free saves.
