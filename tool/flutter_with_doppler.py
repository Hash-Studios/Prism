#!/usr/bin/env python3
"""Run Flutter with allowlisted Doppler values passed directly as argv."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

from prepare_release_firebase import prepare
from check_ios_admob import validate
import shorebird_ota


# Only shipping app settings read by Env. Exclude backend credentials and
# development switches. Keep this list in sync with Env.
APP_KEYS = (
    'GH_REPO_WALLS', 'GH_USERNAME', 'R2_PREVIEW_BASE_URL',
    'RC_API_KEY', 'RC_ANDROID_API_KEY', 'RC_IOS_API_KEY', 'PEXELS_API_KEY', 'META_APP_ID',
    'SENTRY_DSN', 'SENTRY_ENV', 'SENTRY_RELEASE', 'SENTRY_DIST', 'SENTRY_ENABLED',
    'MIXPANEL_TOKEN', 'MIXPANEL_ENABLED',
    'ADMOB_IOS_REWARDED_AD_UNIT_ID',
)
SENTRY_OVERRIDES = ('SENTRY_DSN', 'SENTRY_ENV', 'SENTRY_RELEASE', 'SENTRY_DIST', 'SENTRY_ENABLED')
# Native-only Meta App Events config, never dart-defines. Each is exported as PRISM_<KEY> for
# ios/Flutter/*.xcconfig and android/app/build.gradle. META_APP_ID is also an app define above.
META_NATIVE_KEYS = ('META_APP_ID', 'META_CLIENT_TOKEN', 'META_DISPLAY_NAME')
# The native SDK needs both. Dart gets only this bool, never a value, so it starts Meta only in builds that have them.
META_NATIVE_REQUIRED = ('META_APP_ID', 'META_CLIENT_TOKEN')
META_NATIVE_DEFINE = '--dart-define=META_NATIVE_CONFIGURED=true'


def download():
    result = subprocess.run([
        'doppler', 'secrets', 'download', '--no-file', '--no-fallback', '--format', 'json',
        '--project', os.environ.get('DOPPLER_PROJECT', 'prism'),
        '--config', os.environ.get('DOPPLER_CONFIG', 'dev'),
    ], capture_output=True)
    if result.returncode:
        print('App configuration failed: Doppler download failed.', file=sys.stderr)
        raise SystemExit(result.returncode)
    try:
        payload = json.loads(result.stdout)
    except ValueError:
        raise ValueError('App configuration failed: invalid Doppler JSON or app value.') from None
    if not isinstance(payload, dict):
        raise ValueError('App configuration failed: invalid Doppler JSON or app value.')
    return payload


def defines(payload, sentry_overrides=None):
    try:
        args = []
        for key in APP_KEYS:
            value = payload.get(key, '')
            if sentry_overrides is not None and key in shorebird_ota.SENTRY_RECORDED:
                value = sentry_overrides.get(key, '')
            elif key in SENTRY_OVERRIDES and os.environ.get(key):
                value = os.environ[key]
            if not isinstance(value, str) or '\0' in value:
                raise ValueError()
            if value:
                args.append(f'--dart-define={key}={value}')
    except (ValueError, TypeError):
        raise ValueError('App configuration failed: invalid Doppler JSON or app value.') from None
    # Read after export_meta_native, so a QA value kept in the shell counts. Part of the Shorebird define fingerprint,
    # so a patch cannot claim native config that its release was built without.
    if all(os.environ.get('PRISM_' + key, '').strip() for key in META_NATIVE_REQUIRED):
        args.append(META_NATIVE_DEFINE)
    return args


def export_meta_native(payload):
    for key in META_NATIVE_KEYS:
        value = payload.get(key, '')
        if not isinstance(value, str) or any(char in value for char in '\0\n\r$'):
            raise ValueError('App configuration failed: invalid Doppler JSON or app value.')
        # Children, Gradle and xcodebuild included, inherit it. Without a Doppler value, a value already in the
        # environment stays, for QA builds with placeholder IDs.
        if value:
            os.environ['PRISM_' + key] = value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--release-platform', choices=('android', 'ios'))
    parser.add_argument('--allow-storage-changes', action='store_true',
                        help='Let a Shorebird patch change local storage code.')
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command
    if command[:1] == ['--']:
        command = command[1:]
    if not command:
        parser.error('a command is required after --')
    if args.release_platform:
        if any(arg.startswith(('--dart-define=SKIP_FIREBASE_INIT=', '--dart-define-from-file'))
               or arg == '--dart-define' for arg in command):
            raise ValueError('Release configuration failed: unchecked define files and Firebase skip flags are forbidden.')
        prepare(args.release_platform)
    payload = download()
    export_meta_native(payload)
    if args.release_platform == 'ios':
        app_id = payload.get('ADMOB_IOS_APP_ID', '')
        validate(app_id, payload.get('ADMOB_IOS_REWARDED_AD_UNIT_ID', ''))
        # Children, the shorebird run included, inherit it. ios/Flutter/Release.xcconfig reads it.
        os.environ['PRISM_ADMOB_IOS_APP_ID'] = app_id
    if Path(command[0]).name == 'shorebird':
        return shorebird_ota.run(command, args.release_platform, payload, defines, args.allow_storage_changes)
    return subprocess.run(command + defines(payload)).returncode


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        message = str(error) if isinstance(error, ValueError) else 'App configuration failed: required command or file unavailable.'
        print(message, file=sys.stderr)
        sys.exit(1)
