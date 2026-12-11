# Daily chest

## Why

- The old chest was a list row with an Open button and a sheet that counted coins up. It did not feel like opening anything and only paid coins.
- The owner asked for a CRED-style box that opens, costs 5 to 10 coins, and pays coins or something else.

## Decisions

- Odds are on screen before the user pays. Every chest pays something.
- The bonus quest doubles the prize coins, not the XP. A cosmetic is one item, and its fallback coins double.
- No prize pays XP. The chest grants a fixed activity XP on the server, in the same transaction as the coins. The client never grants XP itself.
- The rarity tier comes from the odds of the winning slot, so it cannot disagree with the odds sheet. A configured table with an `xp` slot is invalid and the whole default table is used.
- Paid chest EV is about +2.1 coins net, so paying is fair, not a sink.
- `openQuestChest` and `award.questChestMin/Max/CosmeticChance` stay for 3.6.0 clients. They write the same receipt, so a user with both builds still opens one chest a day.

## Why Lottie, not Rive

- Rive files are authored in the Rive editor. There is no headless way to make one here.
- Rive's runtime is a native plugin. It changes `ios/Podfile.lock`, and this build host cannot run `pod install`.
- A Lottie is plain JSON. A script draws it (`tool/daily_chest_lottie.py`), the app tints it at runtime and plays it by marker, and a designer can drop in a better file later if it keeps the markers and keypaths.
