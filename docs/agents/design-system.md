# Prism design system

`.impeccable.md` holds the product and brand intent. This file holds the taste rules. The style is Material 3 Expressive in Prism's own colours. Read the code for the API.

| Part | Where |
|---|---|
| Tokens, the one source you edit | `design/tokens.json`, then `python3 design/build.py` |
| Fonts and icons | `design/icons.txt`, then `uv run --with fonttools python3 design/build_fonts.py` |
| Base components, theme parts, motion | `packages/prism_design` |
| Components that need the app (page, sheet, avatar, wall grid, Glint) | `lib/core/widgets/prism/` |
| Themes | `lib/theme/theme.dart`, `lib/theme/prism_theme_options.dart` |
| Lint rules and their baseline | `packages/prism_lint` |
| Page to see and tweak the system | `design/playground/prism-design-system.html` |

```dart
import 'package:Prism/core/widgets/prism/prism_ui.dart';
```

`make design-lint` holds the banned widgets, raw colours, text styles, corners, curves, icons and the IconButton tooltip rule. Its baseline only shrinks: after you fix a file, run `make design-lint-baseline`. This file does not repeat the rules. Never edit a `.g.dart` file.

## The look

Prism is a gallery. The wallpaper is the hero.

- One page background (`colorScheme.surface`). Content sits on it directly.
- Cards are filled and have no border. They are for grouped controls and facts, not for every block. Never put a card in a card.
- Lists are split tiles (`PrismGroup`): card corners outside, tight corners between.
- One accent-filled action per screen. Everything else is neutral or the soft accent.
- The soft accent (`primaryContainer`) means "selected": tabs, chips, segments, the open tab of the bottom bar.
- Titles are large and left-aligned.
- Glint carries the emotion: empty, error, loading and success moments. Never on a grid or a preview.
- Motion is a short spring. It confirms a tap or shows where something came from.

## Colour

Use `Theme.of(context).colorScheme` roles, so every theme variant and the user accent apply.

- `cs.primary` is the accent. `cs.error` is a real red and is for destructive actions and errors only. Older code used it as the accent: replace those uses with `cs.primary`.
- Secondary text is `onSurfaceVariant`. Hairlines and neutral control fills are `onSurface` at low alpha. Secondary and disabled icons and text never go below 0.5 alpha.
- Status colours (success, warning) are not the accent. Use them only for status, with an icon or a label next to them.
- On top of a wallpaper (detail screen, tiles, carousels) the theme does not apply. Use white text and icons on a black scrim or a bottom gradient. `PrismIconButton(onImage: true)` does this. Header buttons over a cover that can be light or dark (profiles, collections) use `PrismIconButton(glass: true)`.

## Type

Use `PrismTextStyles`, not `textTheme` roles or raw `TextStyle(`.

- The font is Google Sans Flex, rounded, from `w400` to `w800`. Fraunces is for the "prism" wordmark only.
- `display` is one hero line per screen at most. `eyebrow` at most once per screen, in sentence case. `numeral` is for big numbers (coins, streak, counts).
- Text on a wallpaper: copy the style and set the colour white.
- No text under 12 points. Tags, helper text and tooltips are 12 to 13.

## Space and radius

- Use the `PrismSpace` and `PrismRadius` tokens, not literals. Wallpaper grids use the page margin, so every screen has one left edge. The gap between groups is at least twice the gap inside a group.
- A tab page ends with `PrismSpace.bottomBarClearance` so the last item clears the bottom bar.
- The floating bottom row is solid and lets taps through its fade. It shows icons only: the name of a tab is its tooltip and screen reader label. The open tab has a filled icon. While the keyboard is up it fades out and stays at the bottom. It never rides up on the keyboard.
- A `PrismPage` bottom bar is only for a body taller than the screen. On a short page, put the action in the content flow, `PrismSpace.xl` below the content, so it does not float far from what it acts on.
- A nested surface takes the next radius step down.
- Tap targets are 44 points or more on iOS and 48 dp or more on Android. Use `prismTapTarget(context)`. Do not write 44 or 48. A fixed-height row that holds chips takes its height from it, or the chip pill shrinks.

## Components

- Pushed pages use `PrismPage`. Tab roots pass `showBack: false`. Use `PrismHeader` inside custom scroll layouts.
- `PrismCard` is for a group of related controls or facts. Settings lists and menus use `PrismGroup` with `PrismRow` or `PrismSwitchRow`.
- `PrismButton`: `primary` once per screen, then `tonal`, `ghost`, `danger`.
- `PrismChip` for filters and choices. `PrismSegmented` for two to four exclusive choices, as joined buttons. `PrismTabBar` for tabs that switch the content below.
- Every bottom sheet uses `showPrismSheet` with `PrismSheetBody`. Every confirm uses `showPrismConfirm`, and the confirm label names the action.
- Loading lists and cards use `PrismSkeleton`. Wallpaper grids use `PrismWallGrid`, `PrismWallTile` and `LoadingCards`. One spacing, margin and radius app-wide, shared with the home feed grid.
- Wallpaper tiles show no counts. Counts live on the detail screen. The heart sits on the image at the bottom-start corner, and a tap on it wins over the tile's hold menu.
- Empty, error, offline, loading and nothing-new states use `GlintState`. Pass `actionVariant: PrismButtonVariant.tonal` when the page already shows a primary action or a bottom bar.
- Success moments use `showGlintToast`. Short feedback uses `toasts.success` or `toasts.error`.
- Press feedback on custom tappable surfaces is `PressScale`. Buttons and chips have it built in.
- Pull to refresh is `PrismRefresh`, never `RefreshIndicator`. `PrismLoader` is the one loading mark.

Rules the guard does not hold yet:

- No full-screen `CircularProgressIndicator`. Use a skeleton that matches the content, or `GlintState(loading)` when the wait is long and the layout is unknown. A spinner is fine inside a button.
- Every list and grid has four states: loading, empty, error (with a retry action) and content.
- Tappable custom widgets need `Semantics(button: true, label: ...)`.
- Icons: `PrismIcons`, outlined. Use the `Filled` one only for a selected or switched-on state. JamIcons is for brand marks.

## Bottom sheets

- Defaults: the sheet opens at its content height and the user can drag it up to full height. Use `[fit]` for short sheets that must not grow (confirms). Add `medium` for a half-height stop.
- `PrismSheetBody` draws all chrome. A sheet with a `mood` shows its title as a headline under Glint.
- A body that is its own list or grid sets `childScrolls: true`. The scroll view scrolls first, and the sheet moves only when it is at its top.
- The sheet lifts itself above the keyboard. Do not add `viewInsets` padding. Sheets with a text field pass `dismissKeyboardOnDrag: true`.
- A sheet the user must answer passes `barrierDismissible: false, swipeDismissible: false` and `PrismSheetBody(showCloseButton: false, showHandle: false)`.
- Build `PrismSheetBody` only inside a `showPrismSheet` builder.

## Motion

- UI motion stays under 300 ms. Sheets open slower than they close (280 ms open, 240 ms close) and use their own timings, not the `PrismDurations.sheet` token.
- `PrismCurves.spring` for things that change place or shape, `enter` for things that arrive or leave, `move` for things that change place, `sheet` for sheets, `pop` for a small overshoot on a badge or a tick.
- `reverseCurve` and `AnimatedSwitcher.switchOutCurve` run from 1 to 0 without a flip. Use `PrismCurves.exitReverse` there, never `enter` or `exit`.
- Wrap every duration in `context.motion(...)` so reduce motion turns it off. Not enforced yet.
- Animate only transform and opacity. Do not animate size, padding or position in a list that is on screen. Never start from scale 0: start from 0.95 and fade. Not enforced yet.
- A staged entrance (a page hero, a sheet's content) may stagger its parts. Grid tiles, rows and anything the user sees many times a day do not animate in.
- Selection changes (tab indicator, chip, toggle) cross-fade or slide fast. They never jump. The page body behind a bottom-nav tab swaps at once: tabs switch too often for a fade.
- Grid to detail zooms with the grid stepping back behind the growing tile, and the detail's chrome lands last. On the detail, a swipe up past 18 % (or a fling) snaps to "More like this" with one spring from the release speed.
- The tile hold menu opens after a 300 ms hold, and a ring under the finger fills over the hold.
- One-time gesture hints (`GestureHintOverlay`, `GestureHints.markSeen`) teach hold and swipe up in place, on real content, and never show again once used.

## Glint

Moods and where each one fits (the widget is `Glint(mood:, size:)`):

| Moment | Mood | How |
|---|---|---|
| Empty list, idle | calm | `GlintState(kind: empty)` |
| Nothing new, caught up, night | sleepy | `GlintState(kind: nothingNew)` |
| Error, streak lost | sad | `GlintState(kind: error)` with a retry |
| Offline, streak at risk | worried | `GlintState(kind: offline)` |
| Long load, search | curious | `GlintState(kind: loading)` |
| Wallpaper set or saved, upload sent | happy | `showGlintToast` |
| Favourite added (first time in a session) | love | `showGlintToast(mood: love)` |
| New Wall of the Day, a notification | surprised | in the layout |
| Streak kept for today | proud | in the layout |
| Streak milestone, coins earned, purchase | celebrate | sheet with `PrismSheetBody(mood: celebrate)` |
| Sign-in prompt, onboarding hello | happy or curious | in the layout, 96 to 128 |

One Glint per screen, 48 points and up. Never on browse grids or wallpaper previews. The text next to Glint says what happened. Only celebrate is loud.

## Copy

Short and plain. A button names its action ("Set wallpaper", "Delete account"). An error says what went wrong and what to do. Sentence case everywhere. No "Oops", no exclamation marks on errors.
