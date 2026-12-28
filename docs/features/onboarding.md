# Onboarding

## Decisions

- A new account sees sign-in, interests, the first wallpaper, then Home. `onboardingSteps` holds the order. The quiz, the creators and the AI step are built and tested but not in it: add one there to put it back.
- Those three stay reachable in the app: the quiz from the "Tune your feed" sheet, creators from Search, AI from the AI page. The free AI trial has no other entry.
- A new account follows the first three creators of `onboarding_starter_pack_v1` by itself, without a page (`StarterFollows`), so Following is not empty. This also covers a guest who signs up later. An account that existed before gets none. A creator the server refuses is replaced by the next one. When the connection fails, or the list is not there yet, the next start of that account continues, also when another account used the phone in between, and a creator the person unfollowed or blocked in the app is not followed again or replaced. The event is `follow_result` with source `new_account_auto`.
- A new person sees one paywall by itself, right after the first wallpaper they set or save (`FirstWallpaperPaywall`). In onboarding that is after the first wallpaper step. After Skip, or after guest entry and a later sign-in, it is after the first Set or Download in the app. It never opens before a wallpaper. Once it was on screen it never opens by itself again for that account on that phone, whatever the result was, also after another onboarding. It stays due only when it never showed, for example when no plans loaded. Why: from 1 November to 26 December 2026 the old paywall at the end of setup made all 7 purchases, but it opened before people had used anything.
- It keeps the placement `onboarding_completion`. The event `source` says where it opened: `onboarding_first_wallpaper`, `first_wallpaper_set` or `first_wallpaper_save`. The old one was `onboarding_v2_last_step`.
- If the plans do not load, it says nothing and stays due for the next wallpaper. An account that finished onboarding before this version never gets it.
- Onboarding shows no notification question between its steps. When the first wallpaper is used and the paywall did not open, the question opens once on the first Home. It does not open after Skip, when a link opens, or when another page or sheet covers Home. The daily sheet then stays closed for the rest of that session. When the paywall opened, the next Set or Download asks instead.
- A wallpaper, profile or folder link that waits is named on the welcome page. Sign-in or guest entry then ends onboarding, and the dispatcher opens the link. A folder invite asks for sign-in, because it needs an account. When several links wait, the page names the first one with content, not a settings link or an invite. A short link counts as content until the server says that it opens something else. An invite is named too, but it does not end onboarding. A save that fails also lets a waiting link open, unless the session ended.
- An image in a link can come from anyone. Only the hosts that serve Prism's walls may fill the welcome page.
- The first wallpaper is always free to set. When nothing loads or the server refuses, a wall from `BundledWallpapers` takes its place, and the person taps again to set it.
- All step copy is lowercase. This is part of the onboarding design.
- Android requires sign-in. The Android guest path is off on purpose. Do not turn it on without the owner.
- iOS keeps "Browse without an account" under the sign-in buttons. Guests may browse the catalog, search, view wallpaper and creator details, and preview drops. Downloads, saves, favourites, shares, wallpaper tools, AI generation, rewards, purchases and restoring purchases require sign-in. Cancelling sign-in leaves the action unstarted. Browse preferences and passive history stay local.
- Why: [Apple App Review Guideline 5.1.1(v)](https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage) requires apps without significant account-based features to allow use without a login, and limits required personal information to what is directly relevant. Whether Prism meets that condition is Apple's decision. The owner chose this browse-only guest policy with the review risk understood. It is not a guarantee of Apple approval.
- The guest path has no first wallpaper. It needs an account.
- Guest picks save on the device only (`onboarding_v2_interests`). `syncLocalInterests` moves them to the account at sign-in: if the account has 3 or more interests the account wins, else the device picks go up.
- iOS cannot set the wallpaper from the app. The user finishes in Photos.

## Limits

- The quiz pairs walls by tags and palette colours, before any image loads. A Pexels wall has neither, so its pairs contrast on category only. The summary line reads pixels, so it covers Pexels walls too.
- On For you, the carousel takes the first 4 Prism walls of the page and the grid shows the rest. So the "Tuning your feed" walls all show at the top, but not in the same order.
- The brightness and edge cut-offs of the summary line come from 120 cached thumbnails on one device (2026-10-28).
- The first-wallpaper failure snackbar needs the shell `Scaffold`. Tests cover it. No device run was done.
- Google sign-in with no account on the device (emulator, 2026-11-13): Google Play services opened its "add account" screen, not the web fallback. The web fallback runs only when Credential Manager returns "No credential" or `providerConfigurationError`, and this device gave neither. A real web sign-in is not checked on a device.
