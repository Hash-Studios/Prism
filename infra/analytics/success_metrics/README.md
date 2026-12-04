# Prism Success-Metrics Dashboard (GA4 + Looker Studio)

Data model and status logic for the traffic-light dashboard requested in `ROADMAP.md`, `GROWTH.md` and `REVENUE.md`. It creates the `prism_dash.*` tables from the SQL in `sql/`.

## Source dependencies

Create these daily source tables first:

- `prism_raw.revenuecat_daily(event_day, net_revenue_usd)`
- `prism_raw.admob_daily(event_day, estimated_revenue_usd)`
- `prism_raw.play_non_rc_daily(event_day, non_rc_revenue_usd)`
- `prism_raw.crashlytics_daily(event_day, crash_free_users_pct, fatal_issue_count)` (the app has no Crashlytics today, so this source needs a decision)
- GA4 BigQuery export dataset (`analytics_<property_id>.events_*`)

## Execution order

Run the files in `infra/analytics/success_metrics/sql/` in numeric order: `00_staging_and_sources.sql` to `07_kpi_status_daily.sql`, then `08_validation_checks.sql`.

## Scheduling

Create one scheduled query pipeline, run daily after all source ingestions complete, in this order: `02_subscription_funnel_daily.sql`, `03_ai_coins_daily.sql`, `04_geo_mix_daily.sql`, `05_quality_daily.sql`, `06_kpi_daily.sql`, `07_kpi_status_daily.sql`.

## Looker Studio

Use `infra/analytics/success_metrics/looker_studio/dashboard_spec.md` as the page-by-page blueprint.
