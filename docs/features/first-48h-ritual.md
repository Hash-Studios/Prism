# First-48-Hours Screen Ritual

## Decisions

- Remote Config key `ritual_48h_enabled` gates the entire feature (`lib/features/first_48h_ritual/first_48h_ritual_config.dart`). It defaults to `false` in debug and release builds so existing onboarding and post-set flows stay unchanged until the flag turns on.
- Tuning flags live in the same config class: `ritual_quiz_rounds` (default `3`), `ritual_setup_hook_mode` (default `platform_default`), `ritual_teaser_min_lead_hours` (default `6`), `ritual_drop_local_hour` (default `9`), and `ritual_day2_backup_prompt` (default `true`).
- The client persists state locally in `First48hRitualStore` (`lib/features/first_48h_ritual/data/first_48h_ritual_store.dart`) under `PersistenceKeys.first48hRitualState`. `First48hRitualCubit` (`lib/features/first_48h_ritual/biz/first_48h_ritual_cubit.dart`) owns the ordered stages: `notStarted`, `quizInProgress`, `firstPreviewReady`, `firstSaveCompleted`, `setupHookOffered`, `teaserShown`, `day1Unlocked`, `day1Claimed`, `day2Unlocked`, and `ritualComplete`.
- `RitualSchedule.computeNextDropUnlockLocal` (`lib/features/first_48h_ritual/domain/ritual_schedule.dart`) schedules each morning drop for 9:00 AM local time and enforces a 6-hour minimum lead time. An install at 8:30 AM local time targets the next morning at 9:00 AM so the teaser never expires during the first session.
- If a user misses Day 1 and returns on Day 2 or later, `First48hRitualCubit.refreshSchedule` marks `missedDay1Recovered` and unlocks the pending drop immediately without streak guilt copy.
- If no wallpaper is available when a drop is scheduled, `refreshSchedule` tries again every minute and on resume, and keeps the unlock time that was stored with the save or claim. No drop is ever the wallpaper from the first save or the Day 1 drop. A retried drop is dropped when the flag turns off or the ritual resets while it loads.
- If the server refuses a claim because the wallpaper is locked or paid, the reveal shows another free wallpaper for the same day, and the user taps again to claim it. A lost connection, a server error or no free save left keeps the drop (`FirstWallpaperResult.wallNotFree` in `lib/features/onboarding_v2/src/services/first_wallpaper_service.dart`).
- A claim counts as soon as the wallpaper is saved, also when the phone cannot store the ritual state. `refreshSchedule` then stores the state again, so a later restart does not offer the claimed drop a second time. If the app stops before the phone can store it, the drop shows again.
- Right after the first wallpaper save in `OnboardingV2Shell` (`lib/features/onboarding_v2/src/views/onboarding_v2_shell.dart`), `First48hRitualCoordinator` (`lib/features/first_48h_ritual/views/first_48h_ritual_coordinator.dart`) shows one platform-native setup card followed by the blurred Tomorrow's 9 AM Drop teaser. The ritual takes the place of the onboarding paywall, and onboarding goes on to the next step also when the ritual fails.
- `RitualSetupHookSelector` chooses one primary hook per platform:
  - Android: 1-tap Wall of the Day widget pin via `AndroidWidgetPinChannel` (`AppWidgetManager.requestPinAppWidget` in `android/app/src/main/kotlin/com/hash/prism/PrismSystemChannels.kt`), falling back to Match Accent when the launcher does not support programmatic pinning. A quiet secondary link switches to Auto-rotate.
  - iOS: Wall of the Day Lock and Home Screen widget guide (`WidgetGuideSheet`), or Apple Shortcuts (`IosShortcutsGuideScreen`) when the user picks light and dark contrast or taps the secondary link.
- Notification permission is requested only when the user taps `Remind me at 9:00 AM` on `RitualTeaserCard` (`lib/features/first_48h_ritual/views/ritual_teaser_card.dart`). Neutral exits (`Not now`, `I'll check back`, `Stay anonymous`) never re-prompt on Day 0.
- `AdConsent` (`lib/features/ads/data/ad_consent.dart`) suppresses iOS App Tracking Transparency (ATT) requests while `First48hRitualCubit.shouldSuppressAtt` is true (Days 0 to 2, up to 72 hours from ritual start).
- Glint mascot rules from `.impeccable.md` apply across every ritual surface: at most one 56px `Glint` on `RitualSetupCard` and `RitualDay2BackupCard` beside plain text, and zero `Glint` marks on `RitualTeaserCard`, `RitualRevealCard`, or the unlocked Home banner. `RitualRevealCard` disables blur animation when Reduce Motion (`MediaQuery.disableAnimations`) is enabled.
- All saves and coin entitlements stay server-owned. Claiming a Day-1 or Day-2 reveal calls `FirstWallpaperService.performAction`, which uses the existing server-owned welcome saves and daily free standard save (`CoinsService.freeSavesLeft`) with no client-side bypass.

## A/B Rollout

1. Ship client code with `ritual_48h_enabled = false`.
2. Turn on `ritual_48h_enabled = true` for a 10% new-install canary and check Day-0 first-save rate, crash-free sessions, and push opt-in rate.
3. Expand to a 50/50 split per OS (iOS and Android) until Day-1, Day-4, and Day-7 cohorts reach target power (~2,200 installs per arm per platform).

## Limits

- The client prepares drop candidates from existing personalized category feeds, Wall of the Day, and `BundledWallpapers` (`lib/features/first_48h_ritual/data/ritual_drop_candidate_provider.dart`). No new Cloud Function is required to merge or ship this client feature.
- Optional future backend work: add server callables `prepareTomorrowDrop` (returning a server-blurred thumbnail and palette before unlock) and `claimDailyDrop`, plus a timezone-aware 9:00 AM FCM push dispatcher and Day-1 8:00 PM fallback suppression in `functions/`. Deploy those Cloud Functions before switching the client to call them.
- Sign-out resets the ritual (`lib/auth/google_auth.dart`), so the next account on the phone starts its own. Account deletion clears local ritual state through `LocalAccountDataCleaner` (`lib/core/account/local_account_data_cleaner.dart`). Anonymous-to-signed-in server state merge waits for the optional backend endpoint.
