# Live wallpapers

## Android 16: a different live wall on each screen

### What Android 16 adds

- Android 16 (API 36) adds `WallpaperDescription` and `WallpaperInstance`, so one wallpaper service can show different content on Home and Lock. Also `WallpaperService.onCreateEngine(WallpaperDescription)`, `Engine.onApplyWallpaper(int which)` and `Engine.getWallpaperFlags()` (API 34).
- Source: https://developer.android.com/about/versions/16/features.
- The system flag `android.app.Flags.liveWallpaperContentHandling` turns the description API on. The public API 36 SDK ships it on. An OEM build can turn it off.

### What an app cannot do

- An app cannot set a live wallpaper on one screen by itself. `WallpaperManager.setWallpaperComponentWithDescription` and `setWallpaperComponentWithFlags` are not in the public SDK. In the Android 16 source they need the system permission `SET_WALLPAPER_COMPONENT`. Only the system picker holds it.
- So the user always confirms the screen in the system preview. Prism opens it with `ACTION_CHANGE_LIVE_WALLPAPER`.

### Which pickers support it

| Picker | Handles `ACTION_CHANGE_LIVE_WALLPAPER` | Calls `onApplyWallpaper` |
|---|---|---|
| AOSP Live Wallpaper Picker (`com.android.wallpaper.livepicker`), Android 16 | Yes | No. It calls `setWallpaperComponentWithFlags(component, which)`. |
| AOSP Wallpaper & style (`WallpaperPicker2`), Android 16 | No | Yes, for wallpapers picked inside it. |
| Pixel (Google builds) | Not verified | Not verified |
| Samsung One UI 8, other OEMs | Not verified. OEM pickers may offer only some screens. | Not verified |

- Sources: `LiveWallpaperPreview.java` in `platform/packages/wallpapers/LivePicker` and `WallpaperConnectionUtils.kt` in `platform/packages/apps/WallpaperPicker2` (branch `android16-release`, android.googlesource.com).
- The Android 16 emulator image (Pixel 9, API 36) uses the AOSP Live Wallpaper Picker. Its Set wallpaper button offers Home screen, Lock screen, and Home screen and lock screen.
- Because the stock picker never calls `onApplyWallpaper`, a description alone does not separate the screens. `async_wallpaper` 3.7.0 does two things:
  1. Each engine reads its screen with `getWallpaperFlags()` and its id with `WallpaperManager.getWallpaperId()`. Android issues a new id each time the user sets a screen. A new id means "just set", so the engine takes the content Prism staged. A known id means a restart, so it keeps that screen's content.
  2. A picker that does call `onApplyWallpaper` gets a `WallpaperDescription` with the shader, frame rate, texture folder and content tag.
- Verified on the API 36 emulator: a cool shader on Lock and a warm shader on Home show at the same time, and each stays after the other changes.
- On Android 15 (API 35) and lower, all engines share the last content Prism applied. The plugin reports `effectiveTarget: both`.

## Plugin and shader facts

- The shader contract follows the plugin validator (`ShaderProgramValidator.kt` in `async_wallpaper`): GLSL ES 1.00, only `for` loops with integer literal bounds, source at most 64 KiB, at most 4 textures, 32 uniform declarations, 128 static loop iterations.
- `texture2D(u_texture0, v_uv)` shows the image upright. Do not flip `v_uv.y`. Plugin versions before 3.5.0 showed it upside down.
- Starfield stays pure black for all themes.
- 3D: `u_texture1` is the depth map and must use the same crop as the photo, or the subject ghosts. `strength` and `drift` in the shader source carry `ponytail:` marks. Tune these first on a device.
- `supportsTilt` is false on iOS and on Android devices without a game rotation vector or accelerometer. Then the shader has no `u_tilt`.

## Limits

- Android opens its own preview. The user must tap Set wallpaper there.
- Once the system preview is open, Android owns the result. The plugin cannot detect a cancel (plugin 3.3.0 changelog).
- Flutter previews are static. The screen never shows the real shader or video motion before apply.
- Shader compile and link depend on the device driver. A device can fail with "This device could not start that style. Try another one."
- Without fragment `highp`, `u_time` is `mediump` and gets coarse after long runs. The shaders wrap it with `loopTime()`, but the plugin must also wrap `u_time` natively (plugin follow-up). The `mediump` grain and starfield hash have not run on a GLES2 device.
- No device run was done for the live wallpaper screen. Real playback, battery use and the system preview need a device.

## Creator live walls

### Decisions and gaps

- Old clients read the poster in `wallpaper_url` and show it as a still wall. The rules refuse `review == true` until the server verifies the video (`liveReviewOk`), so a live wall is public only when its video is proven.
- The creator makes the poster and the frames on the device. A creator can upload clean frames for a bad video. The admin must watch the clip before approval.
- The server checks the H.264 structure. It does not decode the video.
- Uploads that never become a wall stay in R2 while the account is active. The owner must decide a retention rule. Deleting the account removes them (`tombstoneUnreferencedLiveUploads` in `functions/src/wallLive.ts`).
- iOS users with an HEVC clip must export H.264 first. The app does not transcode.
- Live Photo export, **Make it live** and its chip are hidden for live walls, because Live Photo animates one still image and cannot use the creator's video.
- An Android phone that cannot play video wallpapers gets **Set still image** and a line under the button that says why. The Set screen repeats it.
- iOS cannot use a video as a wallpaper. The detail screen offers **Set poster as wallpaper** and **Save video**.

### Deploy order

Nothing is deployed for creator live walls. Each step needs owner approval.

1. Deploy the Firestore rules.
2. Run `make functions-env`. New functions get the R2 variables only from `functions/.env`.
3. Deploy these functions:
   - `githubPutFile` and `githubDeleteFile`. The memory of `githubPutFile` rises from 256 MiB to 512 MiB. Deploy it after the asia-south1 CPU quota PR.
   - `onWallSubmitted` and `onWallModerate`. `onWallSubmitted` now retries, and its memory rises to 512 MiB. Deploy it after the asia-south1 CPU quota PR.
   - `onOwnedWallWritten` and `onR2TombstoneCleanup`.
   - `releaseScheduledWalls`.
   - `planWeeklyDrop`, `sendDropPushes`, `setDropTitle`, `unlockDrop`.
   - `deleteAccount`.
   - `rejectWallForReview`, `undoWallRejection`, `submitWallResubmission`, `getWallResubmissionContext`.
   - The smart Folder functions: `createSmartFolder`, `updateSmartFolderRules`, `previewSmartFolder`, `onWallSmartFolders`, `onSmartFollowWritten`.
   - `onRejectedLiveWallDeleted`. It is new and runs in asia-south1. Deploy it only after the asia-south1 CPU quota PR.
4. Release the app.

Local QA harness: [tool/live_walls_qa/README.md](../../tool/live_walls_qa/README.md).
