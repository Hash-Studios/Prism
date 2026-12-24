# Readability tips

## Decisions

- The tip is a quiet hint. It never blocks Set or Save. The wall stays the hero.
- It is not a feature hint. It does not use the hint budget, and **Show tips** does not turn it off. **Readability tips** in Settings (`readability.enabled`, device-wide) does.
- The analysis thresholds are constants in `readability.dart`. They were tuned on the test fixtures and a few real walls.
- A fix never changes the source wall. It always writes a new file.
- A set whose wall only a fix shaped tracks `set_wall` with `fit` = `readability_fix` and no `wallpaper_placement_applied`. A fix on top of a Position studio placement keeps the studio `fit` and its placement event.

## Limits

- The zones come from Prism's own lock and home previews. Launchers differ, so a zone is approximate. A launcher can put icons outside the icons zone.
- The analysis reads the wall at a small size (about 216 px high). Very fine detail can read as smooth.
- The system can change the clock colour after the set, so the result can differ from the preview.
- On iOS the fixed copy has the screen size, not the size of the original.
- On Android, Save keeps the original file. Only Set uses the fix.
- A debug build on an Android emulator can need more than 2 s for the analysis, so the chip does not show. Use a profile or release build to check the chip.

## Device proof

- Emulator, 2026-11-13, API 36, profile build, signed in: on a wall with a light top, **Lock screen** showed the clock chip. **Apply**, then **Set**, set the dimmed file as the lock screen wallpaper. The chip also showed in Spanish.
