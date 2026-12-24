# Depth Effect

## iOS rules (source of the tiers)

- The rules and numbers come from decompiled iOS 18.2 and iOS 26.1 code. iOS turns on the Depth Effect only when all four are true:
  1. The iOS segmenter makes a subject mask. It does this only for people, pets (cats and dogs), and scenes with sky.
  2. More than 2% of mask pixels have a value of 0.6 or higher.
  3. The mask touches the clock box.
  4. The mean mask value over the top 75% of the clock box is at most T. The bottom 25% band has no limit.
- `T_AUTO = 0.2 * boxHeight / boxWidth`, about 0.041. At or below it, iOS turns the effect on by itself.
- `T_MENU = T_AUTO + 0.25 * (1 - T_AUTO)`, about 0.281. At or below it, the user can turn it on: tap ••• in the Lock Screen editor, then **Depth Effect**.
- Clock box on an iPhone 15 Pro (393 x 852 pt): x 27.5 to 365.5 pt, y 190 to 260 pt. The default crop is an aspect-fill centre crop.
- Sources: decompiled iOS 18.2 (iPhone17,1, build 22C152) at https://github.com/EthanArbuckle/iPhone17-1_18.2_22C152_Restore, files `PFParallaxLayoutNumericTextOverlapParameters.m`, `PISegmentationHelper.m`, `PUParallaxLayerStackViewModel.m`. fal BiRefNet: https://fal.ai/models/fal-ai/birefnet.

## Decisions

- A missing `depth` field means nobody checked the wall. A failed check writes nothing, so a backfill can retry.
- An admin value (`by: "admin"`) is never replaced by the detector or the backfill, also with `--force`.
- Vision runs first. If no subject kind matches, fal is not called. This keeps cost low, because most walls stop there.
- Cost: 2 Vision units per check. A wall with a person, pet or sky also uses one fal BiRefNet call, billed by compute time.
- A dry run of the backfill writes nothing but still calls Vision and fal, so it costs money.
- The backfill needs Application Default Credentials for project `prism-wallpapers`.

## Limits

- BiRefNet and Vision labels only approximate Apple's segmenter. A tier can be wrong. An admin fixes it with `by: "admin"`.
- The geometry is the iPhone 15 Pro clock. Other iPhones differ a little.
- iOS 26 and later can use a tall clock, which tolerates more overlap. The tiers follow the standard clock, so they can be strict on iOS 26.
- On iOS 16 to 18, widgets under the clock turn off the Depth Effect.
- A user who moves or zooms the wall in the Lock Screen editor changes the result.

## Manual test

- After deploy, run the backfill dry run with `--limit=50`. Set 3 `auto` walls and 3 `menu` walls on an iPhone. `auto` must put the subject in front of the clock by itself. `menu` must work from the ••• menu.
