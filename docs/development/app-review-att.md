# App Tracking Transparency (ATT) and App Review

Prism asks for ATT because AdMob can show personalized ads on iOS when the user allows tracking. The App Store privacy label declares tracking (Device ID, Advertising Data). This page is the source for the App Review note, the reply to App Review, and the owner's recording script.

History: App Review did not find the prompt on an iPad Air 11-inch (M3), iPadOS 27.2.1, on 2026-11-24 (build 379). The simulator never reproduced a launch with no prompt. The states below are the ones that do.

## Identifiers

- IDFA (advertising identifier): iOS returns zeros until the status is `authorized`. Only the Google Mobile Ads SDK and Google Analytics (with ad storage granted) can read it. Both wait for "Allow".
- IDFV (identifier for vendor): Google Analytics and Sentry device context can use it. It is not shared across companies, so it is not tracking.
- Prism has no device id of its own. Firebase Installations, FCM and RevenueCat use per-install ids. Crashlytics is not in the app.
- Before the ATT answer: Info.plist sets the three `GOOGLE_ANALYTICS_DEFAULT_ALLOW_*` keys to false, `GADDelayAppMeasurementInit` holds Google Mobile Ads measurement, and no ad request or Google UMP form runs. Sentry has `sendDefaultPii = false`. RevenueCat does not collect device identifiers. Mixpanel does not read the IDFA.

## States that stop the prompt

| State | Status the app reads | What the user sees |
| --- | --- | --- |
| Settings > Privacy & Security > Tracking > "Allow Apps to Request to Track" is off | `denied` at once | No prompt. iOS does not let any app ask. |
| Managed Apple Account, a child account, or a device profile (MDM) that blocks tracking | `restricted` or `denied` | No prompt. The switch is off and can be grey. |
| The user answered before (this install) | `authorized` or `denied` | No prompt. Delete the app and install it again to ask again. |
| Another alert is on screen (a system permission, an unanswered ATT alert left from an earlier install) | `notDetermined`, scene `foregroundInactive` | No prompt yet. No app can show its own prompt until that alert closes. |
| The scene is not `foregroundActive` (Slide Over going away, app switcher, Control Center open, locked screen) | `notDetermined`, request dropped | No prompt yet. The next scene activation asks again. |
| A request made from `application(_:didBecomeActive...)` in a UIScene app | That method never runs with scenes | Never asks. Prism does not use it. |

## The first launch and the hold

Remote Config is not known when iOS activates the app for the first time. So on an install where Flutter never decided, the native code waits for Flutter's answer:

- `request`: ask now, and on every later activation until the user answers. This is the answer while `ritual_48h_enabled` is off.
- `hold`: do not ask until a time, at most 72 hours ahead. The First-48-Hours ritual uses it (docs/features/first-48h-ritual.md). It returns the ATT answer when the user already gave one, so ads and the privacy options keep working.
- No answer within 20 seconds: ask, so a Flutter failure cannot lose the prompt.

**While `ritual_48h_enabled` is on, a new install shows no prompt for 72 hours, so the notes below are wrong.** Keep the flag off for a build in review, or change the notes before you submit.

## Rules for the request

- Add the ATT observers in `didFinishLaunching`, before the Flutter engine exists. The native activation observer once missed the first activation when it was added at engine start.
- Ask only while a scene is `foregroundActive`. Do not use `UIApplication.applicationState`.
- Do not call on top of a visible alert.
- Each attempt writes to the unified log (`com.hash.prism`, category `ATT`), so a device recording can be matched with Console.app.

## Notes for App Review (paste into App Store Connect)

```text
App Tracking Transparency: Prism shows the App Tracking Transparency prompt a moment after the app becomes active
on the first launch. It can show over the first screen (onboarding or sign-in). It shows before the notification
prompt and before every ad. It shows again on every
launch until the user answers.

The prompt can only show when Settings > Privacy & Security > Tracking > "Allow Apps to Request to Track" is on. If
that switch is off, or the device uses a managed or child account, iOS does not let any app show the prompt.

To see the prompt again: delete Prism and install it again.

Before the user answers, Prism loads no ads, does not start Google's consent form, and reads no advertising
identifier. Google Analytics has ad storage and ad personalization turned off until the user taps "Allow". If the
user taps "Ask App Not to Track", ads stay non-personalized.

A screen recording from a physical device is attached to our reply in the Resolution Center.
```

## Reply to App Review (Resolution Center)

```text
Hello,

Thank you for the review. We attached a screen recording from a physical device. It shows:

1. Settings > Privacy & Security > Tracking, with "Allow Apps to Request to Track" turned on.
2. A fresh install of Prism.
3. The App Tracking Transparency prompt a moment after the app opens, over the first screen.
4. The flow after the answer, and a second launch with no prompt.

Where the prompt shows: on the first launch, a moment after the app becomes active, before any other alert and before any ad.
Until the user answers, it shows again every time the app becomes active.

When it does not show: iOS shows the prompt only when Settings > Privacy & Security > Tracking > "Allow Apps to
Request to Track" is on. If the switch is off, or the device has a managed or child account, iOS answers for the
app and no app can show the prompt. To see it again, delete Prism and install it again.

Data before the answer: Prism loads no ads, does not start Google's consent form, and reads no advertising
identifier until the user answers. Google Analytics ad storage and ad personalization stay off until the user taps
"Allow".

In this build we also made the request follow the iPad scene life cycle, so it shows reliably on iPadOS 27.

Thank you.
```

## Recording script (physical device, owner only)

Use a test iPad or iPhone, not a device with data you do not want on screen. Use the build from TestFlight with a build number above 379. Turn off notification banners (Focus) so nothing covers the prompt.

1. Open Settings > Privacy & Security > Tracking. Turn "Allow Apps to Request to Track" on.
2. If Prism is installed, delete it: touch and hold the icon > Remove App > Delete App.
3. Open Control Center. Touch and hold Screen Recording. Set Microphone off. Tap Start Recording.
4. Open Settings > Privacy & Security > Tracking. Hold the screen for 2 s so the switch is readable.
5. Open TestFlight. Install Prism (the new build). Wait for the install to finish.
6. Tap Open. The ATT prompt shows. Hold for 3 s so the prompt text is readable.
7. Tap "Ask App Not to Track". Onboarding shows. Scroll the first screen.
8. Swipe up to the app switcher and close Prism. Open Prism again. No prompt shows.
9. Open Settings > Privacy & Security > Tracking. Prism is in the list with the switch off.
10. Stop the recording from Control Center. The video is in Photos.
11. Optional: record the same steps on an iPad in landscape.

To show "Allow" instead, do step 1 and 2 again, and tap "Allow" in step 7. Then Prism shows on in step 9.

Debug builds print `ATT status: <status>` in the Flutter log. To read the unified log on a Mac: connect the device, open Console.app, select the device, and filter for `subsystem:com.hash.prism category:ATT`.
