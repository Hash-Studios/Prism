# Fits your Home Screen

Fits your Home Screen ranks walls by how well they fit the layout of the Home Screen of the user. The user adds one screenshot of the Home Screen. Prism finds the icon and widget cells in the screenshot and draws them as a grid. The user taps squares to fix the grid, then taps Save. Prism stores the grid on the phone, scores each wall, and uses the score to sort the feed and search results. The feature is behind the Remote Config flag `home_screen_fit_enabled`, which is off by default.

## Privacy

- The screenshot never leaves the phone. Prism does not upload it, log it, or send it to Sentry or to analytics.
- Prism stores only the grid. The grid is a short string, for example `iosPhone:iiiiiiiiiiiieeeeeeeeeeee`. The string is saved in the local settings box with the key `home_fit_mask`.
- "Forget my Home Screen" deletes the stored grid.
- The screenshot stays in memory for the current app session only. Prism uses it for the My icons preview.
- A failed read logs only the error type.
- On Android and iOS the picker gives Prism a temporary copy of the screenshot. Prism deletes that copy right after it reads the bytes.
- A thumbnail fetch for the score sends only the wall URL. It uses the same image cache as the grid, so it adds no second download.
- The test file `test/features/home_fit/home_fit_widgets_test.dart` blocks all `HttpClient` creation. It makes sure that no log record, toast or analytics value holds the image bytes. It also scans `lib/features/home_fit` for network, upload and crash-report imports.
- The UI copy says: "Your screenshot stays on this phone. Prism keeps only a small grid of where your icons are, and never uploads it." The copy does not say that the grid stays on the phone, because an iOS device backup (for example, iCloud Backup) includes the local settings, so it includes the grid.
- The mask-saved analytics event sends only the layout name and the number of icon, widget and fixed cells. It does not send the grid or the screenshot.

## Layout mask

- The code is in `lib/features/home_fit/`. The layout logic is in `lib/features/home_fit/domain/home_fit.dart`. The grid is stored by `lib/features/home_fit/data/home_fit_store.dart`.
- A launcher is the app that draws the Home Screen. Each launcher has its own grid. The grid values are fractions of the screen.
- Grids:
  - `iosPhone`: 4 x 6.
  - `android4`: 4 x 6.
  - `android5`: 5 x 6. This is the Pixel Launcher grid.
  - `tablet`: 6 x 5. Prism uses it for any screenshot with a height divided by width under 1.65.
- The dock is fixed. Prism always counts it as covered.
- The iOS values come from an iPhone 18 Pro Simulator Home Screen on iOS 27. The Android values follow the Pixel Launcher.
- Icon detection: a cell is an icon when it has a color step on its left side and on its right side. The step is a thin band inside the icon square and a thin band outside it.
- Label detection: a cell also counts when a label sits under it. A label is bright pixels with a dark pixel 2 px to the left or right. Text strokes look like this.
- Only the sides count. A horizon or a gradient that crosses a row is not an icon.
- Widgets: Prism joins two neighbor cells when the gap between them has the fill of both cells. It uses union-find (a method that groups touching cells into blocks). A joined block is a widget when both of its sides have a sharp step to the wallpaper outside it.
- On Android, Prism tries two grids. It keeps the grid with the clearer split between covered and empty cells.
- Prism runs the analysis in a background isolate (a separate worker that runs beside the app). It uses a copy of the screenshot that is at most 720 px wide.
- What fails:
  - Custom launchers, with other grids or icon packs.
  - iPad. The tablet grid is approximate. iPadOS has a wider dock and side widgets.
  - Very dark icons on a dark wallpaper with no label.
  - Tinted or clear iOS icons that match the wallpaper.
  - Large icon mode.
  - Two widgets that touch each other. The preview reads them as one block.
- Fallback for all cases: the user taps a square to cycle it through empty, icon and widget. The user fixes the grid before Save.

## Wall map

A wall map is a 12 x 24 grid for each wall. It holds three measures:

- Busyness: the share of sharp edges, counted above the readability edge threshold.
- Brightness: the mean luma. Luma is the brightness of a pixel.
- Low-contrast share: the share of pixels where white label text is below the 3:1 bar.

Prism makes the map on the phone, on demand. It reads the wall thumbnail from the grid image cache. When the thumbnail is not in the cache, Prism fetches it into that cache. It renders the thumbnail at 72 px wide and at the screen aspect ratio, with the readability render path. Prism keeps 400 walls in memory. It uses an LRU cache. LRU means least recently used. The entry that was used longest ago leaves first. A thumbnail that fails gets no score, and the next page tries it again. Ranking waits 1.5 seconds at most for one page. A wall without a score after that keeps its place at the end of the list.

The cost of each choice:

- Chosen: on device. It costs one small decode for each wall. A decode reads an image file into pixels. It works for Wallhaven and Pexels walls too.
- Not chosen: a backfill onto the wall document. It skips the decode. It costs one Firestore write for each wall. It needs a deploy. It covers Prism walls only.

## Fit score

The score runs from 0 to 100. It uses this formula:

```
score = 100 x (0.45 x calm + 0.25 x labels + 0.30 x placement)
```

- calm: 1 minus the mean busyness under the icons, the widgets and the dock.
- labels: 1 minus the mean low-contrast share in the label band under each icon. The label band uses the 3:1 bar for white text.
- placement: 0.5 plus the share of the interest of the wall in empty cells, minus the share of the screen that empty cells take. Interest equals 0.6 x busyness plus 0.4 x brightness. A flat wall, or a page with no empty cell, gets 0.5.

Ranking:

- The feed orders each newly loaded page by fit. Earlier pages keep their place, so the grid does not jump.
- Search orders the first page and each next page by fit.
- Equal scores keep the original order.

## Where it shows

Each place below stays hidden while the flag is off.

- Tune sheet: a switch named "Fits my Home Screen" for the feed sort. A row named "Set up / Change your Home Screen" opens the grid sheet. If the user turns the switch on and no grid is saved, the sheet opens first.
- Search filter sheet: a sort chip named "Fits my Home Screen". The chip shows only when a grid is saved. A search link never carries this sort. `parseSearchLink` treats `sort=homeFit` as not valid, because the grid stays on the phone.
- Detail page: a badge that reads "82% fit" appears under the AI tag. The badge has a tooltip.
- Set preview: the clock overlay in Home mode shows a chip named "My icons" next to the icon style chips. The chip draws the icons of the user over the wall. Prism cuts the icons out of the screenshot by the grid. Labels keep only their light text. Widgets and the dock draw as soft glass shapes. In a new app session the screenshot is gone, so the icons also draw as glass shapes.

## Remote Config

The flag is `home_screen_fit_enabled`. Its default value is false.

With the flag off, Prism does not show:

- the Tune rows,
- the search chip,
- the badge,
- the My icons chip.

Prism also keeps the ranking unchanged. `HomeFit.mask()` returns null when the flag is off. Every entry point checks the flag. Startup can finish before the Remote Config fetch does. When that fetch later turns the flag on or off and a Home Screen is saved, `HomeFit.notifyOnActivation` bumps `personalizedFeedSettingsRevision`, so an open feed, search, detail badge and preview update. Without a saved Home Screen the flag changes nothing on screen, so the feed does not reload.

## Analytics

The events are in `lib/core/analytics/schema/analytics_events.yaml`.

- `home_fit_mask_saved` has the fields `layout`, `icon_cells`, `widget_cells` and `fixed_cells`.
- `home_fit_sort_changed` has the fields `surface` (feed or search) and `enabled`.
- `home_fit_icons_preview_toggled` has the field `enabled`.
- `home_fit_badge_shown` has the field `score_bucket`, with the values 0, 20, 40, 60, 80 and 100.

## Decisions

- The screenshot stays on the phone, and Prism never uploads it.
- Prism stores the grid on the phone and never uploads it. An iOS device backup can include it. A search link cannot carry the sort, because the grid is local to the phone.
- The wall map is made on the phone. It works for Wallhaven and Pexels walls too. A backfill would cost one Firestore write for each wall, needs a deploy, and covers Prism walls only.
- Detection can fail, so the user can fix the grid by taps before Save.
- The dock always counts as covered.
- On Android, Prism tries two grids and keeps the clearer one.
- Earlier pages keep their place in the feed, so the grid does not jump.
- Equal scores keep the original order.
- The My icons chip draws glass shapes when the screenshot is gone, because the screenshot lasts only for the app session.

## Limits

- The feature is partial. Icon detection works only for the grids listed under Layout mask. See that section for what fails.
- The user can fix the grid by taps. Prism does not fix it alone in the failing cases.
- The grid exists only on the phone where the user saved it. Another phone needs its own grid.
- The My icons chip draws glass shapes in a new app session, because the screenshot is gone.
- Two widgets that touch each other read as one block in the preview.
- The whole feature stays behind the flag `home_screen_fit_enabled`.

## Not built yet

Step 4 of the plan is "Generate around my icons" in the AI wallpaper feature. It is not built.

The AI generation request goes to the prismwalls.com Worker. The request uses fixed fields, such as `prompt`, `stylePreset`, `qualityTier` and `targetSize`. Sending the mask as a hint that marks the areas to leave clear needs a new server field. This step waits for an owner decision.

## Device proof

- iOS Simulator, 2026-12-14, iPhone 18 Pro (iOS 27.0), debug build, Doppler dev, guest. The flag was turned on with a local, uncommitted `HomeFit.debugOverride = true`. Remote Config was not changed.
- With the flag off, the Tune sheet, the search sort chips, the detail page and the preview show nothing new.
- With the flag on: the sheet read a Simulator Home Screen screenshot from Photos. It found the two 2 x 2 widgets, the 8 icons and the 2 empty rows. One cell was changed by hand, then saved.
- The feed sort and the search sort put walls with a calm top first. The detail page showed "82% fit". "My icons" drew the real icons and labels over the wall.
- Screenshots and the clip are on the `qa/screenshots` branch in `home-fit-2026-12-14/`.
- Android is not verified.
