# GA4 Custom Definitions for Prism Success Dashboard

Register these definitions in GA4 Admin before validating Looker Studio cards.

## Event-scoped custom dimensions
- `source`
- `source_context`
- `placement`
- `result`
- `rc_or_fallback`
- `action`
- `mode`
- `package_type`
- `product_id`
- `currency`
- `subscription_tier`
- `premium_content`
- `is_premium`
- `free_trial`
- `method`

## Event-scoped custom metrics
- `amount`
- `price`
- `coins_spent`
- `required_coins`

## Key events (ads funnel)
Mark these events as key events in GA4. Google Ads imports them as conversions, one event per step:
- `first_open` (automatic)
- `onboarding_v2_completed`
- `first_wallpaper_used` (once per install, `method` is `set` or `download`)
- `paywall_impression`
- `rc_trial_start` (sent by the RevenueCat Google Analytics integration)
- `purchase` (sent by the RevenueCat Google Analytics integration, with `value` and `currency`)

Do not import `trial_started`, `subscription_conversion` or `in_app_purchase` into Google Ads as well, or each trial
and sale counts twice. `subscription_conversion` stays for in-app reporting. Its `price` is the catalog price, except
on a trial start (`free_trial=1`), which charges nothing and sends `price` 0.

`first_wallpaper_used` fires once per install. Installs that finished onboarding before the version that added it
never send it.

## User properties to register
- `subscription_tier`
- `is_premium`

## Notes
- App instrumentation emits canonical snake_case names.
- Legacy aliases (`reportSetup`, `reportWall`) are normalized in-app.
- For `is_premium`, values are emitted as string flags (`0`/`1`).
