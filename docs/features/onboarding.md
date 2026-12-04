# Onboarding

## Decisions

- All step copy is lowercase. This is part of the onboarding design.
- Android requires sign-in. The Android guest path is off on purpose. Do not turn it on without the owner.
- iOS keeps "Browse without an account" under the sign-in buttons. Guests may browse the catalog, search, view wallpaper and creator details, and preview drops. Downloads, saves, favourites, shares, wallpaper tools, AI generation, rewards, purchases and restoring purchases require sign-in. Cancelling sign-in leaves the action unstarted. Browse preferences and passive history stay local.
- Why: [Apple App Review Guideline 5.1.1(v)](https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage) requires apps without significant account-based features to allow use without a login, and limits required personal information to what is directly relevant. Whether Prism meets that condition is Apple's decision. The owner chose this browse-only guest policy with the review risk understood. It is not a guarantee of Apple approval.
- The guest path has no AI step, no starter pack and no first wallpaper. These need an account.
- Guest picks save on the device only (`onboarding_v2_interests`). `syncLocalInterests` moves them to the account at sign-in: if the account has 3 or more interests the account wins, else the device picks go up.
- iOS cannot set the wallpaper from the app. The user finishes in Photos.

## Limits

- The quiz pairs walls by tags and palette colours, before any image loads. A Pexels wall has neither, so its pairs contrast on category only. The summary line reads pixels, so it covers Pexels walls too.
- On For you, the carousel takes the first 4 Prism walls of the page and the grid shows the rest. So the "Tuning your feed" walls all show at the top, but not in the same order.
- The brightness and edge cut-offs of the summary line come from 120 cached thumbnails on one device (2026-10-28).
- The first-wallpaper failure snackbar needs the shell `Scaffold`. Tests cover it. No device run was done.
- Google sign-in with no account on the device (emulator, 2026-11-13): Google Play services opened its "add account" screen, not the web fallback. The web fallback runs only when Credential Manager returns "No credential" or `providerConfigurationError`, and this device gave neither. A real web sign-in is not checked on a device.
