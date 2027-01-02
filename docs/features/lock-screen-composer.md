# Lock Screen Composer

## Decisions

- One quiet status pill in `lib/features/lock_screen_composer/views/lock_screen_composer_pill.dart` combines clock readability, iOS Depth Effect readiness, and Spatial clock clearance. It never blocks Set or Save.
- Remote Config flag `lock_screen_composer_enabled` defaults to `false` in `lib/features/lock_screen_composer/data/lock_screen_composer_flag.dart`. Shipped behavior stays unchanged until the flag turns on.
- `functions/src/wallSpatial.ts` computes `spatial.clockProfile` directly from the in-memory depth map buffer before R2 upload. This adds zero extra fal inference cost and keeps `tier`, `map`, and `v` backward compatible.
- `ClockZoneEvaluator` in `lib/features/lock_screen_composer/domain/clock_zone_evaluator.dart` reuses the decompiled iOS Depth Effect bounds (`T_AUTO` about `0.041`, `T_MENU` about `0.281`) and runs on the local readability buffer and downsampled depth grid.
- `AutoFrameSolver` in `lib/features/lock_screen_composer/domain/auto_frame_solver.dart` is deterministic and caps zoom at `1.18x` to keep 4K detail sharp. It leaves AMOLED dark walls and bright minimalist walls without a forced dark scrim.
- The preview, the clock check and the export share one crop (`PlacementGeometry.filledRect`) and one shade (`paintComposerTopScrim` and `composerScrimFalloff`), so the file matches the preview. The shade is not in `shaders/spatial_tilt.frag`, because the tilt shader cannot draw the crop or the export.
- Android omits the iOS Depth status pill completely. Depth-aware top shade (`Behind subject`) is previewable by all users and uses Prism Pro on save or set, with a one-tap free standard top shade fallback.
- Composed framing and top shade export through `WallpaperPlacement` in `lib/features/wallpaper_position/domain/entities/wallpaper_placement.dart` and `lib/features/wallpaper_position/data/placement_renderer.dart` without modifying the original cached wallpaper. Set, the plain local file preview and Save to Photos all use it. `scrimSubject` carries the depth map, so Behind subject reaches the file.
- After Adjust or a readability fix, the composer works on that rendered picture. Behind subject, the server depth data and the 3D view are off there, because the depth map belongs to the uncropped wall. A reopened copy that Save cropped is treated the same way, by its file name (`isCroppedCopy`).
- If the composed picture cannot be rendered, Set stops and the screen stays open. It never sets the plain wall instead. After a declined price, the next Set asks again.
- Set uses the target of the tap, also when the user picks another one while the picture renders.

## Deploy order

- Deploy Cloud Functions (`functions/src/wallSpatial.ts`) before enabling `lock_screen_composer_enabled` in Remote Config.
- Older wallpaper documents without `spatial.clockProfile` still work. The client evaluates the cached R2 depth map locally when present and degrades cleanly to local readability when offline or when no depth map exists.

## Before the flag goes on

- Desktop category on iOS: Save stores the desktop wall, so composer edits from the phone preview are not in it. Hide the composer there, or save the composed phone picture.
- `lsc_commit_completed` is sent when Set or Save starts, so it also counts a cancelled or failed one. Send it after success, or rename it.

## Limits

- `spatial.clockProfile` describes one iPhone clock on the uncropped wall. The client uses it only there. Android and other crops wait for the depth map.
- A flat depth map has no subject, so Behind subject and 3D tilt stay hidden.
- Local depth map evaluation runs on a downsampled grid (up to `216` px on the long side). Very thin subject edges can differ from Apple's on-device segmenter.
- iOS prevents apps from writing the Lock Screen directly. On iOS, the user saves the composed copy to Photos and keeps default framing for Depth Effect.
- When `lock_screen_composer_enabled` is `false`, `ClockOverlay` keeps the standalone Readability chip and does not start `LockScreenComposerBloc`. The Set screen then has no 3D toggle.

## Manual test

- Enable `lock_screen_composer_enabled` in Remote Config (or via test override).
- Open a wallpaper with a bright or near-plane foreground behind the clock. Confirm the quiet pill appears without disabling Set or Save.
- Tap the pill to apply Auto-Frame, test `Top shade`, `Behind subject`, `3D tilt`, press-and-hold comparison, and `Reset`.
- Verify AMOLED dark mode with a custom accent shows pure black surfaces and accent-tinted selection states.
- Verify Android hides the iOS Depth status pill and keeps Undo after Set working cleanly.
