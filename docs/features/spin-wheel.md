# Spin the wheel

## Why

The Pro spin was a flat card with a Spin button. It did not feel like a game, free users could not play, and it paid 38 coins a day for free with nothing spent. The owner asked for a CRED-style wheel machine that costs coins and pays coins or something else.

## Decisions

- Everyone can spin. Pro members get one free spin per UTC day. It shares the daily receipt with the legacy `claimProSpin` and `proDailyBonus`, so one Pro user gets one free spin a day on any client.
- The client sends `maxCost`, the price it showed. The server refuses with `spin_wheel_price_changed` when the real cost is higher. The server never charges more than the user saw.
- The 3.6.0 client keeps `claimProSpin` and `award.proSpin`. Do not change either.
- Direct coin EV is kept below the 10-coin price. Spins grant no XP; XP stays activity-based.
- The wheel is built with `CustomPainter` and widgets, not Lottie or Rive. The server picks the slice, labels come from config and colours from the theme, so a baked animation cannot land or relabel.
- A lost reply replays the same request id on the next tap, so one tap never spins twice.
