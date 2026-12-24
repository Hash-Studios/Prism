# Prism release: known error modes

- **`doppler_check failed: missing key` with `DOPPLER_CONFIG=prd`.** Stop and tell the human. Do not add keys to
  Doppler yourself and do not fall back to `dev`: a `dev`-backed release build ships dev Firebase and RevenueCat
  config to real users. The app reads `RC_API_KEY`, `RC_ANDROID_API_KEY`, `RC_IOS_API_KEY`, not `REVENUECAT_*`.
- **`firebase deploy` or `functions:secrets:set` fails or hits the wrong project.** The logged-in account cannot see
  `prism-wallpapers`. `firebase login:add`, `firebase login:use <email>`, then check `firebase projects:list`
  shows it before deploying.
- **`Keystore file not found` or `Failed to read key`.** `android/key.properties` or its keystore path is
  missing or wrong (both are gitignored and absent in a fresh worktree). The human decrypts
  `android/android_keys.zip.gpg` with `.github/scripts/decrypt_android_secrets.sh` (needs
  `ANDROID_KEYS_SECRET_PASSPHRASE`, human-only). **Never regenerate the keystore**: a new upload key breaks Play
  updates for every existing install.
- **`bundle exec fastlane beta` fails with a Play API auth error.** `android/google-play-console.json` is missing
  (gitignored) or the service account lacks release-manager access. Ask the human for the key at that path, or to
  upload the `.aab` by hand.
- **Fastlane uploads to a track you did not expect.** It has one lane, `beta`, always the `beta` track with
  `release_status: completed`. No `internal` lane exists. For `internal`, use `gplay` or Play Console.
- **`asc` auth fails or `asc apps list` lacks `com.hash.prism`.** Profile misconfigured, key file moved, or the key
  is from another team. `asc auth doctor`, then `asc auth login` with a key from team `X2955Z4CKQ`.
- **ASC or Play build number disagrees with `pubspec.yaml`.** Nothing automated checks the stores. Run the
  cross-check in SKILL.md step 1 and ask the human which number to use.
- **Downloads or coin spends fail for some users right after a release.** Rules that reject direct client writes to
  `coins` or `premium` went out before enough users left an old build. This is the ordering warning of SKILL.md
  step 6. Revert: check out the previous rules, `firebase deploy --only firestore:rules`, and wait for more
  adoption.
- **A migration ran with `-- --apply` during a dry run.** Dry run and apply share one npm script name. Scripts only
  update docs where the value differs, which limits damage. Re-run the dry run to see what is left, then decide
  next steps with the human.
- **Release Firebase preparation fails.** The native config is missing, malformed, a stub, or for the wrong
  project, app or platform. Supply the approved real native file (Android CI uses Doppler `FIREBASE_SECRET`;
  TestFlight needs the owner-supplied `IOS_GOOGLE_SERVICE_INFO_PLIST` secret as raw XML, confirmed absent when
  last checked). Stop until the owner supplies it. Never use a stub or `SKIP_FIREBASE_INIT=true`. See
  `docs/development/doppler.md`.
