"""Runs .githooks/pre-push in a temp git repo. npx and npm are stubs; node is real. No network."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

HOOK = Path(__file__).resolve().parents[1] / '.githooks/pre-push'

# Stands in for `npx tsc --outDir DIR`: emits one compiled test that reads repo files relative to itself, as
# creatorFundSources, liveVideo, wallLive and wrapped do.
NPX = r'''#!/usr/bin/env bash
out="$3"
mkdir -p "$out/__tests__"
cat > "$out/__tests__/reads.test.js" <<'EOF'
const {readFileSync} = require("node:fs");
const {join} = require("node:path");
require("node:test")("reads files beside functions/", () => {
  for (const name of ["firestore.rules", "firestore.indexes.json", "test/fixtures/live/p.mp4", "lib/a.dart"]) {
    readFileSync(join(__dirname, "../../..", name));
  }
});
EOF
'''


@unittest.skipUnless(shutil.which('node'), 'node is not installed')
class PrePushHookTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = Path(self.tmp.name) / 'repo'
        bin_dir = Path(self.tmp.name) / 'bin'
        bin_dir.mkdir()
        for name, body in (('npx', NPX), ('npm', '#!/usr/bin/env bash\nexit 0\n')):
            (bin_dir / name).write_text(body)
            (bin_dir / name).chmod(0o755)
        self.env = {**os.environ, 'PATH': f'{bin_dir}{os.pathsep}{os.environ["PATH"]}'}
        self.env.pop('SKIP_PRE_PUSH', None)
        for path in ('firestore.rules', 'firestore.indexes.json', 'test/fixtures/live/p.mp4', 'lib/a.dart',
                     'functions/src/a.ts', 'functions/node_modules/.keep'):
            (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / path).write_text('x\n')
        self.git('init', '-q')
        self.git('add', '-A')
        self.git('commit', '-qm', 'base')
        self.git('update-ref', 'refs/remotes/origin/master', 'HEAD')
        (self.repo / 'functions/src/a.ts').write_text('y\n')
        self.git('commit', '-qam', 'change functions')

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@t', *args], cwd=self.repo, check=True,
                       env=self.env)

    def test_functions_tests_read_repo_files_beside_functions(self):
        result = subprocess.run(['bash', str(HOOK)], cwd=self.repo, env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('functions changed', result.stdout)


if __name__ == '__main__':
    unittest.main()
