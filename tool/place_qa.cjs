#!/usr/bin/env node
/*
 * Prism Place local QA. ADMIN SEEDED bots on local emulators. Not device proof.
 *
 * Command order (every command takes --root /tmp/prism-place-qa[...] and --project demo-prism):
 *   preflight                                   checks ports and prerequisites; starts nothing
 *   prepare                                     writes the runtime under /tmp/prism-place-qa*
 *   emulators                                   separate shell; runs until Ctrl-C
 *   serve                                       separate shell; fixture HTTPS on 19375, serves public/
 *   seed                                        backdated users, usersv2, profiles, opens the canvas
 *   draw [--count N] [--delay MS]               bots place pixels through the real placePixel callable
 *   snapshot [--hours-ago N]                    compacts now into a snapshot labelled N hours ago
 *   grief                                       qa-creator-a paints black over x 30..49, y 100..119
 *   place-as --user UID --x X --y Y --colour C  one real placement for a seeded uid, prints the reply
 *   tick                                        runPlaceTick(now)
 *   end                                         ends the canvas, freezes it, checks the final wall
 *   evidence                                    prints a JSON summary
 *   build-ios | build-apk --user viewer|creator|admin|guest
 *
 * Seams, installed by installPlaceSeams() in functions/index.cjs and by loadBackend():
 *   placeIo.enabled      -> true    stands in for Remote Config prism_place_enabled
 *   placeIo.pushEnabled  -> false   no push in QA
 *   placeIo.notify       -> false   no push in QA
 *   placeIo.upload       -> writes <runtime>/public/<object>, returns https://localhost:19375/<object>
 *   placeIo.account      stays real and reads the Auth emulator
 *
 * ADMIN SEEDED bot shortcut: after each bot or grief placement, draw and grief set that uid's
 * placeUsers/<week>_<uid>.nextAtMs to 0 with the admin SDK, so a time-lapse can fill the canvas.
 * The simulator user's cooldown stays real: place-as never resets it.
 */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const net = require('node:net');
const https = require('node:https');
const cp = require('node:child_process');
const assert = require('node:assert/strict');
const {PROJECT, PORTS, guardEnvironment} = require('./weekly_challenge_qa/backend.cjs');
const repo = path.resolve(__dirname, '..');
const guardDir = path.join(__dirname, 'weekly_challenge_qa');
const COMMANDS = ['preflight', 'prepare', 'emulators', 'serve', 'seed', 'draw', 'snapshot', 'grief', 'place-as',
  'tick', 'end', 'evidence', 'build-apk', 'build-ios'];
const args = process.argv.slice(2);
const command = args.shift();
if (!COMMANDS.includes(command)) throw Error(`Commands: ${COMMANDS.join(', ')}`);
const BUILD_USERS = ['viewer', 'creator', 'admin', 'guest'];
const OPTIONS = {draw: ['count', 'delay'], snapshot: ['hours-ago'], 'place-as': ['user', 'x', 'y', 'colour'],
  'build-apk': ['user'], 'build-ios': ['user']};
let runtime = '/tmp/prism-place-qa';
const opts = {};
while (args.length) {
  const option = args.shift();
  const value = args.shift();
  if (option === '--root' && value) runtime = path.resolve(value);
  else if (option === '--project' && value === PROJECT) continue;
  else if (option.startsWith('--') && value !== undefined && (OPTIONS[command] ?? []).includes(option.slice(2))) {
    opts[option.slice(2)] = value;
  } else {
    throw Error('Use COMMAND [--root /tmp/prism-place-qa] [--project demo-prism] plus the options that command documents; refusing other projects/options');
  }
}
if (!/^\/tmp\/prism-place-qa[^/]*$/.test(runtime)) throw Error('Runtime must be /tmp/prism-place-qa*');

const PASSWORD = 'local-demo-only-password';
const PREVIEW_BASE = 'https://localhost:19375';
const SYNTHETIC_KEY = 'AIzaSy000000000000000000000000000000000';
const ANDROID_CONFIG = {project_info: {project_number: '1234567890', project_id: PROJECT, storage_bucket: `${PROJECT}.appspot.com`},
  client: [{client_info: {mobilesdk_app_id: '1:1234567890:android:0123456789abcdef', android_client_info: {package_name: 'com.hash.prism'}},
    api_key: [{current_key: SYNTHETIC_KEY}]}], configuration_version: '1'};
const IOS_CONFIG = `<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>API_KEY</key><string>${SYNTHETIC_KEY}</string><key>GCM_SENDER_ID</key><string>1234567890</string>
<key>GOOGLE_APP_ID</key><string>1:1234567890:ios:0123456789abcdef</string><key>PROJECT_ID</key><string>${PROJECT}</string><key>STORAGE_BUCKET</key><string>${PROJECT}.appspot.com</string>
<key>BUNDLE_ID</key><string>com.hash.prism</string><key>IS_ANALYTICS_ENABLED</key><false/>
<key>IS_GCM_ENABLED</key><false/><key>PLIST_VERSION</key><string>1</string></dict></plist>\n`;
const AUTH_URL = 'http://127.0.0.1:19371';
const FUNCTIONS_URL = 'http://127.0.0.1:19373';
const VIEWER = 'qa-viewer';
const CREATOR = 'qa-creator-a';
const ADMIN = 'qa-admin';
const BOTS = Array.from({length: 12}, (_, i) => `qa-bot-${i + 1}`);
const SEEDED = [VIEWER, CREATOR, ADMIN, ...BOTS];
const ACCOUNTS = [{uid: VIEWER, name: 'Riya QA'}, {uid: CREATOR, name: 'Ana QA'}, {uid: ADMIN, name: 'Mod QA'},
  ...BOTS.map((uid, i) => ({uid, name: `Bot ${i + 1} QA`}))];
const DAY_MS = 24 * 60 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
// Mirrors functions/src/place.ts. seed and draw assert these match the compiled module.
const PLACE_WIDTH = 90;
const PLACE_HEIGHT = 195;
const CANVAS_PIXELS = PLACE_WIDTH * PLACE_HEIGHT;
const GRIEF = {x0: 30, x1: 49, y0: 100, y1: 119, colour: 4};

function checkedPath(file, root) {
  const relative = path.relative(root, file);
  assert.ok(relative !== '..' && !relative.startsWith(`..${path.sep}`) && !path.isAbsolute(relative), 'Refusing outside path');
  for (let current = file; current !== root; current = path.dirname(current)) {
    try {
      assert.ok(!fs.lstatSync(current).isSymbolicLink(), `Refusing symlink path: ${current}`);
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
    }
  }
  return file;
}
function runtimeFile(name) {
  assert.ok(!fs.lstatSync(runtime).isSymbolicLink(), 'Refusing symlink runtime');
  assert.equal(fs.realpathSync(runtime), path.join(fs.realpathSync('/tmp'), path.basename(runtime)), 'Wrong runtime path');
  return checkedPath(path.resolve(runtime, name), runtime);
}
function write(name, value) { fs.writeFileSync(runtimeFile(name), typeof value === 'string' ? value : JSON.stringify(value, null, 2) + '\n'); }
function read(name) { return JSON.parse(fs.readFileSync(runtimeFile(name))); }
function readState() { return read('state.json'); }
function writeState(state) { write('state.json', state); }
function sha256(file) { return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex'); }
function run(binary, argv, options = {}) {
  const result = cp.spawnSync(binary, argv, {stdio: 'inherit', ...options});
  if (result.error || result.status !== 0) throw result.error || Error(`${binary} exited ${result.status}`);
}
// Like run(), but async: a SIGINT or SIGTERM to this process goes to the build child, Node waits for the child to exit,
// and the caller learns which signal arrived.
function runInterruptible(binary, argv, options = {}) {
  return new Promise((resolve, reject) => {
    const child = cp.spawn(binary, argv, {stdio: 'inherit', ...options});
    let interrupted = null;
    const forward = (signal) => { interrupted = signal; child.kill(signal); };
    for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, forward);
    const done = (error) => {
      for (const signal of ['SIGINT', 'SIGTERM']) process.off(signal, forward);
      if (error) reject(error); else resolve();
    };
    child.once('error', done);
    child.once('exit', (code, signal) => {
      if (interrupted) done(Error(`QA build interrupted by ${interrupted}`));
      else done(code === 0 ? null : Error(`${binary} exited ${code ?? signal}`));
    });
  });
}
function available(port) {
  return new Promise((resolve, reject) => {
    const server = net.createServer();
    server.once('error', () => reject(Error(`Port ${port} is busy. Stop the process that uses it.`)));
    server.listen(port, '127.0.0.1', () => server.close(resolve));
  });
}
function intOpt(name, fallback, min, max) {
  if (opts[name] === undefined) {
    if (fallback === undefined) throw Error(`--${name} is required`);
    return fallback;
  }
  const value = Number(opts[name]);
  if (!Number.isInteger(value) || value < min || value > max) throw Error(`--${name} must be an integer from ${min} to ${max}`);
  return value;
}
function validateAndroid(bytes) {
  assert.deepEqual(JSON.parse(bytes), ANDROID_CONFIG, 'Refusing non-synthetic Android config');
}
function validateIos(bytes) {
  assert.equal(bytes.toString('utf8'), IOS_CONFIG, 'Refusing non-synthetic iOS config');
}

/*
 * Seams for Prism Place. Source is embedded into functions/index.cjs with toString(), so it must stay self-contained.
 *   enabled, pushEnabled, notify: test values (see the header).
 *   upload: writes to <runtime>/public/<object> and returns the URL that serve answers on 19375.
 *   account is not replaced: it reads the Auth emulator.
 */
function installPlaceSeams(place, runtime) {
  const fs = require('node:fs');
  const path = require('node:path');
  const publicRoot = path.join(runtime, 'public');
  place.placeIo.enabled = async () => true;
  place.placeIo.pushEnabled = async () => false;
  place.placeIo.notify = async () => false;
  place.placeIo.upload = async (object, bytes) => {
    const parts = String(object).split('/');
    if (path.isAbsolute(object) || parts.some((part) => part === '' || part === '..')) throw Error(`place upload refuses ${object}`);
    const file = path.join(publicRoot, ...parts);
    if (path.relative(publicRoot, file).startsWith('..')) throw Error(`place upload refuses ${object}`);
    fs.mkdirSync(path.dirname(file), {recursive: true});
    fs.writeFileSync(file, bytes);
    return 'https://localhost:19375/' + object;
  };
  return place;
}

async function preflight() {
  guardEnvironment();
  const androidConfig = path.join(repo, 'android/app/google-services.json');
  if (fs.existsSync(androidConfig)) validateAndroid(fs.readFileSync(androidConfig));
  const iosConfig = path.join(repo, 'ios/Runner/GoogleService-Info.plist');
  if (fs.existsSync(iosConfig)) validateIos(fs.readFileSync(iosConfig));
  if (Number(process.versions.node.split('.')[0]) < 24) throw Error('Local QA requires Node 24 or newer.');
  console.log(`Local runtime Node ${process.versions.node}; production Functions target Node 24. Runtime parity is a separate gate.`);
  for (const port of [...PORTS, 19376, 19377, 19378, 19379]) await available(port);
  for (const file of ['functions/node_modules/firebase-admin/package.json', 'functions/node_modules/sharp/package.json',
    'functions/lib/place.js', 'functions/lib/economy.js', 'functions/lib/common.js',
    'firestore.rules', 'firestore.indexes.json',
    'tool/weekly_challenge_qa/backend.cjs', 'tool/weekly_challenge_qa/cli_network_guard.cjs',
    'tool/weekly_challenge_qa/AndroidManifest.xml']) {
    if (!fs.existsSync(path.join(repo, file))) throw Error(`Missing ${file}; run npm --prefix functions run build and install functions deps. No install is performed by this helper.`);
  }
  const versions = {firebase: ['--version'], openssl: ['version'], java: ['-version'], python3: ['--version']};
  for (const [binary, argv] of Object.entries(versions)) run(binary, argv);
  console.log('Ports free and local prerequisites found. No emulators started.');
}

async function prepare() {
  await preflight();
  fs.mkdirSync(runtime, {recursive: false, mode: 0o700}); // refuse stale or peer-owned directories
  fs.mkdirSync(path.join(runtime, 'public'));
  fs.mkdirSync(path.join(runtime, 'functions'));
  fs.cpSync(path.join(repo, 'functions/lib'), path.join(runtime, 'functions/lib'), {recursive: true});
  fs.symlinkSync(path.join(repo, 'functions/node_modules'), path.join(runtime, 'functions/node_modules'), 'dir');
  fs.copyFileSync(path.join(guardDir, 'backend.cjs'), path.join(runtime, 'backend.cjs'));
  fs.copyFileSync(path.join(repo, 'firestore.rules'), path.join(runtime, 'firestore.rules'));
  fs.copyFileSync(path.join(repo, 'firestore.indexes.json'), path.join(runtime, 'firestore.indexes.json'));
  write('functions/.env', `R2_PREVIEW_BASE_URL=${PREVIEW_BASE}\n`);
  write('functions/package.json', {name: 'prism-local-place-qa', private: true, main: 'index.cjs', engines: {node: '24'}});
  // The seams are embedded from this file, so the emulator and the script run the same code.
  write('functions/index.cjs', `'use strict';\nif (process.env.FUNCTIONS_EMULATOR !== 'true') throw Error('Emulator only');\n` +
    `const {guardEnvironment} = require('../backend.cjs');\nguardEnvironment();\n` +
    `const fs = require('node:fs');\nconst path = require('node:path');\nconst admin = require('firebase-admin');\n` +
    `if (admin.apps.length) throw Error('Refusing preinitialized Admin apps');\n` +
    `admin.initializeApp({projectId: '${PROJECT}', credential: admin.credential.cert({projectId: '${PROJECT}', ` +
    `clientEmail: 'local-qa@${PROJECT}.iam.gserviceaccount.com', privateKey: fs.readFileSync(path.join(__dirname, '../key.pem'), 'utf8')})});\n` +
    `// Same source as installPlaceSeams in tool/place_qa.cjs.\n${installPlaceSeams.toString()}\n` +
    `const place = require('./lib/place.js');\ninstallPlaceSeams(place, path.join(__dirname, '..'));\n` +
    `exports.placePixel = place.placePixel;\nexports.findMyPlacePixels = place.findMyPlacePixels;\nexports.rollbackPlaceArea = place.rollbackPlaceArea;\n`);
  write('firebase.json', {functions: [{source: 'functions', codebase: 'local-qa'}],
    firestore: {rules: 'firestore.rules', indexes: 'firestore.indexes.json'},
    emulators: {auth: {host: '127.0.0.1', port: 19371}, firestore: {host: '127.0.0.1', port: 19372, websocketPort: 19377},
      functions: {host: '127.0.0.1', port: 19373}, hub: {host: '127.0.0.1', port: 19374},
      eventarc: {host: '127.0.0.1', port: 19378}, tasks: {host: '127.0.0.1', port: 19379},
      ui: {enabled: false}, logging: {host: '127.0.0.1', port: 19376}, singleProjectMode: true}});
  run('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', path.join(runtime, 'key.pem'),
    '-out', path.join(runtime, 'cert.pem'), '-days', '7', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost']);
  fs.chmodSync(path.join(runtime, 'key.pem'), 0o600);
  run('openssl', ['x509', '-in', path.join(runtime, 'cert.pem'), '-outform', 'DER', '-out', path.join(runtime, 'cert.der')]);
  write('manifest.json', {project: PROJECT, runtime: fs.realpathSync(runtime),
    compiledSha256: sha256(path.join(runtime, 'functions/lib/place.js')),
    proof: 'ADMIN SEEDED Prism Place bots; local backend only', nodeVersion: process.versions.node,
    productionNodeTarget: '24', preparedAt: new Date().toISOString()});
  const certificate = fs.readFileSync(path.join(runtime, 'cert.der')).toString('base64');
  for (const name of BUILD_USERS) {
    write(`dart-defines-${name}.json`, {PRISM_LOCAL_QA: 'true', PRISM_LOCAL_QA_USER: name, PRISM_LOCAL_QA_CERTIFICATE: certificate,
      PLACE_QA_OPEN: 'true'});
  }
  // Synthetic native configuration is an explicit build input. Never overwrite a real file.
  fs.mkdirSync(path.join(runtime, 'native'));
  write('native/google-services.json', ANDROID_CONFIG);
  write('native/GoogleService-Info.plist', IOS_CONFIG);
  run('python3', ['-c', `import plistlib,sys
from pathlib import Path
p=plistlib.loads(Path(sys.argv[1]).read_bytes())
p['FirebaseAnalyticsCollectionEnabled']=False
p['FIREBASE_ANALYTICS_COLLECTION_DEACTIVATED']=True
p['FirebaseMessagingAutoInitEnabled']=False
p['FirebaseAppDelegateProxyEnabled']=False
p['NSAppTransportSecurity']={'NSAllowsLocalNetworking':True}
Path(sys.argv[2]).write_bytes(plistlib.dumps(p))`, path.join(repo, 'ios/Runner/Info.plist'), path.join(runtime, 'native/Info-LocalQA.plist')]);
  console.log(`Prepared ${runtime}. No native repo config was changed. Start serve and emulators in separate terminals.`);
}

async function emulators() {
  guardEnvironment();
  assert.equal(read('manifest.json').project, PROJECT);
  const config = runtimeFile('cli-config');
  fs.mkdirSync(config, {recursive: true});
  const child = cp.spawn('firebase', ['emulators:start', '--project', PROJECT, '--config', 'firebase.json', '--only', 'auth,firestore,functions'], {
    cwd: runtime,
    stdio: 'inherit',
    env: {...process.env, TMPDIR: '/tmp', XDG_CONFIG_HOME: config, CI: '1', FIREBASE_CLI_DISABLE_TELEMETRY: '1', METADATA_SERVER_DETECTION: 'none',
      NODE_OPTIONS: `--require=${path.join(guardDir, 'cli_network_guard.cjs')}`},
  });
  // Ctrl-C or SIGTERM to this process stops only the emulator process it started.
  for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => child.kill(signal));
  await new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('exit', (code) => {
      if (code) process.exitCode = code;
      resolve();
    });
  });
}

function checkDefines(selected) {
  const defines = read(`dart-defines-${selected}.json`);
  assert.equal(defines.PRISM_LOCAL_QA, 'true', 'QA build must explicitly enable isolation');
  assert.equal(defines.PRISM_LOCAL_QA_USER, selected, 'QA identity does not match --user');
  assert.equal(defines.PLACE_QA_OPEN, 'true', 'Place QA build must open the Place flag');
  assert.ok(Object.keys(defines).every((key) => ['PRISM_LOCAL_QA', 'PRISM_LOCAL_QA_USER', 'PRISM_LOCAL_QA_CERTIFICATE', 'PLACE_QA_OPEN'].includes(key)),
    'Unexpected QA build define');
  const certificate = fs.readFileSync(path.join(runtime, 'cert.der'));
  assert.equal(defines.PRISM_LOCAL_QA_CERTIFICATE, certificate.toString('base64'), 'QA certificate mismatch');
}

// Swaps each destination for its replacement, runs build(), then restores originals. `check` validates both.
async function withBuildInputs(pairs, build) {
  const originals = [];
  const errors = [];
  try {
    for (const {source, destination, check} of pairs) {
      const target = checkedPath(path.resolve(repo, destination), repo);
      if (source.startsWith(`${runtime}${path.sep}`)) runtimeFile(path.relative(runtime, source));
      const original = fs.existsSync(target) ? fs.readFileSync(target) : null;
      if (original && check) check(original);
      const replacement = fs.readFileSync(source);
      if (check) check(replacement);
      originals.push({target, original, replacement});
      fs.writeFileSync(target, replacement);
    }
    // build() runs the child through runInterruptible: SIGINT or SIGTERM stops the child, the inputs are restored
    // below, and the command fails.
    await build();
  } catch (error) {
    errors.push(error);
  }
  const buildFailed = errors.length > 0;
  for (const {target, original, replacement} of originals.reverse()) {
    try {
      checkedPath(target, repo);
      if (!fs.readFileSync(target).equals(replacement)) throw Error('Build input changed concurrently; refusing overwrite: ' + target);
      if (original) fs.writeFileSync(target, original);
      else fs.unlinkSync(target);
    } catch (error) {
      errors.push(error);
    }
  }
  if (errors.length > (buildFailed ? 1 : 0)) {
    throw new AggregateError(errors, 'QA build or input restoration failed: ' + errors.map((e) => e.message).join('; '));
  }
  if (buildFailed) throw errors[0];
}

async function buildApk(selected) {
  const manifest = read('manifest.json');
  assert.equal(manifest.project, PROJECT);
  assert.equal(manifest.runtime, fs.realpathSync(runtime));
  checkDefines(selected);
  await withBuildInputs([
    {source: path.join(runtime, 'native/google-services.json'), destination: 'android/app/google-services.json', check: validateAndroid},
    {source: path.join(guardDir, 'AndroidManifest.xml'), destination: 'android/app/src/debug/AndroidManifest.xml'},
  ], () => runInterruptible('fvm', ['flutter', 'build', 'apk', '--debug', '--no-pub', `--target-platform=android-${process.arch === 'arm64' ? 'arm64' : 'x64'}`,
    '--dart-define-from-file=' + path.join(runtime, `dart-defines-${selected}.json`)],
  {cwd: repo, env: {...process.env, GRADLE_OPTS: `${process.env.GRADLE_OPTS || ''} -Dorg.gradle.workers.max=2`}}));
}

async function buildIos(selected) {
  const manifest = read('manifest.json');
  assert.equal(manifest.project, PROJECT);
  assert.equal(manifest.runtime, fs.realpathSync(runtime));
  checkDefines(selected);
  await withBuildInputs([
    {source: path.join(runtime, 'native/GoogleService-Info.plist'), destination: 'ios/Runner/GoogleService-Info.plist', check: validateIos},
    {source: path.join(runtime, 'native/Info-LocalQA.plist'), destination: 'ios/Runner/Info.plist'},
  ], () => runInterruptible('fvm', ['flutter', 'build', 'ios', '--simulator', '--debug', '--no-pub',
    '--dart-define-from-file=' + path.join(runtime, `dart-defines-${selected}.json`)], {cwd: repo}));
}

const CONTENT_TYPES = {'.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg'};
// Serves /health and files under <runtime>/public/. Upload URLs are https://localhost:19375/<object>.
async function serve() {
  const manifest = read('manifest.json');
  assert.equal(manifest.project, PROJECT);
  assert.equal(manifest.runtime, fs.realpathSync(runtime));
  await available(19375);
  const publicRoot = fs.realpathSync(path.join(runtime, 'public'));
  const server = https.createServer({key: fs.readFileSync(path.join(runtime, 'key.pem')), cert: fs.readFileSync(path.join(runtime, 'cert.pem'))}, (req, res) => {
    const url = new URL(req.url ?? '/', 'https://localhost');
    if (req.method === 'GET' && url.pathname === '/health') {
      res.setHeader('content-type', 'application/json');
      res.end(JSON.stringify(manifest));
      return;
    }
    let rel;
    try {
      rel = decodeURIComponent(url.pathname).replace(/^\/+/, '');
    } catch {
      res.writeHead(404); res.end(); return;
    }
    const type = CONTENT_TYPES[path.extname(rel).toLowerCase()];
    if (req.method !== 'GET' || !type || rel.split('/').some((part) => part === '' || part === '..')) {
      res.writeHead(404); res.end(); return;
    }
    let file;
    try {
      file = checkedPath(path.resolve(publicRoot, rel), publicRoot);
    } catch {
      res.writeHead(404); res.end(); return;
    }
    if (!fs.existsSync(file) || !fs.statSync(file).isFile()) { res.writeHead(404); res.end(); return; }
    res.setHeader('content-type', type);
    res.end(fs.readFileSync(file));
  });
  server.listen(19375, '127.0.0.1', () => console.log('Local HTTPS on 127.0.0.1:19375 serving public/. Ctrl-C stops only this server.'));
}

function loadBackend() {
  guardEnvironment();
  const manifest = read('manifest.json');
  assert.equal(manifest.project, PROJECT);
  assert.equal(manifest.runtime, fs.realpathSync(runtime), 'Wrong QA runtime manifest');
  const base = path.join(runtime, 'functions');
  const admin = require(path.join(base, 'node_modules/firebase-admin'));
  assert.equal(admin.apps.length, 0, 'Refusing preinitialized Admin apps');
  admin.initializeApp({projectId: PROJECT, credential: admin.credential.cert({
    projectId: PROJECT,
    clientEmail: `local-qa@${PROJECT}.iam.gserviceaccount.com`,
    privateKey: fs.readFileSync(path.join(runtime, 'key.pem'), 'utf8'),
  })});
  // Required after initializeApp: common.ts reuses the app that is already initialised.
  const place = installPlaceSeams(require(path.join(base, 'lib/place.js')), runtime);
  const {weekKey} = require(path.join(base, 'lib/economy.js'));
  assert.equal(place.PLACE_WIDTH, PLACE_WIDTH, 'PLACE_WIDTH changed; update tool/place_qa.cjs');
  assert.equal(place.PLACE_HEIGHT, PLACE_HEIGHT, 'PLACE_HEIGHT changed; update tool/place_qa.cjs');
  return {admin, db: admin.firestore(), base, place, weekKey};
}

// Mulberry32 with a fixed seed, so every run draws the same pixels in the same order.
function shuffledOffsets() {
  const offsets = Array.from({length: CANVAS_PIXELS}, (_, i) => i);
  let seed = 0x5eed;
  const next = () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = seed;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  for (let i = offsets.length - 1; i > 0; i -= 1) {
    const j = Math.floor(next() * (i + 1));
    [offsets[i], offsets[j]] = [offsets[j], offsets[i]];
  }
  return offsets;
}

// Palette indices: 0 white ... 17 to 19 sky, 11 sun, 10 sun ring, 14 and 15 mountains, 13 grass, 5 ground.
function mountain(x, y, cx, peak, base, halfBase) {
  if (y < peak || y > base) return false;
  return Math.abs(x - cx) <= ((y - peak) / (base - peak)) * halfBase;
}
function picture(x, y) {
  const sun = (x - 62) ** 2 + (y - 45) ** 2;
  if (sun <= 13 * 13) return 11;
  if (sun <= 15 * 15) return 10;
  if (y >= 140 && y <= 143) return 13;
  if (y >= 144) return 5;
  if (mountain(x, y, 28, 95, 140, 35)) return 15;
  if (mountain(x, y, 70, 100, 140, 30)) return 14;
  if (y < 70) return 19;
  if (y < 110) return 18;
  return 17;
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const canvasRef = (db, key) => db.doc(`placeCanvases/${key}`);
const idTokens = new Map();
async function idToken(uid) {
  if (!idTokens.has(uid)) {
    const response = await fetch(`${AUTH_URL}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake`, {
      method: 'POST', redirect: 'error', headers: {'content-type': 'application/json'}, signal: AbortSignal.timeout(30000),
      body: JSON.stringify({email: `${uid}@example.test`, password: PASSWORD, returnSecureToken: true})});
    const identity = await response.json();
    assert.equal(identity.localId, uid, `Auth emulator sign-in failed for ${uid}: ${identity.error?.message ?? response.status}`);
    idTokens.set(uid, identity.idToken);
  }
  return idTokens.get(uid);
}
async function callable(uid, name, data) {
  const token = await idToken(uid);
  const response = await fetch(`${FUNCTIONS_URL}/${PROJECT}/us-central1/${name}`, {
    method: 'POST', redirect: 'error', headers: {'content-type': 'application/json', authorization: `Bearer ${token}`},
    signal: AbortSignal.timeout(60000), body: JSON.stringify({data})});
  return {status: response.status, body: await response.json().catch(() => ({}))};
}

// One real placePixel call over HTTP. The server enforces the cooldown; the caller decides what to do after it.
async function placeOnce(uid, x, y, colour) {
  const requestId = `qa-${crypto.randomBytes(8).toString('hex')}`;
  const res = await callable(uid, 'placePixel', {x, y, colour, requestId});
  assert.equal(res.status, 200, res.body.error?.message ?? `HTTP ${res.status}`);
  return res.body.result;
}

// Seeds the cast with backdated Auth accounts, then opens the canvas in-process with the seams on.
async function seed() {
  const {admin, db, place, weekKey} = loadBackend();
  assert.equal(fs.existsSync(runtimeFile('state.json')), false, 'Refusing to reseed this runtime; use a fresh --root');
  const key = weekKey(Date.now());
  assert.equal((await canvasRef(db, key).get()).exists, false, 'Refusing to overwrite an existing canvas; restart the emulators first');
  const createdMs = Date.now() - 3 * DAY_MS;
  // Back-dated through the Auth emulator batchCreate REST endpoint, so creationTime is 3 days ago.
  const batch = await fetch(`${AUTH_URL}/identitytoolkit.googleapis.com/v1/projects/${PROJECT}/accounts:batchCreate`, {
    method: 'POST', redirect: 'error', headers: {'content-type': 'application/json', authorization: 'Bearer owner'},
    signal: AbortSignal.timeout(30000),
    body: JSON.stringify({users: ACCOUNTS.map(({uid}) => ({localId: uid, email: `${uid}@example.test`, emailVerified: true,
      rawPassword: PASSWORD, createdAt: String(createdMs)}))})});
  const batchBody = await batch.json().catch(() => ({}));
  assert.equal(batch.status, 200, `batchCreate HTTP ${batch.status}: ${JSON.stringify(batchBody)}`);
  // The emulator answers error: [] on success, so test for entries, not for the key.
  assert.ok(!batchBody.error?.length, `batchCreate refused: ${JSON.stringify(batchBody.error)}`);
  await admin.auth().setCustomUserClaims(ADMIN, {admin: true});
  const now = new Date().toISOString();
  for (const {uid, name} of ACCOUNTS) {
    const username = uid.replaceAll('-', '');
    const user = await admin.auth().getUser(uid);
    assert.equal(user.emailVerified, true, `${uid} is not emailVerified`);
    assert.ok(Date.parse(user.metadata.creationTime) <= Date.now() - 2 * DAY_MS, `${uid} creationTime was not back-dated`);
    assert.ok(user.providerData.some((p) => p.providerId === 'password'), `${uid} has no password provider`);
    await db.doc(`usersv2/${uid}`).set({id: uid, email: user.email, username, name, loggedIn: true, createdAt: new Date(createdMs).toISOString(),
      lastLoginAt: now, premium: false, subscriptionTier: 'free', links: {}, profilePhoto: '', coverPhoto: '',
      bio: 'Local QA fixture', badges: [], subPrisms: [], interestCategories: ['Nature'], onboardingV2: {completed: true},
      coinState: {streakCount: 0}});
    await db.doc(`profiles/${uid}`).set({name, username, usernameLower: username.toLowerCase(), profilePhoto: '', bio: 'Local QA fixture',
      coverPhoto: '', followerCount: 0, followingCount: 0});
    await db.doc(`usernames/${username.toLowerCase()}`).set({uid});
  }
  // Opens this week's canvas with the seams on, then backdates startsAt so a 1 hour rollback is possible.
  await place.runPlaceTick(Date.now());
  await canvasRef(db, key).update({startsAt: Date.now() - 3 * HOUR_MS});
  const canvas = (await canvasRef(db, key).get()).data();
  assert.equal(canvas.status, 'open', 'Canvas did not open');
  writeState({project: PROJECT, proof: 'ADMIN SEEDED Prism Place bots; local emulators; not device proof',
    seededAt: now, weekKey: key, uids: {viewer: VIEWER, creator: CREATOR, admin: ADMIN, bots: BOTS},
    nextBot: 0, placed: []});
  console.log(`Seeded ${ACCOUNTS.length} users (createdAt 3 days ago) and opened ${key}. startsAt is 3 hours ago. Next: draw.`);
}

// Draws the picture through real callables. Progress lives in state.json, so reruns skip placed pixels.
async function draw() {
  const {db} = loadBackend();
  const state = readState();
  const count = intOpt('count', 400, 1, CANVAS_PIXELS);
  const delay = intOpt('delay', 150, 0, 60000);
  const placed = new Set(state.placed);
  const order = shuffledOffsets();
  let made = 0;
  try {
    for (const offset of order) {
      if (made >= count) break;
      if (placed.has(offset)) continue;
      const x = offset % PLACE_WIDTH;
      const y = Math.floor(offset / PLACE_WIDTH);
      const uid = state.uids.bots[state.nextBot % state.uids.bots.length];
      state.nextBot += 1;
      const result = await placeOnce(uid, x, y, picture(x, y));
      assert.equal(result?.ok, true, `placePixel refused for ${uid} at ${x},${y}: ${JSON.stringify(result)}`);
      // ADMIN SEEDED bot shortcut: the bot's cooldown is reset so the time-lapse can fill the canvas.
      await db.doc(`placeUsers/${state.weekKey}_${uid}`).set({nextAtMs: 0}, {merge: true});
      placed.add(offset);
      state.placed.push(offset);
      made += 1;
      if (delay) await sleep(delay);
    }
  } finally {
    writeState(state);
  }
  console.log(`Drew ${made} pixels (${state.placed.length} placed in total). Next: snapshot.`);
}

// Labelled hours ago. The compaction runs now; the snapshot is back-dated so a 1 hour rollback can be shown without waiting.
async function snapshot() {
  const {place} = loadBackend();
  const state = readState();
  const hours = intOpt('hours-ago', 2, 1, 48);
  const at = Date.now() - hours * HOUR_MS;
  await place.compactCanvas(state.weekKey, at, () => at);
  console.log(`Snapshot written with hour ${place.hourKey(at)} (labelled ${hours} hours ago). Next: grief.`);
}

// qa-creator-a paints black over a 20 x 20 area, so an admin can roll it back from the app.
async function grief() {
  const {db} = loadBackend();
  const state = readState();
  let made = 0;
  for (let y = GRIEF.y0; y <= GRIEF.y1; y += 1) {
    for (let x = GRIEF.x0; x <= GRIEF.x1; x += 1) {
      const result = await placeOnce(CREATOR, x, y, GRIEF.colour);
      assert.equal(result?.ok, true, `grief refused at ${x},${y}: ${JSON.stringify(result)}`);
      // ADMIN SEEDED bot shortcut: applies to the grief account only, never to the simulator user.
      await db.doc(`placeUsers/${state.weekKey}_${CREATOR}`).set({nextAtMs: 0}, {merge: true});
      made += 1;
    }
  }
  console.log(`Grief: ${made} black pixels by ${CREATOR} over x ${GRIEF.x0}..${GRIEF.x1}, y ${GRIEF.y0}..${GRIEF.y1}. Next: device steps.`);
}

// One real placement for a seeded uid, no cooldown reset. A second call from the same uid shows place_cooldown.
async function placeAsCommand() {
  const uid = opts.user;
  assert.ok(SEEDED.includes(uid), `--user must be one of: ${SEEDED.join(', ')}`);
  const x = intOpt('x', undefined, 0, PLACE_WIDTH - 1);
  const y = intOpt('y', undefined, 0, PLACE_HEIGHT - 1);
  const colour = intOpt('colour', undefined, 0, 23);
  const result = await placeOnce(uid, x, y, colour);
  console.log(JSON.stringify({uid, x, y, colour, result}, null, 2));
}

async function tick() {
  const {db, place} = loadBackend();
  const state = readState();
  await place.runPlaceTick(Date.now());
  const canvas = (await canvasRef(db, state.weekKey).get()).data();
  console.log(`runPlaceTick done. ${state.weekKey} status: ${canvas?.status}.`);
}

function pngSize(file) {
  const bytes = fs.readFileSync(file);
  assert.deepEqual([...bytes.subarray(0, 8)], [137, 80, 78, 71, 13, 10, 26, 10], 'Not a PNG');
  return {width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20)};
}

// Ends the canvas, runs the freeze in-process (the push seam is off), then checks the final wall.
async function end() {
  const {db, place} = loadBackend();
  const state = readState();
  const key = state.weekKey;
  await canvasRef(db, key).update({endsAt: Date.now() - 1});
  await place.runPlaceTick(Date.now());
  const meta = (await canvasRef(db, key).get()).data();
  assert.equal(meta.status, 'frozen', 'Canvas did not freeze');
  assert.equal(meta.final.length, CANVAS_PIXELS, 'final must hold 17,550 letters');
  assert.ok(meta.contributors >= 2, `contributors must be at least 2, got ${meta.contributors}`);
  const wall = runtimeFile(path.join('public', 'place', key, 'wall.png'));
  assert.ok(fs.existsSync(wall), 'wall.png was not written');
  assert.deepEqual(pngSize(wall), {width: 1440, height: 3120}, 'wall.png must be 1440 x 3120');
  console.log(`Frozen ${key}: ${meta.contributors} contributors, ${meta.placements} placements, wall 1440 x 3120. Next: evidence.`);
}

function listFiles(dir, base = dir) {
  return fs.readdirSync(dir, {withFileTypes: true}).flatMap((entry) => {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory()) return listFiles(file, base);
    if (!entry.isFile()) return [];
    return [{path: path.relative(base, file), bytes: fs.statSync(file).size}];
  });
}

async function evidence() {
  const {db} = loadBackend();
  const state = readState();
  const key = state.weekKey;
  const snap = await canvasRef(db, key).get();
  const {final, ...meta} = snap.data() ?? {};
  const users = (await db.collection('placeUsers').where('weekKey', '==', key).get()).docs.map((doc) => doc.data());
  const rollbacks = (await db.collection('placeRollbacks').where('weekKey', '==', key).get()).docs.map((doc) => doc.data());
  const publicRoot = path.join(runtime, 'public');
  console.log(JSON.stringify({
    proof: 'ADMIN SEEDED Prism Place bots; local emulators; not device proof',
    canvas: {...meta, finalLetters: typeof final === 'string' ? final.length : null},
    placeUsers: {docs: users.length, placementsSum: users.reduce((sum, user) => sum + (user.count ?? 0), 0)},
    placeRollbacks: rollbacks,
    publicFiles: fs.existsSync(publicRoot) ? listFiles(publicRoot) : [],
  }, null, 2));
}

const commandTable = {preflight, prepare, emulators, serve, seed, draw, snapshot, grief, 'place-as': placeAsCommand,
  tick, end, evidence, 'build-apk': () => buildApk(opts.user), 'build-ios': () => buildIos(opts.user)};
if (/^build-/.test(command)) {
  if (!BUILD_USERS.includes(opts.user)) throw Error(`${command} needs --user viewer, creator, admin or guest`);
} else if (opts.user !== undefined && command !== 'place-as') {
  throw Error('--user applies only to build-apk, build-ios and place-as');
}
commandTable[command]().catch((error) => { console.error(error.stack); process.exitCode = 1; });
