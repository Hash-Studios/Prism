"""Behavioral release-tool fixtures. No network, credentials, signing or builds."""

import json
import base64
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
RUNNER = ROOT / 'tool/flutter_with_doppler.py'
PREPARE = ROOT / 'tool/prepare_release_firebase.py'
APP = 'com.hash.prism'
SENDER = '123456789012'
API_KEY = 'AIza' + 'x' * 35
IOS_ADMOB_APP = 'ca-app-pub-1234567890123456~1234567890'
IOS_ADMOB_UNIT = 'ca-app-pub-1234567890123456/1234567890'


def android_config():
    return {
        'project_info': {'project_id': 'prism-wallpapers', 'project_number': SENDER,
                         'storage_bucket': 'prism-wallpapers.firebasestorage.app'},
        'client': [{'client_info': {'mobilesdk_app_id': f'1:{SENDER}:android:abcdef0123456789',
                                    'android_client_info': {'package_name': APP}},
                    'api_key': [{'current_key': API_KEY}]}],
    }


def ios_config():
    return {'PROJECT_ID': 'prism-wallpapers', 'GCM_SENDER_ID': SENDER,
            'STORAGE_BUCKET': 'prism-wallpapers.appspot.com', 'BUNDLE_ID': APP,
            'GOOGLE_APP_ID': f'1:{SENDER}:ios:abcdef0123456789', 'API_KEY': API_KEY,
            'CLIENT_ID': 'fixture.apps.googleusercontent.com'}


class ReleaseFixture:
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='prism-release-test-')
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name)
        (self.work / 'bin').mkdir()
        self.env = {**os.environ, 'PATH': f'{self.work}/bin:{os.environ["PATH"]}',
                    'DOPPLER_PROJECT': 'prism', 'DOPPLER_CONFIG': 'prd',
                    'DOPPLER_TOKEN': 'fixture-service-token',
                    'CAPTURE': str(self.work / 'argv.json'),
                    'PAYLOAD': str(self.work / 'doppler.json')}
        for key in list(self.env):
            if key.startswith(('SENTRY_', 'PRISM_META_')) or key == 'IOS_GOOGLE_SERVICE_INFO_PLIST':
                self.env.pop(key)
        self.values = {'GH_USERNAME': 'owner', 'R2_PREVIEW_BASE_URL': 'https://images.example.com',
                       'GH_TOKEN': 'server-github', 'SENTRY_AUTH_TOKEN': 'server-sentry',
                       'R2_ACCESS_KEY_ID': 'server-access', 'R2_SECRET_ACCESS_KEY': 'server-secret',
                       'R2_PRIVATE_BUCKET': 'server-private', 'FIREBASE_SECRET': 'server-firebase',
                       'UNKNOWN_FUTURE_SECRET': 'server-future', 'SKIP_FIREBASE_INIT': 'true'}
        self.write_payload()
        self.executable('doppler', '''#!/usr/bin/env python3
import os, pathlib, sys
if os.environ.get('DOPPLER_FAIL'):
    print('untrusted credential output', file=sys.stderr)
    sys.exit(int(os.environ['DOPPLER_FAIL']))
sys.stdout.write(pathlib.Path(os.environ['PAYLOAD']).read_text())
''')
        self.executable('flutter', '''#!/usr/bin/env python3
import json, os, pathlib, sys
if sys.argv[1:2] == ['config']:
    sys.exit(0)
pathlib.Path(os.environ['CAPTURE']).write_text(json.dumps(sys.argv[1:]))
pathlib.Path(os.environ['CAPTURE'] + '.env').write_text(os.environ.get('PRISM_ADMOB_IOS_APP_ID', ''))
pathlib.Path(os.environ['CAPTURE'] + '.meta').write_text(json.dumps({k: v for k, v in os.environ.items() if k.startswith('PRISM_META_')}))
sys.exit(int(os.environ.get('FLUTTER_EXIT', '0')))
''')

    def executable(self, name, source):
        path = self.work / 'bin' / name
        path.write_text(source)
        path.chmod(0o755)

    def write_payload(self):
        Path(self.env['PAYLOAD']).write_text(json.dumps(self.values))

    def run_tool(self, *args):
        return subprocess.run(args, cwd=self.work, env=self.env, capture_output=True, text=True)

    def native(self, platform):
        if platform == 'ios':
            self.values.update(ADMOB_IOS_APP_ID=IOS_ADMOB_APP, ADMOB_IOS_REWARDED_AD_UNIT_ID=IOS_ADMOB_UNIT)
            self.write_payload()
        path = self.work / ('android/app/google-services.json' if platform == 'android'
                            else 'ios/Runner/GoogleService-Info.plist')
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(json.dumps(android_config()).encode() if platform == 'android'
                         else plistlib.dumps(ios_config()))
        return path


class ReleaseToolsTest(ReleaseFixture, unittest.TestCase):
    def test_ios_release_requires_non_android_non_sample_admob_ids(self):
        self.native('ios')
        for key, values in (
            ('ADMOB_IOS_APP_ID', ('', 'ca-app-pub-4649644680694757~6175744196',
                                  'ca-app-pub-3940256099942544~1458002511', 'malformed')),
            ('ADMOB_IOS_REWARDED_AD_UNIT_ID', ('', 'ca-app-pub-4649644680694757/3358009164',
                                               'ca-app-pub-3940256099942544/1712485313', 'malformed')),
        ):
            original = self.values[key]
            for value in values:
                with self.subTest(key=key, value=value):
                    self.values[key] = value
                    self.write_payload()
                    result = self.run_tool('python3', str(RUNNER), '--release-platform', 'ios',
                                           '--', 'flutter', 'build', 'ipa')
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn('AdMob', result.stderr)
                    self.assertFalse(Path(self.env['CAPTURE']).exists())
            self.values[key] = original
        self.write_payload()
        result = self.run_tool('python3', str(RUNNER), '--release-platform', 'ios',
                               '--', 'flutter', 'build', 'ipa')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(Path(self.env['CAPTURE'] + '.env').read_text(), IOS_ADMOB_APP)
        self.assertIn('--dart-define=ADMOB_IOS_REWARDED_AD_UNIT_ID=' + IOS_ADMOB_UNIT,
                      json.loads(Path(self.env['CAPTURE']).read_text()))

    def test_meta_native_config_is_exported_to_native_builds_and_kept_out_of_defines(self):
        self.values.update(META_APP_ID='1234567890', META_CLIENT_TOKEN='fixture-client-token', META_DISPLAY_NAME='Prism')
        self.write_payload()
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'build', 'apk')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(Path(self.env['CAPTURE'] + '.meta').read_text()), {
            'PRISM_META_APP_ID': '1234567890', 'PRISM_META_CLIENT_TOKEN': 'fixture-client-token',
            'PRISM_META_DISPLAY_NAME': 'Prism'})
        argv = Path(self.env['CAPTURE']).read_text()
        self.assertIn('--dart-define=META_APP_ID=1234567890', argv)
        self.assertIn('--dart-define=META_NATIVE_CONFIGURED=true', argv)
        self.assertNotIn('fixture-client-token', argv)
        self.assertNotIn('fixture-client-token', result.stdout + result.stderr)

        # META_APP_ID alone (Instagram Stories sharing) must not tell Dart that the Meta SDK can start.
        self.values.update(META_CLIENT_TOKEN='')
        self.write_payload()
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'build', 'apk')
        self.assertEqual(result.returncode, 0, result.stderr)
        argv = Path(self.env['CAPTURE']).read_text()
        self.assertIn('--dart-define=META_APP_ID=1234567890', argv)
        self.assertNotIn('META_NATIVE_CONFIGURED', argv)

        self.values.update(META_APP_ID='', META_CLIENT_TOKEN='', META_DISPLAY_NAME='')
        self.write_payload()
        self.env['PRISM_META_APP_ID'] = '42'
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'build', 'apk')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(Path(self.env['CAPTURE'] + '.meta').read_text()), {'PRISM_META_APP_ID': '42'})
        self.assertNotIn('META_NATIVE_CONFIGURED', Path(self.env['CAPTURE']).read_text())

        # QA: placeholder values kept in the shell count as native config.
        self.env['PRISM_META_CLIENT_TOKEN'] = 'qa-client-token'
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'build', 'apk')
        self.assertEqual(result.returncode, 0, result.stderr)
        argv = Path(self.env['CAPTURE']).read_text()
        self.assertIn('--dart-define=META_NATIVE_CONFIGURED=true', argv)
        self.assertNotIn('qa-client-token', argv)
        self.env.pop('PRISM_META_APP_ID')
        self.env.pop('PRISM_META_CLIENT_TOKEN')

        Path(self.env['CAPTURE']).unlink()
        for value in ('$(SRCROOT)', 'line\nbreak'):
            with self.subTest(value=value):
                self.values['META_CLIENT_TOKEN'] = value
                self.write_payload()
                result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'build', 'apk')
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(Path(self.env['CAPTURE']).exists())

    def test_native_release_guard_checks_encoded_defines(self):
        guard = ROOT / 'tool/check_ios_admob.py'
        self.env.update(CONFIGURATION='Release', ADMOB_IOS_APP_ID=IOS_ADMOB_APP)
        encoded = base64.b64encode(f'ADMOB_IOS_REWARDED_AD_UNIT_ID={IOS_ADMOB_UNIT}'.encode()).decode()
        for app_id, defines, success in (
            (IOS_ADMOB_APP, encoded, True),
            ('', encoded, False),
            ('ca-app-pub-4649644680694757~6175744196', encoded, False),
            (IOS_ADMOB_APP, '', False),
            (IOS_ADMOB_APP, encoded + ',' + encoded, False),
        ):
            self.env.update(ADMOB_IOS_APP_ID=app_id, DART_DEFINES=defines)
            result = self.run_tool('python3', str(guard))
            self.assertEqual(result.returncode == 0, success, result.stderr)
        self.env['CONFIGURATION'] = 'Debug'
        self.assertEqual(self.run_tool('python3', str(guard)).returncode, 0)

    def test_exact_argv_and_no_execution_or_credentials(self):
        dangerous = ' spaced "double" \'single\' = \\ $(touch OWNED) `touch ALSO_OWNED`; & | > * ?\nnext'
        self.values['PEXELS_API_KEY'] = dangerous
        self.env['SENTRY_RELEASE'] = dangerous
        self.write_payload()
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'build', 'ipa', '--release')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(Path(self.env['CAPTURE']).read_text()), [
            'build', 'ipa', '--release', '--dart-define=GH_USERNAME=owner',
            '--dart-define=R2_PREVIEW_BASE_URL=https://images.example.com',
            '--dart-define=PEXELS_API_KEY=' + dangerous, '--dart-define=SENTRY_RELEASE=' + dangerous])
        self.assertFalse((self.work / 'OWNED').exists())
        self.assertFalse((self.work / 'ALSO_OWNED').exists())
        self.assertEqual(result.stdout + result.stderr, '')

    def test_download_failure_prevents_flutter_and_preserves_exit(self):
        self.env['DOPPLER_FAIL'] = '23'
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'run')
        self.assertEqual(result.returncode, 23)
        self.assertFalse(Path(self.env['CAPTURE']).exists())
        self.assertNotIn('untrusted credential output', result.stdout + result.stderr)

    def test_flutter_failure_preserved(self):
        self.env['FLUTTER_EXIT'] = '37'
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'run')
        self.assertEqual(result.returncode, 37)

    def test_malformed_payload_prevents_flutter_without_logging_payload(self):
        Path(self.env['PAYLOAD']).write_text('server-secret invalid JSON')
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'run')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(Path(self.env['CAPTURE']).exists())
        self.assertNotIn('server-secret', result.stdout + result.stderr)

    def test_doppler_check_skips_local_only_qa_keys(self):
        env_keys = set(re.findall(r"String\.fromEnvironment\('([^']+)'", (ROOT / 'lib/env/env.dart').read_text()))
        shipping = sorted(env_keys - {'PRISM_LOCAL_QA_USER', 'PRISM_LOCAL_QA_CERTIFICATE'})
        self.executable('doppler', '''#!/bin/sh
cat "$PAYLOAD"
''')
        for keys, ok in ((shipping, True), (shipping[1:], False)):
            with self.subTest(ok=ok):
                Path(self.env['PAYLOAD']).write_text(''.join(f'{key}=x\n' for key in keys))
                result = subprocess.run(['bash', str(ROOT / 'tool/doppler_check.sh')], cwd=ROOT, env=self.env,
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode == 0, ok, result.stdout)
                if not ok:
                    self.assertIn(f'missing key in Doppler config: {shipping[0]}', result.stdout)

    def test_allowlist_tracks_shipping_env_keys(self):
        # Bool debug switches and these exact local-only strings do not ship.
        # Do not exclude a prefix: a new Env string must be classified explicitly.
        env_keys = set(re.findall(r"String\.fromEnvironment\('([^']+)'", (ROOT / 'lib/env/env.dart').read_text()))
        local_only_keys = {'PRISM_LOCAL_QA_USER', 'PRISM_LOCAL_QA_CERTIFICATE'}
        self.assertTrue(local_only_keys <= env_keys)
        self.values = {key: 'fixture' for key in env_keys}
        self.write_payload()
        result = self.run_tool('python3', str(RUNNER), '--', 'flutter', 'run')
        self.assertEqual(result.returncode, 0, result.stderr)
        argv = json.loads(Path(self.env['CAPTURE']).read_text())
        self.assertEqual({arg.split('=', 2)[1] for arg in argv[1:]}, env_keys - local_only_keys)

    def test_release_never_forwards_local_qa_or_unknown_doppler_keys(self):
        self.values.update({
            'PRISM_LOCAL_QA': 'true',
            'PRISM_LOCAL_QA_USER': 'creator',
            'PRISM_LOCAL_QA_CERTIFICATE': 'fixture-certificate',
            'PRISM_LOCAL_QA_FUTURE': 'future-local-value',
        })
        self.write_payload()
        for platform in ('android', 'ios'):
            with self.subTest(platform=platform):
                self.native(platform)
                result = self.run_tool('python3', str(RUNNER), '--release-platform', platform,
                                       '--', 'flutter', 'build', '--release')
                self.assertEqual(result.returncode, 0, result.stderr)
                expected = [
                    'build', '--release', '--dart-define=GH_USERNAME=owner',
                    '--dart-define=R2_PREVIEW_BASE_URL=https://images.example.com']
                if platform == 'ios':
                    expected.append(f'--dart-define=ADMOB_IOS_REWARDED_AD_UNIT_ID={IOS_ADMOB_UNIT}')
                self.assertEqual(json.loads(Path(self.env['CAPTURE']).read_text()), expected)

    def test_release_missing_config_stops_before_flutter(self):
        for platform in ('android', 'ios'):
            with self.subTest(platform=platform):
                result = self.run_tool('python3', str(RUNNER), '--release-platform', platform,
                                       '--', 'flutter', 'build', 'ipa', '--release')
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(Path(self.env['CAPTURE']).exists())

    def test_native_config_derives_options_for_selected_platform(self):
        for platform in ('android', 'ios'):
            with self.subTest(platform=platform):
                self.native(platform)
                result = self.run_tool('python3', str(RUNNER), '--release-platform', platform,
                                       '--', 'flutter', 'build', 'ipa', '--release')
                self.assertEqual(result.returncode, 0, result.stderr)
                options = (self.work / 'lib/firebase_options.dart').read_text()
                self.assertIn(f'appId: \'1:{SENDER}:{platform}:abcdef0123456789\'', options)
                self.assertIn("projectId: 'prism-wallpapers'", options)
                enum = {'android': 'android', 'ios': 'iOS'}[platform]
                self.assertIn(f'defaultTargetPlatform == TargetPlatform.{enum})', options)
                self.assertIn(f'return {platform};', options)
                self.assertIn(f'static const FirebaseOptions {platform} = FirebaseOptions(', options)
                self.assertIn(f"throw UnsupportedError('Firebase configuration was prepared only for {platform}.');",
                              options)
                fields = re.findall(r'^    (\w+): ', options, re.MULTILINE)
                expected_fields = ['apiKey', 'appId', 'messagingSenderId', 'projectId', 'storageBucket']
                if platform == 'ios':
                    expected_fields += ['iosBundleId', 'iosClientId']
                self.assertCountEqual(fields, expected_fields)
                self.assertIn(f"apiKey: '{API_KEY}'", options)
                self.assertNotIn('SKIP_FIREBASE_INIT', ' '.join(json.loads(Path(self.env['CAPTURE']).read_text())))
                self.assertNotIn(API_KEY, result.stdout + result.stderr)

    def test_invalid_native_config_never_builds(self):
        mutations = [('PROJECT_ID', 'other-project'), ('BUNDLE_ID', 'other.bundle'),
                     ('GOOGLE_APP_ID', f'1:{SENDER}:android:abcdef0123456789'),
                     ('GOOGLE_APP_ID', '1:000000000000:ios:0000000000000000'),
                     ('API_KEY', ''), ('GCM_SENDER_ID', 'wrong'), ('STORAGE_BUCKET', 'other.appspot.com')]
        path = self.native('ios')
        for key, value in mutations:
            with self.subTest(key=key, value=value):
                data = ios_config()
                data[key] = value
                path.write_bytes(plistlib.dumps(data))
                result = self.run_tool('python3', str(RUNNER), '--release-platform', 'ios',
                                       '--', 'flutter', 'build', 'ipa')
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(Path(self.env['CAPTURE']).exists())
                self.assertNotIn(API_KEY, result.stdout + result.stderr)

    def test_android_rejects_wrong_package_and_project_and_app_platform(self):
        path = self.native('android')
        for mutation in ('package', 'project', 'platform', 'missing-key'):
            data = android_config()
            if mutation == 'package':
                data['client'][0]['client_info']['android_client_info']['package_name'] = 'other.app'
            elif mutation == 'project':
                data['project_info']['project_id'] = 'other-project'
            elif mutation == 'platform':
                data['client'][0]['client_info']['mobilesdk_app_id'] = f'1:{SENDER}:ios:abcdef0123456789'
            else:
                data['client'][0]['api_key'] = []
            path.write_text(json.dumps(data))
            result = self.run_tool('python3', str(RUNNER), '--release-platform', 'android',
                                   '--', 'flutter', 'build', 'appbundle')
            self.assertNotEqual(result.returncode, 0, mutation)
            self.assertFalse(Path(self.env['CAPTURE']).exists())

    def test_release_rejects_skip_or_unchecked_define_files(self):
        self.native('ios')
        for arguments in (['--dart-define=SKIP_FIREBASE_INIT=true'], ['--dart-define-from-file=unsafe.json'],
                          ['--dart-define', 'SKIP_FIREBASE_INIT=true']):
            result = self.run_tool('python3', str(RUNNER), '--release-platform', 'ios', '--',
                                   'flutter', 'build', 'ipa', *arguments)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(Path(self.env['CAPTURE']).exists())

    def test_ios_new_secret_prerequisite_and_android_existing_doppler_key(self):
        result = self.run_tool('python3', str(PREPARE), 'ios', '--from-environment')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('IOS_GOOGLE_SERVICE_INFO_PLIST', result.stderr)
        self.env['IOS_GOOGLE_SERVICE_INFO_PLIST'] = plistlib.dumps(ios_config()).decode()
        result = self.run_tool('python3', str(PREPARE), 'ios', '--from-environment')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(plistlib.loads((self.work / 'ios/Runner/GoogleService-Info.plist').read_bytes()), ios_config())
        Path(self.env['PAYLOAD']).write_text(json.dumps(android_config()))
        result = self.run_tool('python3', str(PREPARE), 'android', '--from-doppler')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads((self.work / 'android/app/google-services.json').read_text()), android_config())

    def test_make_run_uses_same_safe_protocol_without_echoing_defines(self):
        shutil.copy(ROOT / 'Makefile', self.work)
        (self.work / 'tool').symlink_to(ROOT / 'tool', target_is_directory=True)
        self.values['PEXELS_API_KEY'] = 'quotes " \' spaces = \\ $(touch OWNED); &'
        self.env['SENTRY_RELEASE'] = self.values['PEXELS_API_KEY']
        self.write_payload()
        result = self.run_tool('make', '-o', 'doppler-check', 'run', 'CI=true', 'ANDROID_JAVA_HOME=',
                               'FIREBASE_RUN_ARG=', 'DOPPLER_CONFIG=prd')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('--dart-define=PEXELS_API_KEY=' + self.values['PEXELS_API_KEY'],
                      json.loads(Path(self.env['CAPTURE']).read_text()))
        self.assertIn('--dart-define=SENTRY_RELEASE=' + self.env['SENTRY_RELEASE'],
                      json.loads(Path(self.env['CAPTURE']).read_text()))
        self.assertNotIn(self.values['PEXELS_API_KEY'], result.stdout + result.stderr)
        self.assertFalse((self.work / 'OWNED').exists())


class SentryUploadTest(ReleaseFixture, unittest.TestCase):
    def test_upload_uses_recorded_environment_project_and_preserves_override(self):
        self.env.update(SENTRY_AUTH_TOKEN='fixture-token', SENTRY_ORG='fixture-org',
                        SENTRY_ENV='staging', SENTRY_PROJECT='')
        self.executable('doppler', """#!/usr/bin/env python3
import sys
print({'SENTRY_PROJECT': 'generic-project', 'SENTRY_PROJECT_STAGING': 'staging-project',
       'SENTRY_PROJECT_PRODUCTION': 'production-project'}.get(sys.argv[3], ''))
""")
        self.executable('dart', """#!/usr/bin/env python3
import os, pathlib
pathlib.Path(os.environ['CAPTURE']).write_text(os.environ['SENTRY_PROJECT'])
""")
        for environment, override, expected in (
            ('staging', '', 'staging-project'),
            ('production', '', 'production-project'),
            ('', '', 'generic-project'),
            ('staging', 'explicit-project', 'explicit-project'),
        ):
            with self.subTest(environment=environment, override=override):
                self.env.update(SENTRY_ENV=environment, SENTRY_PROJECT=override)
                result = self.run_tool('bash', str(ROOT / 'tool/sentry_upload.sh'))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(Path(self.env['CAPTURE']).read_text(), expected)


class FunctionsEnvTest(ReleaseFixture, unittest.TestCase):
    def setUp(self):
        super().setUp()
        (self.work / 'functions').mkdir()
        self.out = self.work / 'functions/.env'

    def make(self, target, *args):
        return self.run_tool('make', '-s', '-f', str(ROOT / 'Makefile'), target, *args)

    def assert_production_default(self):
        result = self.make('functions-env', 'FUNCTIONS_ENV_KEYS=')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.out.read_text(), 'COIN_PACKS_ALLOW_SANDBOX=false\n')

    def test_production_default_is_sandbox_off(self):
        self.assert_production_default()

    def test_inherited_environment_cannot_turn_it_on(self):
        self.env.update(COIN_PACKS_ALLOW_SANDBOX='true', MAKEFLAGS='-e')
        self.assert_production_default()

    def test_sandbox_proof_deploy_can_turn_it_on(self):
        result = self.make('functions-env', 'FUNCTIONS_ENV_KEYS=', 'COIN_PACKS_ALLOW_SANDBOX=true')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.out.read_text(), 'COIN_PACKS_ALLOW_SANDBOX=true\n')

    def test_any_other_value_stops_before_writing(self):
        for value in ('yes', '"true"', '', 'True'):
            with self.subTest(value=value):
                result = self.make('functions-env', 'FUNCTIONS_ENV_KEYS=', f'COIN_PACKS_ALLOW_SANDBOX={value}')
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(self.out.exists())

    def test_sandbox_proof_file_is_overwritten_by_normal_release(self):
        self.out.write_text('COIN_PACKS_ALLOW_SANDBOX=true\n')
        self.env['FUNCTIONS_ENV_FILE'] = str(self.work / 'alternate')
        self.assert_production_default()

    def test_missing_doppler_value_keeps_existing_env(self):
        self.executable('doppler', '#!/bin/sh\nexit 0\n')
        self.out.write_text('GH_USERNAME=previous\n')
        result = self.make('functions-env', 'FUNCTIONS_ENV_KEYS=GH_USERNAME')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.out.read_text(), 'GH_USERNAME=previous\n')
        self.assertEqual(list(self.out.parent.iterdir()), [self.out])

    def test_failed_doppler_read_keeps_diagnostics_private(self):
        self.env['DOPPLER_FAIL'] = '23'
        for target in ('functions-env', 'functions-secrets-sync'):
            result = self.make(target, 'FUNCTIONS_ENV_KEYS=GH_USERNAME', 'FUNCTIONS_SECRETS=REVENUECAT_WEBHOOK_AUTH')
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn('untrusted credential output', result.stdout + result.stderr)

    def test_secret_sync_uses_stdin_and_does_not_repeat_cli_diagnostics(self):
        self.executable('doppler', '#!/bin/sh\nprintf %s fixture-input\n')
        self.executable('firebase', """#!/usr/bin/env python3
import os, sys
if sys.stdin.read() != 'fixture-input' or '--data-file=-' not in sys.argv or 'fixture-input' in sys.argv:
    sys.exit(19)
if os.environ.get('FAIL_SYNC'):
    sys.stderr.write('fixture-input')
    sys.exit(23)
""")
        for fail in ('', '1'):
            self.env['FAIL_SYNC'] = fail
            result = self.make('functions-secrets-sync', 'FUNCTIONS_SECRETS=REVENUECAT_WEBHOOK_AUTH')
            self.assertEqual(result.returncode == 0, not fail)
            self.assertNotIn('fixture-input', result.stdout + result.stderr)

    def test_secrets_print_lists_names_without_downloading_values(self):
        self.executable('doppler', """#!/bin/sh
case " $* " in
  *' --only-names '*) echo EXAMPLE_KEY ;;
  *) printf 'EXAMPLE_KEY="line one\\nprivate fixture line"\\n' ;;
esac
""")
        result = self.make('secrets-print')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('EXAMPLE_KEY', result.stdout)
        self.assertNotIn('private fixture line', result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
