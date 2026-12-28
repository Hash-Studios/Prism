# Coin economy v2

Owner decision: full scope, option A (Pro pays half, never zero). Defaults live in `functions/src/economy.ts` (`DEFAULT_ECONOMY`) and `lib/core/coins/economy_config.dart`. The two must agree. No test checks this yet (also `shopCatalog.ts` and `shop_catalog.dart`).

## Why

- Free users earned about 15 coins a day from the streak and a download cost 5, so nobody needed an ad.
- Pro users bypassed every spend except AI and freezes, yet earned 50 coins a day. Balances piled up with nothing to buy.
- Coins had no store, no status, no scarcity and no daily loop.

## Model decisions

- One currency. Coins are the engagement currency. Pro is the convenience and status subscription.
- XP is separate from coins. XP is never spent, so progress is stable. Coins are spent, so they must feel scarce. Rank is derived from XP on both sides and never stored.
- `aiGeneration`, `dropWall` and `dropPack` can never be in the Pro bypass set.
- Old clients (no `pricingVersion` 2) show old prices and cannot confirm new ones, so the server charges them legacy prices (download 5, premium wall 15, filter 5, preview 10) with no grace downloads. This holds only while `flags.legacyPricingUntil` (default `2027-01-31T00:00:00Z`) is in the future. After that everyone pays v2. Move the date or release before it.
- Awards, streak and referral need no version. Old clients render the amount the server returns.
- Legacy `claimProSpin`, `openQuestChest`, `proDailyBonus` stay for 3.6.0 and older and share receipts with their replacements.
- Quest events the server already sees are counted on the server. The client reports only `view_wotd`, `colour_search`, `view_trending`.
- Ad and spin quest progress is granted by the server, not by a client event.
- Glint skins are out. The mascot keeps the logo colours on every theme (`.impeccable.md`). Name glows replace them.
- Themes selected before the upgrade are grandfathered on that device. Guests are locked only when switching.
- Catalog ids are never deleted, only `retired`. A `proOnly` frame renders only while the profile is premium. Ownership survives a lapse, equipping does not.
- Drop prices are snapshotted on the drop doc at planning time, so a mid-week config change never changes a live drop.
- After the 3 welcome saves (`award.graceDownloads`), one standard wallpaper is free each UTC day (`nextFreeSave` in `functions/src/economy.ts`, `CoinsService.freeSavesLeft` in the app). `usersv2/{uid}/private/economy.dailyFreeSaveDay` holds the last day used. It does not add up over days. Why: in November and December 2026, 40 of 76 people stopped at the price on their 4th save. `flags.dailyFreeSave: false` in `economyConfig/current` turns it off with no release. Old clients (no `pricingVersion` 2) do not get it.
- Every free spend outcome (grace, daily, pass, bypass) with a `requestId` writes a zero-delta receipt so a replay cannot burn a second free save.
- Day boundaries: quests, spin and ads use UTC days. The streak keeps its locked local day. Accepted.
- Spin and chest sheets use a coin animation, not Glint. Celebrate is for rank-up and streak milestones only. Odds are shown.
- The Drop card lives on Rewards only. "Watch a video" appears only when the balance is short.
- Drop walls older than 30 days after `endsAt` are released to the public feed by the planner.
- Pass holders get no spin and no discount.

## Rewards page

- The page leads with one line about the balance (`CoinGoal`): the coins missing for the next wallpaper, or how many wallpapers the balance pays for. It uses the same price and free-save count as the Set and Download buttons.
- The line speaks of standard wallpapers. Premium wallpapers never use a free save. Without Pro or an active premium pass, they cost more. A creator wall with its own price is separate: only its creator and its buyers can open it, for 0 coins. Pro and passes do not unlock it.
- While the user has free saves, the line shows those and never asks for coins. Pro users see no line, because a wallpaper costs them nothing.
- Order: balance, Today card, quests, earn, spend. Streak details, spin, Drop card, rank, creator progress, freezes, leaderboard, badges, collection and coin history are closed under More.
- A quest row opens the place where the quest is done (`questDestination`). A new quest id in `functions/src/questCatalog.ts` needs a place there too, or its row does nothing.
- A quest that the app reports (`view_wotd`, `colour_search`, `view_trending`, share) shows a message where the user is. Set and Download show the coins next to the button. Favourites and "Look at 10 walls" are counted by the server later, so the app cannot show a message at that moment.
- A finished share of a Prism wall sends `recordWallpaperAction` with `share`. Before this the app never sent it, so "Share a wallpaper" could not be finished. Copying the link counts as a share. Saving the card image does not.

## Coin doubler events (J9)

- During an event a verified rewarded ad pays 2x or 3x. The daily ad cap does not change. The server decides the amount. The client never sends a multiplier.
- Set events with `npm run economy:config -- --set 'weeklyEvent={...}'` or `--set 'events=[...]'`. `--set 'weeklyEvent=null'` stops the weekly event. The script refuses a value the parser would remove.
- Deploy the functions before you write an event. Older functions ignore the keys. No push is sent.
- `beginRewardedSession` quotes `base x multiplier` and stores it. A late callback or a retry pays the quote once. A user who starts an ad before the event ends gets the multiplier (session window 10 minutes).
- Legacy `awardCoins` rewarded ads check for a live event at award time. Without a `requestId`, a retry after the cooldown can pay again.

## Cohort budget

- A free user who does everything every day earns about 390 coins a week (streak 42 + chest about 27, quests 42, quest chests about 87, one ad 140, weekly quest 50). Two downloads a day spend 140.
- The rest is meant for a Drop pack every two weeks (150), a cosmetic a month (100 to 300) and AI.
- `economySim.test.ts` reports about 50 coins a day for an engaged free user. The owner's "first ad pays 20" sets that floor. Lower `rewardedAdFirstOfDay` or the quest chest to tighten.

## Rollout

1. Deploy indexes, rules, functions, the AI worker, then `npm run economy:config -- --init --apply`. Details: `backend-deploy.md`.
2. Release the client. Old clients keep working at legacy prices until they update.
3. Flip `flags.drawEnabled` only after legal and store review of the mechanism (Apple 5.3.2 official rules, Google Play contests policy). It ships dark.

## Deferred and unverified

- AdMob server-side verification (later shipped as verified rewards).
- A device pass for app icon switching, the Shop, Drops, the Leaderboard and the Draw.

## Metrics to watch

- Spent / earned between 0.7 and 0.9, from the server ledger with refunds netted out.
- Median balance under 200.
- Rewarded ads per DAU. D7 and D30 retention. Pro conversions from Draw winners and gift passes. Quest completion rate. Chest open rate and doubled share.
- Streak rescue: Premium does not change the rescue price or its limits, the same as streak freezes.
