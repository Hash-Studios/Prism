# Store art

This tool makes the App Store screenshots, the Play screenshots and the Play feature graphic from raw app captures and localized captions.

| File | What it is |
|---|---|
| `shots.json` | The sets (size, device) and the ordered shot list. Each shot has an id and a background (`hero` or `blur`). `bgCrop` picks the wallpaper area of the hero capture, per device, as `[x, y, width, height]` in capture pixels. Add `"sets": ["app-store-iphone", "app-store-ipad"]` to a shot to keep it off Play (for example widgets or Spatial Scenes). `feature.art` picks the crops for the feature graphic fan. |
| `captures/iphone/`, `captures/ipad/` | Raw captures, one `<shotId>.jpg` per shot. Play uses the iPhone captures. |
| `template.html`, `style.css` | One card layout for every set. |
| `render.mjs` | Renders the cards to PNG with Playwright. |

## Sets

| Set | Size | Source |
|---|---|---|
| `app-store-iphone` | 1320 x 2868 | iPhone captures, iPhone frame (APP_IPHONE_67) |
| `app-store-ipad` | 2064 x 2752 | iPad captures, iPad frame (APP_IPAD_PRO_3GEN_129) |
| `play-phone` | 1080 x 1920 | iPhone captures with the iOS status bar replaced by an Android one |
| `play-feature` | 1024 x 500 | Logo, `feature.headline` and a fan of capture crops |

Shot 1 is the hero card: the wallpaper is full bleed, the device is tilted, and the Prism mark sits above the headline.

## Recapture

1. Capture on an iPhone 6.9 inch simulator (1320 x 2868) and an iPad Pro 13 inch simulator (2064 x 2752). Use 9:41 and a full battery.
2. Save each file as `captures/iphone/<shotId>.jpg` and `captures/ipad/<shotId>.jpg` (quality 90, under 1 MB for the repo asset check): `magick shot.png -quality 90 captures/iphone/hero.jpg`.
3. Use guest browsing in dark mode. Signed-in screens need a demo account; never show a real person's private data.
4. If the hero background no longer fits the new captures, edit the hero shot's `bgCrop.iphone` and `bgCrop.ipad` in `shots.json`. If the feature graphic crops no longer fit, edit `feature.art`. Each crop is `[x, y, width, height]` in capture pixels.

## Captions

The renderer reads `metadata/screenshot-captions/<locale>.json`:

```json
{
  "hero": { "headline": "...", "subline": "...", "play": { "headline": "...", "subline": "..." } },
  "feature": { "headline": "..." }
}
```

`play` is optional and is used only for `play-phone`. It sets `headline`, `subline` or both, and a field it leaves out comes from the base caption. The checker rejects `play` on a shot outside `play-phone` and a `play` that sets neither field. Keep a headline to 30 characters or less (40 for feature) and a subline to 60 or less. The renderer warns over those limits. It shrinks a headline until it fits on two lines and fails the run if the text cannot fit.

## Render

```sh
make store-art                                   # every set, every locale
make store-art SET=play-phone LOCALE=de-DE       # one set, one locale
node tool/store_art/render.mjs --set app-store-iphone --locale en-US --captions /tmp/test-captions.json
```

Output: `build/store-art/<set>/<locale>/<NN>-<shotId>.png`. `build/` is ignored by git.

The renderer uses Playwright from `web/node_modules` (run `cd web && npm ci` first). It uses Playwright's Chromium if it is installed, and Google Chrome if not. Hindi uses the macOS Devanagari system font, so render Hindi on a Mac.

## Upload (do not run without the owner's go)

### App Store

You can change screenshots only on an editable version (Prepare for Submission or Rejected). asc uses `hi` for Hindi, so pass the `hi-IN` folder with `--locale hi`.

```sh
set -euo pipefail
V=<version, for example 3.37.0>
for L in en-GB en-US de-DE es-ES es-MX hi-IN id pt-BR pt-PT; do
  A=$L; [ "$L" = hi-IN ] && A=hi
  asc --profile prism screenshots upload --app 6670200846 --version "$V" --locale "$A" \
    --path "build/store-art/app-store-iphone/$L" --device-type IPHONE_67 --replace --dry-run
  asc --profile prism screenshots upload --app 6670200846 --version "$V" --locale "$A" \
    --path "build/store-art/app-store-ipad/$L" --device-type IPAD_PRO_3GEN_129 --replace --dry-run
done
```

Check the dry run, then run it again with `--replace --confirm` in place of `--replace --dry-run`. Check `asc --profile prism localizations list --app 6670200846 --version "$V"` for the exact locale codes first.

### Google Play

Play uses `es-419` for the es-MX captions. fr-FR keeps its old art, so it is not in the list.

```sh
set -euo pipefail
P=com.hash.prism
E=$(gplay edits create --package $P | jq -r .id)
for L in en-GB en-US de-DE es-ES es-MX hi-IN id pt-BR pt-PT; do
  G=$L; [ "$L" = es-MX ] && G=es-419
  gplay images delete-all --package $P --edit "$E" --locale "$G" --type phoneScreenshots --confirm
  for f in build/store-art/play-phone/$L/*.png; do
    gplay images upload --package $P --edit "$E" --locale "$G" --type phoneScreenshots --file "$f"
  done
  gplay images delete-all --package $P --edit "$E" --locale "$G" --type featureGraphic --confirm
  gplay images upload --package $P --edit "$E" --locale "$G" --type featureGraphic \
    --file "build/store-art/play-feature/$L/01-feature.png"
done
gplay edits validate --package $P --edit "$E"
gplay edits commit --package $P --edit "$E" --changes-not-sent-for-review
```

Files upload in name order, so the `NN-` prefix sets the order. If Play rejects `--changes-not-sent-for-review` when Managed Publishing is off, omit it.
