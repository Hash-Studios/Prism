# Auto-rotate

## Decisions

- Auto-rotate and Day and night are Android only (auto-rotate) or Android plus iOS 16 or later through Shortcuts (Day and night). Both need Prism Pro or the 7-day coin pass (`autoRotateEntitled`).
- Prism has no active hours option. Plugin 3.3.0 `timeOfDay` sets one daily alarm at the start hour. It does not limit interval rotation to a window.
- "Only while charging" runs periodic work that needs a charging device. It changes wallpaper at most once per interval while charging.
- The bloc restarts rotation only when the source list differs from `autoRotate.appliedSources`. So lists need a stable order. History is sorted by URL, because its own order changes with each wallpaper Prism sets.
- Category, Wall of the Day and History playlists are snapshots. They refresh when the user opens the screen, not in the background.
- The plugin downloads every source at full size and caps the playlist at 100. Keep lists short (Category 40, Wall of the Day 30).
- A failed list load keeps the old source and the running rotation.
- When auto-rotate turns itself off, a toast says why once: a folder stop, a source with fewer than 2 wallpapers that can rotate, a failed change, a restart by the app that fails, or the end of Pro or the pass. The Auto-rotate screen shows its own error or note, so there is no toast for a start or a change that the user makes there, or for a failed restart while the screen is on top. A notice belongs to one account session (`noticeSession`): after an account switch it no longer shows. The reason is not stored: if the app closes before the toast, only the switched off state stays.
- The hold menu holds at most 6 actions, so Day and night is one action that opens a sheet. The Set screen "More" menu has no Day and night item.
- Day and night has no route path, so no deep link.
- Folder source: own private folders only. Followed public folders are not a source. A Prism original reaches the native rotation only if the user downloaded it. Only local files, Wallhaven and Pexels URLs go to native rotation.
- The battery tip card cannot open app settings. That needs a Pigeon method. It only copies the steps ("set battery use for Prism to Unrestricted").
- Only one mode runs at a time. A sheet asks before one mode turns off the other. The plugin enforces it too, and the Android schedule coordinator is shared between the repositories.
- A pair saved by another account loads as empty. A stored pass end keeps the mode on until passes load, only for the same account.

## Day and night

- iOS: Prism copies both walls offline, then writes a snapshot that the Shortcuts action `Get Prism Wallpaper` (source Day and night) reads. A protected Prism original has no public URL, so the user must download it first.
- iOS automations (the user builds 2, one per start time):
  1. Shortcuts, Automation, +, Time of Day, choose the time, Daily.
  2. iOS 17 or later: Run Immediately, Next, New Blank Automation. iOS 16 has no such step.
  3. Add "Get Prism Wallpaper" with Source Day and night. Add "Set Wallpaper Photo", pick the screens, turn off Show Preview.
  4. iOS 16: turn off Ask Before Running after adding the actions.
- With Sunrise or Sunset instead of a fixed time, set Time to Day for sunrise and Night for sunset. With Time set to Now, the action uses Prism's times.
- iOS sends no switch analytics event. Shortcuts sets the wallpaper and Prism does not see it.
- Android needs `async_wallpaper` 3.7.0 (daily schedule API). The plugin uses one inexact alarm, so the switch can be a few minutes late. It re-applies after reboot, clock change, time zone change or app update.
- Android `day_night_switched` is a reconciliation of the current slot, not a switch history. Missed intermediate switches and republished schedules send no event.
- The pass-end timer runs only while the app process is alive. Resume checks cover a pass that ended while stopped.

## Limits

- Two problems remain in the separate `async_wallpaper` plugin and need a plugin release: PERS-1 (apply on restart) and PERS-2 (rotation timer after a device reboot).
- Not run on a device for this page. Timer and charging need a device and time to confirm.
- Check an Android alarm: `adb shell dumpsys alarm | grep -A3 DailyScheduleAlarmReceiver`.
