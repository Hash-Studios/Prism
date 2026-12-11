# Wallpaper editor

## Decisions

- The editor never changes the Prism original. Each export is a new file.
- Edit uses the same server grant and price as Download for protected Prism originals (`resolveOriginalWithConsent`, `OriginalAccessAction.edit`). Edit has no grace downloads. A crop of a Pro wall needs the same Pro, pass or coins as Download.
- A crop alone costs no premium filter coins. Filters and adjustments still use the premium filter coin gate.
- Crop and placement are different. Crop changes the file (removes pixels) and applies to Download, Share and Set. Placement only decides how one **Set** fits the wall on this screen. Use crop for a file you keep or share, placement to frame a wall on your screen.
- With a crop, the output is the kept area at full resolution. Without a crop, the long side is capped at 4096 px (`maxExportLongSide`), or the screen long side if larger.
- The 30 s export timeout (`editExportTimeLimit`) does not cancel the render. Export actions stay disabled until the render settles. Late bytes are discarded.
- Share keeps its temporary file until the editor closes so the receiving app can read it late. Cleanup removes only files the editor created, never the source wallpaper.
- The crop lasts for one editor session.

## Limits

- Large sources and uncapped crop outputs can use substantial memory and may run out of memory.
- Position studio: the final look is not proven on a real device.
