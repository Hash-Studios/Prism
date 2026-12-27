# Deep links

## Rules

- `lib/core/router/deep_link_route_catalog.dart` owns paths and query validation. A new route needs a row in `routeAccess` (`lib/core/router/route_access.dart`), matching native association declarations and Worker routing.
- Choose the strictest access rule that the Firestore rules let the page read. A Public route needs `firestore.rules` to let a signed-out user read what the page shows. A guest can read `profiles/{uid}`, `usernames/{name}`, `publicFolders/{id}` and its `items`, `folderTrending` and `creatorDirectory`. These hold only public projections. Follower lists, private `folders` and every write need sign-in.
- Guests follow the same rules on Android and iOS. An `open` route (startup, onboarding, sign-in, not found and About) opens for everyone. A `public` route opens without an account while `guestBrowsingAllowed` is on. Any other route goes to sign-in, and Back returns to the page under it.
- Short links with `type: "page"` accept only catalogued app paths. A short link can end in `?d=1`. Only Prism wall shares add it. The website uses it for desktop mode. The app ignores it.
- Google Play links on Worker pages carry `referrer=`. Its decoded value is `prism_path=<URL-encoded path and query>`, at most 512 bytes. The app reads it once after an install. Change it in the Worker (`playStoreLink`) and the app together.
- "Open in Prism" on iPhone goes to the other Prism host. When nothing opens, the page sees that host as the referrer and puts the App Store first. Do not add a marker to the link: shipped apps refuse unknown query keys.
- On the web, a wall share on a computer goes to `/wallpaper/<id>?view=desktop` when the wall is live in the catalogue, and `/user/<name>` goes to `/creator/<name>` when that page exists. Any other link, a malformed document, or a Firestore read that fails or takes over 2 seconds, shows the card.
- The invite page reads the coin amount from `economyConfig/current`. If the read fails, or the server would not pay that amount, it names no amount.
- Admin links never grant admin access. The guard rejects unauthorized users.
- Android restart trap: Android can stop Prism in the background and keep its task in Recents. A later widget, tile or link tap then re-creates the old Activity from its first intent, and sends the new link with `onNewIntent` before the router listens. `LaunchLinkBuffer` keeps these links, and a kept link replaces the old first intent.
- Play Store links on Prism's web pages carry `referrer=`. Its decoded value is `prism_path=<URL-encoded path and query on prismwalls.com>`, at most 512 bytes. `install_referrer_link.dart` reads it on a fresh Android install, checks it with `DeepLinkParser` and opens it once through the dispatcher. An updated app ignores it. iPhone has no referrer: people tap the link again, or use "I have an invite" on the Invite friends page. Prism reads the clipboard only after that tap.

## Website and release checks

- The website keeps `/`, `/privacy`, `/terms` under Next.js. Cloudflare receives app paths, short links, association files and API paths.
- Cloudflare matches the query string as part of the URL. App path patterns end in `*`, so `/shopper` passes through to the website origin.
- Run from the repo root: `node tool/deep_link_contract_check.mjs` and `make cloudflare-worker-check`.
- Deploying the Worker is a separate release step, after review and approval: `cd infra/cloudflare/worker && npx wrangler deploy`.
- After the deploy, verify the AASA and asset-links files on both hosts. Open representative app-page and short links on iOS and Android. Confirm `/`, `/privacy`, `/terms` still render from the website.
- A Worker deploy cannot add pages to an older app build. Local checks do not prove hosted CI, deployed Worker routing, device link handling or live store behavior.
