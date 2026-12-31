# Lock Screen Composer

## Decisions

- One quiet status pill in `lib/features/lock_screen_composer/views/lock_screen_composer_pill.dart` combines clock readability, iOS Depth Effect readiness, and Spatial clock clearance. It never blocks Set or Save.
- Remote Config flag `lock_screen_composer_enabled` defaults to `false` in `lib/features/lock_screen_composer/data/lock_screen_composer_flag.dart`. Shipped behavior stays unchanged until the flag turns on.
- `functions/src/wallSpatial.ts` computes `spatial.clockProfile` directly from the in-memory depth map buffer before R2 upload. This adds zero extra fal inference cost and keeps `tier`, `map`, and `v` backward compatible.
- `ClockZoneEvaluator` in `lib/features/lock_screen_composer/domain/clock_zone_evaluator.dart` reuses the decompiled iOS Depth Effect bounds (`T_AUTO` about `0.041`, `T_MENU` about `0.281`) and runs on the local readability buffer and downsampled depth grid.
- `AutoFrameSolver` in `lib/features/lock_screen_composer/domain/auto_frame_solver.dart` is deterministic and caps zoom at `1.18x` to keep 4K detail sharp. It leaves AMOLED dark walls and bright minimalist walls without a forced dark scrim.
- `shaders/spatial_tilt.frag` adds four optional scrim uniforms (`uScrimStrength`, `uScrimHeight`, `uScrimDepthMask`, `uFgThreshold`) that default to `0.0`, so plain Spatial tilt previews stay unchanged.
- Android omits the iOS Depth status pill completely. Depth-aware top shade (`Behind subject`) is previewable by all users and uses Prism Pro on save or set, with a one-tap free standard top shade fallback.
- Composed framing and top shade export through `WallpaperPlacement` in `lib/features/wallpaper_position/domain/entities/wallpaper_placement.dart` and `lib/features/wallpaper_position/data/placement_renderer.dart` without modifying the original cached wallpaper.

## Deploy order

- Deploy Cloud Functions (`functions/src/wallSpatial.ts`) before enabling `lock_screen_composer_enabled` in Remote Config.
- Older wallpaper documents without `spatial.clockProfile` still work. The client evaluates the cached R2 depth map locally when present and degrades cleanly to local readability when offline or when no depth map exists.

## Limits

- Local depth map evaluation runs on a downsampled grid (up to `216` px on the long side). Very thin subject edges can differ from Apple's on-device segmenter.
- iOS prevents apps from writing the Lock Screen directly. On iOS, the user saves the composed copy to Photos and keeps default framing for Depth Effect.
- When `lock_screen_composer_enabled` is `false`, `ClockOverlay` keeps the standalone Readability chip and does not start `LockScreenComposerBloc`.

## Manual test

- Enable `lock_screen_composer_enabled` in Remote Config (or via test override).
- Open a wallpaper with a bright or near-plane foreground behind the clock. Confirm the quiet pill appears without disabling Set or Save.
- Tap the pill to apply Auto-Frame, test `Top shade`, `Behind subject`, `3D tilt`, press-and-hold comparison, and `Reset`.
- Verify AMOLED dark mode with a custom accent shows pure black surfaces and accent-tinted selection states.
- Verify Android hides the iOS Depth status pill and keeps Undo after Set working cleanly.
