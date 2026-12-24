# Verified rewarded ads

The `beginRewardedSession`, `getRewardedSession` and HTTP `admobRewardedSsv` functions run in `us-central1`, matching `appFunctions`. Deploy and enable only with owner approval before shipping clients. Project memory says SSV went live on 2026-10-31 (unverified in code).

## Contract rules

- Send `userId` and the entire opaque `customData` from the reserved response to Google's SSV options before showing the unit. Never construct customData locally. It is not client proof.
- There is no claim endpoint. Client reward callbacks never authorize coins.
- Google documents the SSV `ad_unit` as the numeric unit suffix. Settlement accepts that value or the full frozen unit ID. A real signed Google callback is required before rollout.
- Account deletion removes `rewardedAdSessions` and the display lock. Only `rewardedAdGoogleTransactions` replay records remain. Do not remove the `creatorDeletionState` deletion barrier or reuse deleted UIDs.
- Disabling reservations or changing unit or reward configuration does not cancel accepted reservations. Settlement checks the metadata frozen at reservation.

## Fail-closed configuration

Set all of these in Doppler `prism/prd`. `make functions-env` (run by `make functions-deploy`) writes them to the deployed Functions environment, and it stops if one is missing:

- `REWARDED_AD_ENABLED=true` (all other values disable the new path).
- `REWARDED_AD_ANDROID_UNIT_ID` and `REWARDED_AD_IOS_UNIT_ID`: exact production `ca-app-pub-<16 digits>/<10 digits>` rewarded units.
- `REWARDED_AD_GOOGLE_REWARD_TYPE`: exact AdMob reward item (1 to 64 ASCII letters, digits, spaces, underscore, dot or hyphen).
- `REWARDED_AD_GOOGLE_REWARD_AMOUNT`: exact positive integer AdMob reward amount.

Google reward metadata is not Prism's coin amount. Prism freezes its amount from the server economy at reservation. Google's sample publisher ID and its test units are refused, and test units cannot settle production coins. Configure AdMob SSV to the deployed `admobRewardedSsv` HTTPS URL.

## Legacy rollout exposure

- `awardCoins(action: rewardedAd)` still trusts the client by default, to preserve installed clients. It is **not SSV-secure**, whatever the app version, request ID, cooldown or cap. Enabling SSV alone does not remove that exposure.
- The owner must approve setting `REWARDED_AD_LEGACY_UNTIL` to an ISO timestamp. Before it, old behavior remains. At and after it, all legacy rewarded awards fail with failed-precondition. An unset cutoff keeps compatibility. An invalid cutoff disables legacy awards. No client-version signal bypasses the cutoff.
- Deploy, config changes and the final cutoff are separate owner-approved steps. Do not describe production rewards as exclusively verified until the cutoff is effective.
