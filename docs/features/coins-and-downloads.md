# Coins and downloads

## Rules

- The app never charges for a save that does not finish. It refunds the coins.
- The app never loses a reward for an ad the user watched. It adds the coins later.
- A second download of a saved wallpaper always costs the full price. There is no free re-download.
- A guest never gets an ad for a Pro wallpaper. The sheet offers Sign in or Get Pro.
- The third watched ad opens the Pro paywall, at most once in 24 hours.
- The refund window on the server is 10 minutes for downloads. An older pending entry is cleared without a refund.

## Recovery traps

- A paid save writes its own pending entry (`pendingDownloads_v2`) before the spend. Every change names its transaction id. Never look an entry up by link or by account.
- Recovery refunds an entry that is not `saved` and is older than 2 minutes. It skips a save that still runs in this app session. Else a slow save, for example an open Photos permission dialog, would be refunded while it runs.
- Older builds kept one entry in `pendingDownloadMarker`. The app moves it into the list and flags it `legacy`. Only a `legacy` entry is checked against the Downloads index.
- `pendingAiRefunds` is the retry queue key, kept for old builds. A refund entry lives 10 minutes. A reward entry lives 24 hours.

## Limits

- The Downloads index only knows downloads made after the index existed.
- The app cannot tell if a download that the system finishes later is complete.
- The coin balance chip still has fixed red and green colours.

## Test trick

- iOS: reset the Photos permission and start a save. Leave the permission dialog open for 3 minutes. The coins stay spent and no refund toast shows. Allow access and the file saves.
