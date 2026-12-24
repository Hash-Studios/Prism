# Onboarding and sign-in

Reach it: `/onboarding/v2`. Cold start with no session (`launch --fresh`), or tap a guarded action signed out.

- `launch --fresh` signs out the shared QA account. Only the human can sign back in. Ask before using it.
- Do not complete OAuth. Both provider buttons open real Google or Apple sign-in. There is no anonymous shortcut. Do not fake one.
- Guest path works without OAuth: check the terms box, tap `Browse without an account`. On Android there is no guest path.
- The F0 buttons stay tappable without the terms box, but only shake the row and show a toast.
- CTA labels are lowercase (`app_en.arb` `onboarding*` keys). Match them exactly. Welcome labels keep sentence case.
- Following a creator in the starter pack follows a real account: ask first.
- The onboarding AI step is separate from the AI page (`/ai`).
