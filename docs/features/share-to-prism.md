# Share to Prism

## Decisions

- Guests: iOS guests see the share sheet, and every action asks them to sign in first. The editor that Set opens hides Share, so the shared image goes nowhere the user did not choose. Android has no guest mode.
- `shareLinkImage` guests may call it, because a guest sees the sheet before sign-in.
- Android: `ShareTargetActivity` is translucent with no UI. A share opens in the sender's task, and MainActivity there would start a second Flutter engine. So it starts MainActivity with `prism://share-in` and FLAG_ACTIVITY_NEW_TASK.
- Android refuses `file://` streams and content from Prism's own providers, so a share cannot point Prism at private files.
- Only the `prism:` scheme carries a share. A web link to `/share-in` is not a share.
- iOS image providers must supply a file representation. There is no `Data` or `UIImage` fallback, so a large photo uses little extension memory.
- iOS pending link is a single slot. A later share replaces a still-pending share. The system can drop the URL while Prism starts, so Prism also takes the pending link at startup and on resume.
- iOS `openURL` goes only to `UIApplication` in the responder chain. `UIWindowScene` has the same selector but expects a different options type.
- The dispatcher does not skip a text whose sheet is already open: a new system link first closes the open sheet, so a new delivery of the same text must open a new sheet.
- Make it fit sends the photo to fal.ai and Google Cloud Vision. It checks the account before preparing the upload, after preparation, and before a retry.
- The downloader fails closed when an `HttpOverrides` network policy is installed. Do not replace the local-QA fixture allowlist with public internet access. Local QA cannot download page images through the production downloader.

## Server rate limit (`shareLinkImage`)

- 30 lookups per caller address in a fixed 10-minute window aligned to Unix time. A caller can make 30 just before a boundary and 30 just after. This is not a rolling window.
- The address is the last `X-Forwarded-For` entry for direct gen2 callable ingress. Earlier entries can be client-supplied. Do not switch to the first entry. Missing or malformed final entries fail closed. Never fall back to an earlier entry, Express `ip`, or an "unknown" bucket.
- Users behind the same NAT share a quota. Extra proxies, Hosting rewrites or load balancers can make the last entry a proxy address. Verify the header behavior on the actual gen2 endpoint before release and after any ingress change.
- The counter key `shareLinkQuota/<hash>_<window>` is pseudonymous, not anonymous. An unsalted IPv4 hash can be recovered by enumeration, and the stable hash links windows.
- `expireAt` is 20 minutes after the window start. Firestore TTL deletion is asynchronous, typically within 24 hours after expiry. The window in the document ID resets the quota without waiting for deletion.
- A Firestore outage or exhausted retries returns `{imageUrl: null, reason: "error"}`. Failure is closed, not an unmetered fallback. Invalid URLs do not consume quota.

## Limits

- iOS gives no source app. One image for each share.
- A web page that hides its og:image behind JavaScript has no image for Prism.
- Known transport limit: cancelling during a stalled TLS handshake can leave the connection open until the peer closes (pinned Dart SDK, `SecureSocket.secure` detaches the raw socket). The 20 s result deadline is not a socket-lifetime guarantee. The skipped test `closing during stalled TLS closes the peer` records it. Run it with `fvm flutter test --no-pub --run-skipped --plain-name 'closing during stalled TLS closes the peer' test/features/share_in/data/share_link_image_repository_test.dart`.
- Known limit: if the pending-link path opens the sheet first, a late system delivery with the same UUID closes that sheet before `main.dart` rejects the duplicate in `deepLinkBuilder`. The router returns to the host. Correct rejection must happen before the router delegate handles the link.
- Native sweeps run on the next activation. Deletion at exactly 24 hours while both processes are stopped is not guaranteed.
- Native package and Dart tests do not prove the iOS extension-to-app OS handoff. `swift test --package-path ios` (Swift 6.2 or later, macOS) is native package proof, not an app or extension build.

## Release setup (iOS owner)

1. In the Apple Developer portal, register the App ID `com.hash.prism.ShareExtension`.
2. Enable the App Groups capability on that App ID. Select `group.com.hash.prism`.
3. Create App Store and development provisioning profiles for it. Or let Xcode automatic signing make them, with the same team as Runner.
4. Encode the App Store profile with base64. Save it as the GitHub secret `IOS_SHARE_EXTENSION_PROVISIONING_PROFILE_BASE64`. TestFlight stops with "no provisioning profile for PrismShareExtension" until this secret exists.
5. Archive the app. Check that `Prism.app/PlugIns/PrismShareExtension.appex` is in the archive.

Target script: `ruby ios/scripts/add_share_extension_target.rb`. It is safe to run again.

## Release order

Do not deploy without the owner.

1. Deploy the TTL policy for the quota counters: `firebase deploy --only firestore:indexes`.
2. Deploy the callable: `firebase deploy --only functions:shareLinkImage`.
3. Release the app builds. A build without the callable shows "Prism cannot use this link." for web links. Images and Prism links still work.

No Worker change and no rules change are needed.

## Testing tricks

- A device share of a web page whose og:image is on a public CDN proves a pinned download only when the sheet shows the image preview and the Set, Fit and Upload rows. The sheet first shows a loading state and can then show an error, so an open sheet alone proves nothing.
- iOS: test an image and a Prism link with the app terminated and running. Close the sheet, background and resume, and confirm it does not reopen. Test a dropped system URL so only the pending-link path delivers it.
- On the iOS 27 Simulator, agent-device cannot pick an app in the share sheet. Its tap cancels the sheet and the extension never starts (#842). Tap the Prism cell from an XCUITest (`XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")`). In Safari on iOS 27, Share is in the Page Menu.

## Open checks

- `shareLinkQuota` is client-inaccessible (default deny) and has a TTL on `expireAt`. No rules smoke test or index test covers either yet.
