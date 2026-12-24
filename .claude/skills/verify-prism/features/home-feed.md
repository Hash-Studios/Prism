# Home feed

Reach it: default dashboard tab (`/dashboard/home`). Browse needs no session. Personalization does.

- Under `SKIP_FIREBASE_INIT=true` the feed is empty. The carousel shows no Weekly Drop or Wall of the Day without backend data. Use Doppler dev secrets.
- Only the iOS build shows the `Spatial ready` and `Depth ready` moods.
- Tapping the already-selected feed tab opens `Tune your feed`. Close it without `Save` unless testing personalization.
- Do not pick `Show less like this` on a shared account.
- **Quick-actions menu** (hold a tile) closes on release, so `describe` never sees it. Record it: `agent-device record start`, hold a tile for 3 s, `record stop`, then pull frames with `ffmpeg -sseof -3 -i <clip> -vf fps=1,tile=3x1`. Assert four icons around the tile.
- Tap a tile by its `Wallpaper by <name>` label. On Android use `content-desc`, else `--x/--y` from `describe`.
