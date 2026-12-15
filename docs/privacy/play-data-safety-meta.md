# Play Data safety: Meta ads attribution

Status: draft. Do not apply until the owner gives the OK. Apply it in Play Console > App content > Data safety before the release that ships Meta attribution (see `docs/features/meta-ads-attribution.md`).

Meta is not a service provider here: it uses the data to measure ads. So each type below is **shared** with Meta, not only collected. RevenueCat stays a service provider and is not a new share.

## Changes

Keep every answer that is there now. Add only these.

| Section > data type | Collected | Shared | Who gets it | Purposes to add | Optional |
|---|---|---|---|---|---|
| Device or other IDs > Device or other IDs | Yes (already, for AdMob) | Add **Shared** | Meta (Meta SDK: Meta anonymous ID, Google ad ID; RevenueCat server: same IDs) | Analytics, Advertising or marketing | Yes. The user can delete the ad ID or opt out of ad personalization. |
| Personal info > User IDs | Yes (already, for the account and RevenueCat) | Add **Shared** | Meta (RevenueCat server: hashed RevenueCat app user ID, which is the Prism account ID for signed-in users) | Analytics, Advertising or marketing | Yes |
| App activity > App interactions | Yes (already, for analytics) | Add **Shared** | Meta (install and app open events) | Analytics, Advertising or marketing | Yes |
| Financial info > Purchase history | Yes (already, for RevenueCat) | Add **Shared** | Meta (RevenueCat sends trial start, purchase and renewal: product, price, currency, time) | Analytics, Advertising or marketing | Yes |

## Answers that do not change

- Data is encrypted in transit: Yes.
- Users can request deletion: Yes (existing account deletion and contact email).
- No new data type is collected. IP address goes to Meta with each request, but the app does not derive location from it, so "Approximate location" stays as it is.
- Ads: "Contains ads" stays Yes.

## Advertising ID declaration

Play Console > App content > Advertising ID: keep "Yes, uses advertising ID". Add the purposes **Analytics** and **Advertising or marketing** (attribution) if they are not already checked.
