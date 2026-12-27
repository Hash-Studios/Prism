# Coins and downloads

## Rules

- The app never charges for a save that does not finish. It refunds the coins.
- After a watched ad, the paid action goes on by itself, also when the server confirms the ad late. The same tap waits about 2 minutes after the ad closes, or a little longer when the server does not answer, so the action runs once and is charged once. It stops when the user leaves the page, opens another page, sheet or tab over it, or the account changes. A sheet that Prism opens by itself, such as a new badge, does not stop it. The coins still arrive.
- After an ad request finds no ad, the coin sheets hide the ad option for 2 minutes (`CoinGate.noFillCooldown`).
- One save opens at most one sheet. The iOS guide goes first. The notification ask and the rate card wait for a later save.
- The app never loses a reward for an ad the user watched. It adds the coins later.
- After a failed save, the toast tells apart no connection, a wallpaper the server does not give, and any other fault (`originalFailure`). `download_result` gets the reason `offline` or `not_available`.
- A set that stops because the account changed is silent, but it counts as failed (`WallpaperSetResult.accountChanged`), so a paid filter goes back to the payer. A user who closes the target picker or the phone's own wallpaper screen is not refunded.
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
