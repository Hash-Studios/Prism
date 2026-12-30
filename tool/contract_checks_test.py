"""Doc rules as tests: Functions secrets and env keys, .env.example, no OTA wording. No network."""

import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
MAKEFILE = (ROOT / 'Makefile').read_text(encoding='utf-8')

# Secrets that code reads but Makefile FUNCTIONS_SECRETS does not list (the X and Telegram posting secrets), so
# `make functions-secrets-sync` does not sync them. Add a name to the Makefile list, then remove it here.
SECRETS_NOT_IN_MAKEFILE = {
    'SOCIAL_TELEGRAM_BOT_TOKEN', 'SOCIAL_TELEGRAM_OWNER_CHAT_ID',
    'X_ACCESS_SECRET', 'X_ACCESS_TOKEN', 'X_API_KEY', 'X_API_SECRET',
}
# Env reads that need no Makefile entry.
ENV_EXEMPT = {
    # Set by Firebase or the emulator.
    'GCLOUD_PROJECT', 'FIREBASE_CONFIG', 'FUNCTIONS_EMULATOR', 'K_SERVICE', 'K_REVISION', 'FUNCTION_TARGET',
    'EVENTARC_CLOUD_EVENT_SOURCE', 'FIRESTORE_EMULATOR_HOST',
    # Optional overrides. Each read has a default or skips the feature when unset.
    'AI_WORKER_BASE_URL', 'STUDIO_WORKER_BASE_URL', 'REVENUECAT_API_BASE', 'REWARDED_AD_LEGACY_UNTIL',
    'CONTENT_REPORT_WEBHOOK_URL',
}
# Flags that only a developer sets on a local run, so .env.example does not list them.
DEV_ONLY_ENV = re.compile(r'^(PRISM_LOCAL_QA|PRISM_PERF_AUTODRIVE|PRISM_SEASON_DATE|AI_STYLE_SAMPLES_LOCAL|'
                          r'WRAPPED_QA_OPEN|PLACE_QA_OPEN|META_ADS_QA_ON|NAMELESS_SESSION|CREATOR_STATS_EMULATOR|SKIP_FIREBASE_INIT)')
OTA_WORDS = re.compile(r'shorebird|over-the-air|code push|ota patch', re.IGNORECASE)


def makefile_list(name):
    match = re.search(rf'^{name} \?=((?:.*\\\n)*.*)$', MAKEFILE, re.MULTILINE)
    return set(match.group(1).replace('\\\n', ' ').split())


def function_sources():
    for path in sorted((ROOT / 'functions/src').rglob('*.ts')):
        parts = path.relative_to(ROOT / 'functions/src').parts
        if '__tests__' not in parts and 'scripts' not in parts:
            yield path.read_text(encoding='utf-8')


class ContractChecksTest(unittest.TestCase):
    def test_every_defined_secret_is_in_makefile_functions_secrets(self):
        listed = makefile_list('FUNCTIONS_SECRETS')
        used = {n for s in function_sources() for n in re.findall(r'defineSecret\(\s*["\']([A-Z0-9_]+)', s)}
        self.assertEqual(sorted(used - listed - SECRETS_NOT_IN_MAKEFILE), [])
        # Shrink the known set once the Makefile lists a name.
        self.assertEqual(sorted(SECRETS_NOT_IN_MAKEFILE & listed), [])

    def test_every_env_read_is_listed_or_exempt(self):
        listed = makefile_list('FUNCTIONS_ENV_KEYS') | makefile_list('FUNCTIONS_SECRETS')
        used = {n for s in function_sources() for n in re.findall(r'process\.env\.([A-Z][A-Z0-9_]*)', s)}
        self.assertEqual(sorted(used - listed - ENV_EXEMPT), [])

    def test_dart_define_keys_are_in_env_example(self):
        source = (ROOT / 'lib/env/env.dart').read_text(encoding='utf-8')
        keys = set(re.findall(r"fromEnvironment\(\s*'([A-Z0-9_]+)'", source))
        example = {line.split('=')[0] for line in (ROOT / '.env.example').read_text().splitlines()
                   if '=' in line and not line.startswith('#')}
        missing = {k for k in keys if not DEV_ONLY_ENV.match(k)} - example
        self.assertEqual(sorted(missing), [])

    def test_user_facing_text_never_mentions_ota(self):
        files = [ROOT / 'CHANGELOG.md', *sorted((ROOT / 'metadata').rglob('*')),
                 *sorted((ROOT / 'web/app').rglob('*'))]
        hits = []
        for path in files:
            if path.is_file() and path.suffix in {'.md', '.txt', '.json', '.ts', '.tsx', '.mdx'}:
                for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
                    if OTA_WORDS.search(line):
                        hits.append(f'{path.relative_to(ROOT)}:{number}')
        # Messages only. @key metadata descriptions are for translators and never shown.
        arb = json.loads((ROOT / 'lib/l10n/app_en.arb').read_text(encoding='utf-8'))
        # The admin-only debug panel names Shorebird on purpose; no other message may.
        hits += [f'app_en.arb:{k}' for k, v in arb.items()
                 if not k.startswith(('@', 'debug')) and isinstance(v, str) and OTA_WORDS.search(v)]
        self.assertEqual(hits, [])


if __name__ == '__main__':
    unittest.main()
