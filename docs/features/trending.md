# Trending

## Decisions

- Prism wallpapers only. Wallhaven and Pexels walls do not appear, and the Wallhaven content filters do not apply.
- The list changes every 3 hours at most. A new action can take that long to show.
- A boost puts an approved wall at the front of `trending/current.wallIds` for 24 hours. Only the Trending list feeds the carousel, so a boosted wall not in that list does not show there. The For you grid skips a wall that the carousel shows.
- The offline copy saves an empty list too, so a list that went empty does not come back from the old copy. With no saved list at all, the load fails.
- The `viewTrending` quest event is reported by the Home screen each time the Trending tab becomes selected, not by the bloc. Opening Home alone reports nothing.

## Limits

- The tab shows the whole list, up to 100 walls, with no paging. Hidden, rejected or blocked walls leave gaps that the tab closes, so a list can be shorter.
- The home tab sends no `surface_content_loaded` event yet.
