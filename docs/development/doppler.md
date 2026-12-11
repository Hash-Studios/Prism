# Doppler Secrets Workflow

Prism uses Doppler as the source of truth for runtime secrets. Project `prism`, local config `dev`, release config `prd`. `.env.example` is a key contract reference only, not runtime input.

## Local onboarding

Install the Doppler CLI (<https://docs.doppler.com/docs/install-cli>), then:

```sh
make doppler-login
make setup-dev
make run
```

## CI/CD

- Release workflows load secrets from `prism/prd` with the Doppler Service Token in the GitHub secret `DOPPLER_TOKEN_PRODUCTION`.
- `SHOREBIRD_TOKEN`, `SHOREBIRD_PATCH_PRIVATE_KEY` and `SHOREBIRD_PATCH_PUBLIC_KEY` live in `prd`. They are never dart-defines. See `docs/development/ota.md`.

### Release Firebase prerequisites

Release builds use real native Firebase configuration, then derive the platform's `lib/firebase_options.dart` from it. No separate Dart options secret is needed. All three generated files are gitignored. Never commit or print them.

- Android uses the Doppler `FIREBASE_SECRET` value (raw `google-services.json`). The workflow restores it with `python3 tool/prepare_release_firebase.py android --from-doppler`.
- iOS needs the owner-supplied GitHub Actions secret `IOS_GOOGLE_SERVICE_INFO_PLIST`. Its value is the complete raw XML `GoogleService-Info.plist` for Firebase project `prism-wallpapers`, iOS bundle `com.hash.prism`. It is not base64, not an Android config, not a Dart file. TestFlight prepares it before importing signing credentials. CLAUDE.md records this secret as confirmed absent; `testflight.yml` and `shorebird_patch.yml` now use it. Verify it before relying on either claim.
- For local builds, put approved native files at `android/app/google-services.json` or `ios/Runner/GoogleService-Info.plist`. Make build targets validate the file and regenerate Dart options. They never fetch a replacement. Prepare each platform right before you build it; Dart options hold only that platform.
- Distributable builds reject `SKIP_FIREBASE_INIT` and unchecked `--dart-define-from-file`. Offline stubs and skip flags are for local debug and CI checks only, never a release fallback. A fixture test does not prove live Firebase readiness.

### App defines

- `tool/flutter_with_doppler.py` passes an allowlist of shipping `Env` keys as process arguments. No shell text, no `eval`. Backend credentials, unknown keys and dev switches never enter app defines. Do not print the configuration or enable shell tracing.
- Nonempty `SENTRY_DSN`, `SENTRY_ENV`, `SENTRY_RELEASE`, `SENTRY_DIST` and `SENTRY_ENABLED` environment variables override the Doppler values.
- `META_APP_ID` is optional (Meta app ID for Instagram Stories sharing). When empty, the Instagram Stories target is hidden. The owner adds it to Doppler `dev` and `prd`.
- For iOS releases, the owner adds `ADMOB_IOS_APP_ID` and `ADMOB_IOS_REWARDED_AD_UNIT_ID` (registered iOS app) to Doppler `prd`. The build rejects the Android IDs and Google's sample publisher. Debug and profile builds use Google's iOS sample app ID. Direct Xcode release builds must also supply `PRISM_ADMOB_IOS_APP_ID` and the encoded rewarded Dart define.

```sh
DOPPLER_CONFIG=prd python3 tool/flutter_with_doppler.py --release-platform ios -- \
  fvm flutter build ios --config-only --release --build-number=401
```

Use a confirmed build number in place of `401`. Prefer the Make targets for normal builds.

## Secret update protocol

1. Add or update the key in Doppler (`prism/dev` and `prism/prd` as needed).
2. Run `make secrets-guard` and `make env-guard`.

## Rotation procedure

1. Create a new Doppler Service Token for `prism/prd`.
2. Update `DOPPLER_TOKEN_PRODUCTION` in GitHub Secrets.
3. Trigger a release workflow and verify the secret fetch works.
4. Revoke the old token.

## Troubleshooting

- `no DOPPLER_TOKEN and not logged in`: run `make doppler-login`.
- `cannot access prism/dev`: confirm project, config names and team access.
- `missing key in Doppler config`: add the key to the selected config.
