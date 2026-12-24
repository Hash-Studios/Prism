# Meta ads attribution

- Meta ads measure installs, trials, purchases and renewals for Prism on Google Play and the App Store.
- Remote Config flag `meta_ads_enabled`, default `false`. With the flag off, the device sends nothing to Meta. RevenueCat can still send server events for previously tagged customers.
- Code: `lib/core/purchases/meta_attribution.dart` (the service), `lib/core/purchases/meta_ads_flag.dart` (the flag), `lib/features/ads/data/ad_consent.dart` (consent inputs).

## What is sent, where, and when

| Event | Source | Identifiers sent | Needs |
|---|---|---|---|
| Install | Meta SDK on the device. The first `activateApp` call is the install. | Meta anonymous ID, IDFA or Google ad ID, device model, OS, app version, IP | Flag on and consent allowed |
| App open | Meta SDK. Prism logs `fb_mobile_activate_app` at launch (Android) and on a resume after 60 seconds or more in the background (both platforms), the same session rule that Meta uses. With automatic logging off, the SDK logs no app opens itself. | Same as install | Flag on and consent allowed |
| Trial start (`StartTrial`) | RevenueCat server to Meta | `$fbAnonId` or the platform ad ID. Other matching fields can include `$ip` and `$idfv`. | Integration on, eligible identifiers on file and ATT authorized for App Store events with the recommended settings |
| Purchase, trial conversion, renewal (`Subscribe`) | RevenueCat server to Meta | Same as trial start | Same as trial start |
| Non-renewing purchase (`fb_mobile_purchase`) | RevenueCat server to Meta | Same as trial start | Same as trial start |
| Cancel, refund | Not sent. RevenueCat's Meta integration has no event for them. | None | None |

"Consent allowed" means all of these, checked in this order. The first check that fails names the gate (`MetaGate`):

1. `meta_ads_enabled` is on. The first launch waits up to 10 seconds for the Remote Config fetch, so the install is not lost to the default.
2. The native build has both a Meta app ID and a client token.
3. iOS: the user allowed App Tracking Transparency (ATT). There is no second ATT prompt; the service reads the answer of the existing prompt.
4. Android: the Google ad ID is not limited or deleted.
5. Google's consent tool (UMP) returns `PrivacyOptionsRequirementStatus.notRequired`. UMP asks for a privacy options entry point only for the messages that the user must be able to reopen: GDPR (EEA, UK, Switzerland) and the US state regulations. `ConsentStatus` is not a region signal: on iOS an IDFA explainer message makes it `required` or `obtained` in every region, so a gate on it refused every iOS user (found on a device in India). UMP uses the [privacy messages configured for the app in AdMob](https://developers.google.com/admob/flutter/privacy). Prism does not check geography separately.
   - The check refreshes UMP without showing a form, even for premium users. A stored answer can refer to another region.
   - A failed or timed-out update, a `ConsentStatus.unknown` answer, or a privacy options change while it runs, counts as refused. Concurrent checks share one update.

## How the app stops double counting

- Meta counts each purchase once, from RevenueCat.
- The SDK's automatic event logging stays off in native config and is never turned on. Its in-app purchase logging runs only with automatic logging on, so it never starts.
- Both platforms call `activateApp` for the install. Android also needs an explicit first open with automatic logging off. On iOS the SDK can restore its session before Flutter reports a resume, so another `activateApp` can skip the event. Prism explicitly logs each subsequent open on both platforms.
- SDK network debug logging is never turned on.
- No code calls `logPurchase`, `logSubscribe`, `logStartTrial` or `logInitiatedCheckout`. `test/core/purchases/meta_attribution_test.dart` fails if any file calls them, or if a file other than `meta_attribution.dart` imports the SDK.
- Also set "Log In-App Events Automatically" to **No** in the Meta app settings (owner step 4).

## Cases

| Case | Meta SDK | RevenueCat |
|---|---|---|
| Flag off | Not started. No Meta call. No consent read. | No device identifier request. Stored RevenueCat IDs are not cleared. |
| Missing native config or an unavailable gate | Not started | No change to previously stored IDs |
| Flag on, consent allowed | Started once per launch. Install and app opens are sent. | `setFBAnonymousID`, then `collectDeviceIdentifiers` (explicit collection) |
| iOS "Ask App Not to Track" | Not started | Requests removal of `$fbAnonId`, `$gpsAdId` and `$idfa`. No identifier collection. |
| iOS ATT not answered yet | Waits. The resume after the ATT alert decides again, also when that resume arrives during a running decision. | Waits |
| Android ad ID limited or deleted (ad personalization off) | Not started | Requests the same three removals |
| UMP privacy options `required` or `unknown` | Not started, even when the user accepted the UMP form. Meta is not a vendor in that form. | Requests the same three removals |
| Guest (no account) | Same rules as a signed-in user | Tags the anonymous RevenueCat customer |
| Sign-out | No change | Tags the new anonymous customer again |
| Sign-in or account switch | No change | Tags the new customer again |
| SDK startup fails | Startup and purchases continue. No resume events. | `collectDeviceIdentifiers` still runs when allowed. No anonymous ID is sent. |
| Anonymous ID lookup fails after activation | App opens continue. | Collects device identifiers without sending a Facebook ID. |

- The gate is decided once per launch. iOS ends the app when the user changes Tracking in Settings, so the next launch reads the new answer. An Android ad ID change applies at the next launch.
- Prism sets RevenueCat's `automaticDeviceIdentifierCollectionEnabled` to false. Otherwise even setting an empty Facebook ID can collect device identifiers. Prism requests collection explicitly after consent.
- On refusal Prism calls `setAttributes` with empty values for the current customer's three matching keys. [RevenueCat documents empty values for deletion but also describes device identifiers as immutable](https://www.revenuecat.com/docs/customers/customer-attributes). A successful SDK call does not prove deletion on the server.
- [RevenueCat can forward events with either the Facebook ID or the platform ad ID](https://www.revenuecat.com/docs/integrations/attribution/meta-ads). Before enabling production delivery, verify in a sandbox that a previously allowed customer who revokes consent no longer generates Meta deliveries. Keep the integration off if revocation cannot be confirmed.
- Keep "Send events when ATT consent is not authorized" off in RevenueCat.

## Native config

Both platforms keep the SDK off until Dart starts it:

| Setting | iOS (`ios/Runner/Info.plist`) | Android (`android/app/src/main/AndroidManifest.xml`) |
|---|---|---|
| Do not start at launch | `FacebookAutoInitEnabled` `false` | `com.facebook.sdk.AutoInitEnabled` `false`, and `FacebookInitProvider` removed |
| No automatic events | `FacebookAutoLogAppEventsEnabled` `false` | `com.facebook.sdk.AutoLogAppEventsEnabled` `false` |
| No ad ID until allowed | `FacebookAdvertiserIDCollectionEnabled` `false` | `com.facebook.sdk.AdvertiserIDCollectionEnabled` `false` |
| No screen titles or URLs on events | `FBSDKAutoLogMetaDataEnabled` `false` | `com.facebook.sdk.AutoLogMetaDataEnabled` `false` |
| App ID | `FacebookAppID` = `$(META_APP_ID)` | `@string/facebook_app_id` |
| Client token | `FacebookClientToken` = `$(META_CLIENT_TOKEN)` | `@string/facebook_client_token` |
| Display name | `FacebookDisplayName` = `Prism`, the same as `CFBundleDisplayName` | Not used |

- iOS also lists Meta's SKAdNetwork IDs `v9wttpbfk9.skadnetwork` and `n38lu8286q.skadnetwork`.
- The app does not register the `fb<APP_ID>` URL scheme. Only Facebook Login and Share need it.
- After consent, Dart calls `initializeSdk`, `setAdvertiserIdCollectionEnabled(true)` and `activateApp`. It logs the Android app open and reads `getAnonymousId` on both platforms.
- Android removes `ACCESS_ADSERVICES_CUSTOM_AUDIENCE`, which the Meta SDK adds for Privacy Sandbox custom audiences. Prism uses Meta only for attribution.
- `test/core/purchases/meta_native_config_test.dart` fails if a native off switch changes.

## Build-time values (Doppler)

| Doppler key | Configs | Goes to | Secret |
|---|---|---|---|
| `META_APP_ID` | `dev`, `prd` | Dart define (already used by Instagram Stories sharing) and `PRISM_META_APP_ID` for native config | No |
| `META_CLIENT_TOKEN` | `dev`, `prd` | `PRISM_META_CLIENT_TOKEN` for native config only. Never a Dart define. | Yes. Never print it. |

- `tool/flutter_with_doppler.py` exports `PRISM_META_APP_ID` and `PRISM_META_CLIENT_TOKEN`. `ios/Flutter/Debug.xcconfig`, `ios/Flutter/Release.xcconfig` and `android/app/build.gradle` read them. When Doppler has no value, a `PRISM_META_*` value already in the shell stays. QA builds use this for placeholder IDs.
- Debug builds only: `--dart-define=META_ADS_QA_ON=true` turns the flag on without Remote Config. The consent checks still apply.
- The wrapper sets `META_NATIVE_CONFIGURED=true` in Dart only when both native values are present, including shell overrides. Without this define the gate stops at `notConfigured`. The Instagram sharing app ID alone cannot start Meta.
- A Meta app ID is not secret. The client token is in the app bundle by Meta's design, but keep it out of logs and Dart.

## How to turn it off

- For everyone: set `meta_ads_enabled` to `false` in Remote Config. It applies at the next launch. To also stop RevenueCat's server events for customers that already have a Meta ID, turn off the Meta Ads integration in RevenueCat.
- To stop tracking on one device, turn off Prism in iOS Settings > Privacy & Security > Tracking, or select Android Settings > Google > Ads > Delete advertising ID. This does not guarantee that RevenueCat stops deliveries for the customer.

## Owner steps

Only the owner can do these. Do them in this order.

1. In Meta Business Suite, create the business account and an ad account.
2. In Meta for Developers, create an app (type Business). Add the Android platform with package `com.hash.prism` and the iOS platform with bundle `com.hash.prism` and App Store ID `6670200846`.
3. Copy the App ID and the Client Token (App settings > Advanced > Client token).
4. In the Meta app, set Settings > Platform > "Log In-App Events Automatically" to **No**.
5. Done: `META_APP_ID` and `META_CLIENT_TOKEN` are in Doppler `prism/dev` and `prism/prd`. If you rotate the client token, update both configs. Check names only: `doppler secrets --project prism --config prd --only-names`.
6. In Events Manager, link a dataset to the app, then generate a Conversions API access token (dataset Settings > Generate access token).
7. In RevenueCat, open Integrations > Meta Ads. Test the Conversions API with a sandbox dataset ID and token. Keep "Send events when ATT consent is not authorized" off. Verify revocation before enabling production delivery for Trial Started, Initial Purchase, Trial Converted, Renewal and Non-Renewing Purchase.
8. Apply the App Store App Privacy draft `docs/privacy/app-store-privacy-meta.json` (current state in `docs/privacy/app-store-privacy-current.json`; check with `asc web privacy plan` first) and the Play Data safety draft `docs/privacy/play-data-safety-meta.md`. The ATT text in `ios/Runner/Info.plist` and the six `InfoPlist.strings` files now names ad measurement.
9. Ship a store build. This is a native change, so Shorebird cannot ship it. See the `prism-release` skill.
10. Verify how UMP responds in the EEA, the UK, Switzerland and regulated US states with the app's AdMob messages. Then set `meta_ads_enabled` to `true` in Remote Config.

## Verify

- `fvm flutter test test/core/purchases/meta_attribution_test.dart test/core/purchases/meta_native_config_test.dart test/features/ads/ad_consent_test.dart`
- Each launch with the flag on sends the analytics event `meta_attribution_gate` with `gate` (the final `MetaGate` name) and, after the consent check, `ump` (`<consentStatus>/<privacyOptions>`, `update_failed:<code_N|timeout|type>`, `read_failed`, or `not_checked` when the privacy options opened during the check). `code_N` is UMP's native error code: iOS `UMPRequestErrorCode` (1 internal, 2 invalid app ID, 3 network, 4 misconfiguration), Android `FormError.ErrorCode` (1 internal, 2 internet, 3 invalid operation, 4 timeout). The error message stays out because it can name the app ID. No IDs. A launch where the ATT prompt stays unanswered sends no event, because its gate never becomes final. Use it to see which check failed in a release build.
- On a test device, check that a disabled flag or denied consent produces no Meta traffic. With consent, compare the `MetaAttribution` gate result with Meta Events Manager. Keep SDK network logging off.
- Confirm a sandbox purchase produces one Meta Ads request in RevenueCat Customer History. Revoke consent, relaunch, and let RevenueCat sync. Check the same customer's attributes and confirm the next sandbox renewal generates no Meta request. Repeat for Android ad ID deletion and for UMP refusal with ATT still authorized.
