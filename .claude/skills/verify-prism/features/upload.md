# Upload

Reach it: the `Upload` FAB, then the `Upload wallpaper` row. `/review` lists submissions (Settings row `Review status`). `/upload-wall`, `/edit-wall`, `/review` are signed-in guarded. Needs a signed-in human.

- NEVER submit a real upload without the human's go-ahead: it creates a real review item and may notify admins. Stop at `Ready to submit`, then Back and `Discard` so no draft stays.
- To pick a photo on iOS, add one first: `xcrun simctl addmedia <udid> <file>`.
- Android uses the system photo picker. Its label text differs by OS version: use `describe`.
- A tap on the `Upload wallpaper` row by its tree label once landed above the sheet and closed it (wrong frame). If the picker does not open, screenshot and tap the row by position.
- The `Edit wallpaper` sliders emptied the iOS accessibility tree before PR #746. On a build without that fix, relaunch before the next recipe. The photo picker itself does not empty the tree.
- Leaving mid-flow may save a draft (`Resume saved upload` next time). Free users have a weekly quota.
