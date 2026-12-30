# Prism Analytics & Metrics Playbook

The typed event contract lives in `lib/core/analytics/schema/analytics_events.yaml`, enums in `lib/core/analytics/events/analytics_enums.dart`, and the 25 user properties in `lib/core/analytics/events/analytics_user_properties.dart`. Run `make analytics-gen` after editing the schema.

Both **Firebase Analytics (GA4)** and **Mixpanel** receive the same normalized events through `lib/core/analytics/analytics_runtime.dart`, with Firebase-safe truncation and parameter caps enforced in `lib/core/analytics/providers/firebase_analytics_provider.dart` and Mixpanel People + super-property syncing in `lib/core/analytics/providers/mixpanel_analytics_provider.dart`.

---

## 1. Reading the Data (Guardrails)

- Delivery is best effort. A completed analytics future does not guarantee ingestion.
- Boolean event parameters are encoded on the wire as integers (`1` for true, `0` for false) for GA4 and Mixpanel parity. Filter all boolean properties using `1` / `0`.
- Sessions are managed by `lib/core/analytics/analytics_session_manager.dart`: `analytics_session_id` rotates after 30 minutes of background inactivity (matching GA4). Foreground time pauses on `inactive`/`paused`/`hidden`/`detached`.
- Join attempt events to terminal outcome events (or correlation IDs) before computing success rates. Raw result counts include retries.
- Screen views and dwell come from `lib/core/analytics/analytics_route_observer.dart` and `showPrismSheet(..., routeName: ...)`.
- Streak milestones are server-owned, not client modulo arithmetic.
- The debug panel sends no events of its own. The route observer still records its screen view and dwell. Only admins can open it, so exclude that screen from product cohorts and funnels.

---

## 2. All 25 User Properties & Audience Segmentation

Synced with deduplication by `lib/core/analytics/analytics_audience_sync.dart` (within GA4's 25-property, 24-char name, and 36-char value caps). In Mixpanel, all 25 are attached as super properties (available on every event) and synced to People profiles for identified users.

### Identity & Billing (5)
| Property | Wire Values / Buckets | Use in Mixpanel / GA4 |
|---|---|---|
| `logged_in` | `0`, `1` | Split signed-in members vs everyone else. A nameless session has `0`, but it has a user id |
| `is_premium` | `0`, `1` | Active Pro subscriber slice (including guest Pro) |
| `subscription_tier` | `free`, `pro`, `lifetime` | Plan mix & LTV segmentation |
| `trial_status` | `none`, `active`, `converted` (`converted` means premium without an active trial) | Trial-to-paid conversion & churn |
| `has_ever_purchased` | `0`, `1` (sticky) | Win-back audience: `has_ever_purchased=1` AND `is_premium=0` |

### Acquisition & Cohort (5)
| Property | Wire Values / Buckets | Use in Mixpanel / GA4 |
|---|---|---|
| `install_cohort_week` | ISO UTC week, e.g. `2026-W52` (set-once) | Weekly retention cohorts |
| `install_source` | Store / referral / campaign label (set-once) | Channel quality & ROAS |
| `days_since_install_bkt` | `d0`, `d1_3`, `d4_7`, `d8_14`, `d15_30`, `d31_90`, `d91_180`, `d180_plus` | Lifecycle stage breakdown |
| `auth_provider` | `google`, `apple`, `nameless`, `guest` | Auth method distribution |
| `app_locale` | BCP-47 tag (e.g. `en`, `es`, `hi`) | Localization priority & geo mix |

### Engagement & Churn (6)
| Property | Wire Values / Buckets | Use in Mixpanel / GA4 |
|---|---|---|
| `user_segment` | `new_unactivated`, `new_activated`, `casual`, `engaged`, `power`, `pro_subscriber`, `creator`, `resurrected` | Primary audience composition report |
| `session_count_bucket` | `1`, `2_3`, `4_10`, `11_25`, `26_50`, `51_100`, `100_plus` | Visit depth |
| `streak_bucket` | `0`, `1_2`, `3_6`, `7_13`, `14_29`, `30_89`, `90_plus` | Habit formation |
| `rank_id` | Current gamification rank | Progression distribution |
| `coin_balance_bucket` | `0`, `1_49`, `50_199`, `200_499`, `500_1999`, `2000_plus` | Economy sink/faucet health |
| `walls_used_bucket` | `0`, `1`, `2_5`, `6_15`, `16_50`, `51_100`, `100_plus` | Core product value depth |

### Creator & Social (3)
| Property | Wire Values / Buckets | Use in Mixpanel / GA4 |
|---|---|---|
| `is_creator` | `0`, `1` | Creator vs consumer split |
| `following_bucket` | `0`, `1_5`, `6_20`, `21_50`, `50_plus` | Social graph density |
| `followers_bucket` | `0`, `1_10`, `11_50`, `51_250`, `251_1000`, `1000_plus` | Creator tiering |

### Personalization, UX & Retention Adoption (6)
| Property | Wire Values / Buckets | Use in Mixpanel / GA4 |
|---|---|---|
| `top_interest` | Top learned category/mood | Content taste segmentation |
| `theme_mode` | `system`, `light`, `dark` | Appearance preferences |
| `grid_density` | `compact`, `comfortable`, `large` | Layout preference adoption |
| `low_data_mode` | `0`, `1` | Bandwidth-constrained audience share |
| `push_perm_status` | `granted`, `denied`, `provisional`, `unknown` | Reachable push audience |
| `auto_rotate_enabled` | `0`, `1` | Sticky retention feature adoption |

### How to Answer "Who is our main audience?"
- **Mixpanel:** Insights -> Unique Users of `app_session_start` over the last 30 days -> Break down by `user_segment`, `app_locale`, `top_interest`, `is_premium`, `is_creator`, and `days_since_install_bkt`.
- **GA4:** Explore -> Free Form -> Active Users by custom user-scoped dimensions `user_segment`, `top_interest`, `subscription_tier`, `days_since_install_bkt`. Register all 25 properties as user-scoped custom dimensions in GA4 Admin -> Custom definitions.

---

## 3. Time Spent on Anything

All dwell durations use active foreground milliseconds (`lib/core/analytics/trackers/dwell_tracker.dart`) and pause automatically on app backgrounding.

| Question | Event & Metric Field | Breakdowns |
|---|---|---|
| Total time spent per session | `app_session_end.segment_duration_ms` (sum for totals); max `app_session_end.duration_ms` per `analytics_session_id` (median, p75) | `user_segment`, `is_premium` (join `app_session_start` on `analytics_session_id` for `launch_type` and `entry_source`) |
| Time spent on any screen, tab, or bottom sheet | `screen_dwell.duration_ms` | `screen_name`, `exit_action`, `next_screen_name` |
| Time spent per Library tab | `library_tab_viewed.previous_dwell_ms` (on tab switch) & `library_tab_dwell.duration_ms` (on background/dispose) | `previous_tab` / `tab` (`favourites`, `folders`, `downloads`, `history`), `exit_reason` |
| Time spent in Creator Upload / Edit / Desktop Upload | `edit_wall_action.duration_ms`, `upload_flow_exited.duration_ms`, `desktop_upload_submitted.duration_ms`, `desktop_upload_action.duration_ms` | `outcome`, `stage`, `is_batch`, `replace` |
| Time spent in Creator Stats & Public Profiles | `creator_stats_action.duration_ms` (`action=dwell`), `profile_interaction.duration_ms` (`action=dwell`) | `surface` (`overview`/`wall`), `is_own_profile` |
| Time spent in Tips / Unlocks / Gift / Comments / Folders / Share-In / Guides | `tip_sent.duration_ms`, `tip_sheet_action.duration_ms`, `creator_wall_unlocked.duration_ms`, `creator_wall_unlock_action.duration_ms`, `gift_pass_action.duration_ms`, `folder_sheet_action.duration_ms`, `share_action.duration_ms`, `ios_shortcuts_action.duration_ms`, `ios_widget_action.duration_ms` | `action`, `outcome`, `is_short`, `source` |
| Time spent reading feature hints before dismiss | `hint_dismissed.dwell_ms` | `hint_id`, `method` (`got_it` vs `tap_outside`) |
| Time from a hint to the first use of its feature (wall clock, not reading time) | `hint_feature_used.seconds_since_shown` | `hint_id` |

- **Mixpanel:** Insights -> Aggregate Property -> Median / Average / Sum of `duration_ms` (divide by `1000` for seconds or `60000` for minutes in a formula).
- **Live photos:** `live_photo_export_cancelled` with `stage = sheet_closed` means the user left. The photo can still be saved when the close lands during the last step.
- **Totals:** Some actions report the time so far and the visit goes on: `edit_wall_action` with `action = discard_cancelled`, `upload_flow_interaction` with `action = exit_cancelled`, `gift_pass_action` with `action = buy_coins`, and `creator_wall_unlocked` with `outcome` `insufficient`, `priceChanged` or `exception`. Sum only the actions that end a visit, or the same time counts twice.
- **GA4:** Register `duration_ms`, `previous_dwell_ms`, and `dwell_ms` as custom metrics (unit: milliseconds) in GA4 Admin -> Custom definitions.

---

## 4. Core Product Funnels

Build these in **Mixpanel Funnels** and **GA4 Funnel Exploration** (filter by `install_cohort_week` or `user_segment` to spot regressions):

### A. Activation & Onboarding
1. `app_session_start` (`session_number = 1`)
2. `onboarding_started`
3. `onboarding_step_completed` (break down by `step`)
4. First wallpaper value: `set_wall` (`result = success`) OR `download_wallpaper`

### B. Discovery & Search
1. `screen_dwell` / tab entry on Home or Search
2. `search_submitted` (or `folder_discover_opened`, `creators_directory_action` with `action = page_opened`)
3. `wallpaper_impression` / wallpaper detail opened
4. `set_wall` (`result = success`) or `wall_saved_to_folder`

### C. Wallpaper Value & Social Loop
1. Wallpaper opened -> `fav_status_changed` (`is_favourite = 1`) or `wall_saved_to_folder`
2. `set_wall` (`result = success`) or `download_wallpaper`
3. Social amplification: `comments_sheet_opened` -> `comment_posted`, `follow_result` (`action = follow, result = success`, broken down by `source`: `public_profile`, `creator_directory`, `similar_creators`, `user_search`), `folder_shared`, `invite_share_result` (`channel = share_sheet | copy_link`)

### D. Paywall, Monetization & Creator Economy
1. `paywall_impression` (break down by `source`, `placement`)
2. `paywall_result` (`result = purchased | restored | cancelled | error`)
3. `purchase_verified` / `subscription_conversion`
4. Creator economy:
   - Tips: `tip_sheet_opened` -> `tip_sheet_action` (`amount_selected`) -> `tip_sent` vs `tip_failed` vs `tip_sheet_action` (`dismissed`, `buy_coins`, `earn_coins`)
   - Paid walls: `creator_wall_unlock_action` (`button_tapped`) -> `creator_wall_unlock_viewed` -> `creator_wall_unlocked` (`outcome = unlocked` vs `insufficient`/`priceChanged`/`exception`)

### E. AI Studio
1. AI Studio entry -> style/mode picked
2. `ai_generate_started` -> generation result
3. Apply/save (`set_wall` / `download_wallpaper`)

### F. Daily Gamification Loop
1. `daily_moment_shown`
2. `daily_moment_step_done` (`step = streak | chest | spin`)
3. Retention check: next-day `app_session_start` (`days_since_last_session = 1`)

### G. Creator Upload & Resubmission
1. `edit_wall_action` (`action = opened`) -> `edit_wall_action` (`action = saved`)
2. `upload_flow_started` (break down by `entry_mode`: `fresh`, `resumed_draft`, `batch`, `live`, `challenge`, `variant`, `resubmission`)
3. `upload_stage` (`ready` -> `uploading` -> `saving` -> `submitted`)
4. `upload_wallpaper` + `upload_metadata_submitted` (+ `upload_batch_completed` for batches)
5. Desktop companion: `desktop_upload_started` -> `desktop_upload_action` (`opened`) -> `desktop_upload_submitted`

---

## 5. Churn & Drop-Off Diagnostics

Use these queries to find exactly where and why users leave:

| Diagnostic Question | Events & Filters | What to Look For |
|---|---|---|
| **Bounce rate & shallow exits** | `app_session_end` (`is_bounce = 1`) grouped by `exit_screen`, `user_segment` (join `app_session_start` on `analytics_session_id` for `entry_source`) | Spikes in bounce rate after a release or from specific deep links/pushes |
| **Dormancy & resurrection** | `app_session_start` histogram of `days_since_last_session` | Drop-off cliffs at D1, D3, D7, D14; `user_segment = resurrected` return triggers |
| **Exit screens** | `app_session_end.exit_screen` and `screen_dwell` (`exit_action = background`) | Non-terminal screens (paywall, upload, search, error) appearing as top exits |
| **Subscription cancellation intent** | `settings_maintenance_result` (`action = manage_subscription`) & `settings_auth_action_result` (`action = logout_tapped \| drawer_logout_tapped`) | Rising `manage_subscription` taps among `is_premium = 1` cohorts |
| **Account deletion funnel** | Account deletion events from Settings (start -> confirm -> outcome) | Correlation with `is_premium`, `days_since_install_bkt`, and recent `app_error` |
| **Coin shortfalls & dead-ends** | `tip_sheet_action` (`dismissed`, `is_short = 1`), `creator_wall_unlock_action` (`dismissed`, `is_short = 1`), `gift_pass_action` (`dismissed`, `is_short = 1`) | Share of shortfall users who tap `buy_coins` / `earn_coins` vs abandon |
| **Automation & retention feature churn** | `ios_shortcuts_action` (`action = rotation_stopped`), `ios_widget_action` (`action = card_dismissed`), `settings_toggle_changed` (`setting = show_tips \| following_row \| haptics \| shake_to_report`, `value = 0`), `creators_directory_action` (`action = opt_out_changed`, `value = 1`) | High opt-out rates signaling annoying prompts or broken automation |
| **Push notification opt-outs** | `notification_preference_changed` (`value = 0`) broken down by `preference` (`wotd`, `drops`, `followers`, `posts`, `folders`, `topics`, `recommendations`, `streak_reminders`) + `notification_inbox_action` (`permission_banner_shown`, `permission_result` with `value = 0`) | Which push channel drives opt-outs (especially WOTD and Drops) |
| **Creator upload abandonment & failures** | `upload_flow_exited` (`outcome = keep_draft \| discard \| skipped \| left` by `stage`), `upload_failed` (by `reason` and `live_error_code`), `desktop_upload_action` (`pick_failed`, `submit_failed`, `exited`), `resubmit_wall_action` (`load_failed`) | Failures concentrated in oversize, live video validation, or aspect ratio checks |
| **Safety & moderation friction** | `comment_reported` (fires only on confirmed report submission), `comment_refused` (by `reason`), `user_block_action` (`action = block \| blocked_profile_viewed`, by `source` and `sync_status`), `folder_reported` | Harassment spikes or over-aggressive comment filters |
| **Errors & offline degradation** | `app_error`, `wall_open_failed`, `field_jank`, `resume_stall`, `share_action` (`action = failed` by `failure_reason`), `quick_tile_action` (`load_failed`, `save_failed`) | Network/cache/storage failure hotspots by platform and app version |

---

## 6. Revenue Reporting & RevenueCat Integrations

Client-side checkout events (`purchase_verified`, `subscription_conversion`) capture user intent and funnel attribution, **not** authoritative accounting revenue:
- `purchase_verified` includes restores (`restored = 1` is not a new sale).
- `subscription_conversion.price_type = catalog` reflects storefront catalog price, not net charged revenue after trials, intro offers, taxes, renewals, or refunds.

### Required Dashboard Setup (Zero App Code / Deploy Required)
Configure RevenueCat's native server-side integrations so renewals, billing issues, cancellations, expirations, and refunds flow directly into Mixpanel and GA4 even when the app is closed or uninstalled:

1. **RevenueCat -> Mixpanel Integration**
   - In the RevenueCat project dashboard -> **Integrations -> Mixpanel**:
     - Paste the production Mixpanel project token.
     - Ensure RevenueCat `app_user_id` matches the Firebase UID passed to `AnalyticsIdentitySync` (`lib/core/analytics/analytics_identity_sync.dart`).
     - Enable lifecycle events: Initial Purchase, Renewal, Cancellation, Uncancellation, Billing Issue, Trial Started, Trial Converted, Expiration, and Product Change.
     - Verify with a sandbox purchase, renewal, and refund in RevenueCat Event History and Mixpanel Live View.
2. **RevenueCat -> Firebase / Google Analytics 4 Integration**
   - In RevenueCat -> **Integrations -> Firebase / Google Analytics**:
     - Link the Firebase project and configure GA4 Measurement Protocol API secret + Measurement ID (or Firebase App ID for iOS/Android).
     - Map server-side `rc_renewal_event`, `rc_cancellation_event`, `rc_trial_converted_event`, and `rc_refund_event` into GA4 key events.
3. **Deduplication Policy**
   - Use RevenueCat server events as the single source of truth for MRR, renewal retention, and net revenue.
   - Use client `paywall_impression` -> `paywall_result` -> `purchase_verified` for in-app funnel conversion by `placement` and `source`.
   - Do not enable a custom webhook importer alongside RevenueCat's native integration without deduplicating on transaction ID.

---

## 7. Marketing Site Analytics (`web/components/analytics.tsx`)

- **Privacy-first & cookie-free:** Uses Mixpanel's `ip=0` endpoint with `credentials: "omit"` and an ephemeral per-tab `sessionStorage` ID. Respects Do Not Track (`navigator.doNotTrack === "1"`) and Global Privacy Control (`navigator.globalPrivacyControl === true`). The code adds no account IDs, emails, referrers, or arbitrary query strings. Campaign tags are checked only for characters and length, so never put an account ID or other personal identifier in a `utm_*` value.
- **Build configuration:** Only active when the static export is built with `NEXT_PUBLIC_MIXPANEL_TOKEN`.
- **Live events tracked** (matching the published website notice in `web/app/privacy/page.tsx`):
  - `web_landing_viewed`: page view carrying allowlisted `path`, `entry_path`, and `utm_*` campaign tags (`utm_source`, `utm_medium`, `utm_campaign`, `utm_content`, `utm_term`).
  - `web_store_clicked`: Google Play or App Store link click (`store = google_play | app_store`).
  - `web_download_clicked`: click on an internal `/download` link.
  - `web_apk_clicked`: APK button click (`target = apk_file | releases_page`, plus `apk_version` for direct APK downloads).
  - `web_qr_viewed`: download QR code shown (`store = download_page`).
  - `web_wallpaper_downloaded`: server-side wallpaper download count emitted by the links Worker with the wallpaper ID and file (nothing from the browser).
- **Privacy policy guardrail:** Expanding web tracking (for example, engagement/scroll timing, referrer domains, or extra CTAs) requires an approved privacy policy update in `web/app/privacy/page.tsx` first.
- Additional landing page notes: [search-landing-pages.md](../web/docs/search-landing-pages.md#analytics).
