# Analytics tracking reference

The typed contract is `lib/core/analytics/schema/analytics_events.yaml`. Run `make analytics-gen` after edits.

## Reading the data

- Delivery is best effort. A completed analytics future is not proof of ingestion.
- A session is the lifetime of a provider instance in the app process. It is not an idle-timeout session and not a cross-device identity.
- Not every legacy navigation path supplies a request ID. Do not manufacture one to claim an origin that was not captured.
- Join attempts to terminal results before you compute success rates. Raw result counts contain retries.
- Screen views are navigation observations, not visibility impressions.
- Filter by provider and source, and join correlation IDs, before you compare conversion rates.
- Streak milestones come from the server, not client modulo arithmetic.

## Revenue reporting

- `purchase_verified` is the completed SDK transaction or an explicitly marked restore. Restore events are not new sales.
- `subscription_conversion.price_type=catalog` is the package catalog price and currency at checkout. It does not establish the amount charged, a paid renewal, a refund, or recognized revenue. Free trials, offers, taxes and store settlement can differ. Never sum catalog prices as collected revenue.
- For authoritative revenue, configure RevenueCat's Mixpanel integration in the RevenueCat project dashboard with the Mixpanel project token and matching RevenueCat app-user IDs.
  - Confirm which purchase, renewal, cancellation, expiration and refund events the integration emits.
  - Verify a sandbox purchase, renewal and refund against RevenueCat's event history and Mixpanel Live View.
  - Build revenue reports from RevenueCat's charged amount, currency and transaction identifiers. Deduplicate initial purchases against native receipt events.
  - Do not enable both a webhook importer and the integration without one transaction and event deduplication policy.
- Dashboard configuration, credentials and live validation are separate release steps. Code does not apply them.

## Marketing site

- The static export sends Mixpanel requests only when built with `NEXT_PUBLIC_MIXPANEL_TOKEN`. Set the public token in the hosting build environment and rebuild the export to enable collection.
- Do Not Track and Global Privacy Control disable browser events. No account ID or arbitrary query string is sent.
- Events are defined in `web/components/analytics.tsx`. Notes: [landing pages](../web/docs/search-landing-pages.md#analytics).
