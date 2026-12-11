# Live Photo walls (iOS)

## Decisions

- Prism writes the documented pairing only (content identifier in both files, still-image-time track). It does not copy the undocumented camera tracks (`com.apple.quicktime.live-photo-info`, `com.apple.quicktime.live-photo-still-image-transform`) that some open-source tools use to get Lock Screen motion. Apple DTS advises against it.
- Ripple and the gradient styles are not offered. Ripple needs a touch, so a clip shows a static ring. The gradients do not use the wall.
- Each style moves with `sin(phase)` and `sin(2 phase)` only, so the first, middle and last frames match. The key photo is the middle frame. Shimmer is off screen at the start, middle and end, so the key photo has no glow.
- The 45 second time limit covers render and encode, not the save, so a save never stops half done.

## Limits

- Lock Screen motion is not guaranteed. Only a real iPhone shows if iOS plays the motion.
- With add-only Photos access the app cannot read the asset back. It trusts the Photos save, because Photos refuses a pair with wrong metadata.
- The texture is at most 2400 px high, so on the largest iPhones the frames scale up a little.
- iPad: the button shows. A Developer Forums report says iPadOS 17 does not play Live Photo motion on the Lock Screen. Not checked.

## Native test trap

- `ios/RunnerTests/LivePhotoExportTests.swift` saves to the simulator Photos library. Grant Photos first: `xcrun simctl privacy <udid> grant photos com.hash.prism`.

## What only a real iPhone can prove

- That the Lock Screen accepts the Live Photo with motion on, or says "Motion not available".
- How the motion looks when the iPhone wakes.
- Low Power Mode and Reduce Motion behaviour.
- HEVC encode time on older iPhones.

## Research (done before the build)

### How Photos pairs a photo and a video

Both files carry the same UUID string.

| File | Where the identifier goes |
|---|---|
| Key photo (HEIC or JPEG) | MakerApple dictionary (`kCGImagePropertyMakerAppleDictionary`), key `"17"`. |
| Paired video (QuickTime `.mov`) | Top-level metadata item `com.apple.quicktime.content.identifier` (key space `mdta`, UTF-8). AVFoundation: `AVMetadataIdentifier.quickTimeMetadataContentIdentifier`. |

- The video also needs a timed metadata track with one item, `com.apple.quicktime.still-image-time` (key space `mdta`, data type `com.apple.metadata.datatype.int8`, value `0`). Its presentation time marks the frame the key photo shows. Write it with an `AVAssetWriterInputMetadataAdaptor` whose format description comes from `CMMetadataFormatDescriptionCreateWithMetadataSpecifications`.
- Save with one `PHAssetCreationRequest`: photo as `.photo`, video as `.pairedVideo`, in the same `performChanges` block. With mismatched identifiers Photos refuses or saves a still only.
- To check, fetch the asset by local identifier and look for `.photoLive` in `mediaSubtypes`. This needs read access. `PHAccessLevel.addOnly` cannot fetch assets.

### Lock Screen motion

| Item | Finding |
|---|---|
| iOS versions | iOS 16 removed Live Photo motion from the Lock Screen. iOS 17 added it back. iOS 17, 18 and 26 support it. Home Screen wallpapers do not play motion. |
| When it plays | Once, when the user wakes the iPhone. Then the key photo shows. |
| Low Power Mode | Most sources say it stops the motion. Apple does not document it. The iOS 26 Spatial Scene wallpaper also has no motion in Low Power Mode. |
| Reduce Motion | Some sources say it stops the motion. |
| Length | Camera Live Photos are about 3 seconds, key photo near the middle. One report says clips under 1 second fail. No official limit. |
| Frame rate | Camera Live Photos use up to 30 fps. No official limit. |

### The main risk

- Apple DTS said (Developer Forums thread 798044, 2025) that wallpaper eligibility has undocumented requirements. A developer wrote the identifier, the MakerApple key and the still-image-time track. The Live Photo played in Photos, but the Lock Screen said "Motion not available". Apple said it is not a bug.
- Result: the Live Photo saves, shows the LIVE badge and plays in Photos. The guide tells the user what to do when iOS says "Motion not available".

### Sources

- https://developer.apple.com/forums/thread/798044
- https://developer.apple.com/forums/thread/745694
- https://github.com/LimitPoint/LivePhoto/issues/10
- Apple PhotoKit: `PHAssetCreationRequest`, `PHAssetResourceType.pairedVideo`, `PHAssetMediaSubtype.photoLive`.
- Apple AVFoundation: `AVMetadataIdentifier.quickTimeMetadataContentIdentifier`, `AVAssetWriterInputMetadataAdaptor`.
