#!/usr/bin/env node
'use strict';
// Home screen setups local QA on top of the weekly challenge QA runtime. See docs/features/setups.md and
// tool/weekly_challenge_qa/README.md, whose safety rules apply here.
//   node tool/setups_qa.cjs prepare | serve | emulators | seed | evidence
const fs = require('node:fs');
const path = require('node:path');
const https = require('node:https');
const cp = require('node:child_process');
const assert = require('node:assert/strict');
const {PROJECT, load} = require('./weekly_challenge_qa/backend.cjs');

const runtime = '/tmp/prism-weekly-qa-setups';
const PREVIEW = 'https://localhost:19375';
/** Example screens drawn by the prototype (design/setups/shots.mjs). They hold no real person or account. */
const SHOTS = path.join(__dirname, '../design/setups/shots');

function weekly(command) {
  const result = cp.spawnSync('node', [path.join(__dirname, 'weekly_challenge_qa.cjs'), command, '--root', runtime], {stdio: 'inherit'});
  if (result.status !== 0) throw Error(`weekly_challenge_qa ${command} exited ${result.status}`);
}

/** The weekly runtime plus the real setup callables. R2 is a folder in the runtime. */
async function prepare() {
  // Checked first: weekly refuses a runtime that exists, so a late failure would block the next try.
  if (!fs.existsSync(path.join(SHOTS, 'setups.json'))) throw Error(`No example screens in ${SHOTS}. Run design/setups/shots.mjs first.`);
  weekly('prepare');
  fs.cpSync(SHOTS, path.join(runtime, 'shots'), {recursive: true});
  fs.mkdirSync(path.join(runtime, 'r2'));
  fs.writeFileSync(path.join(runtime, 'functions/.secret.local'), 'R2_ACCESS_KEY_ID=local-qa\nR2_SECRET_ACCESS_KEY=local-qa\n');
  fs.appendFileSync(path.join(runtime, 'functions/index.cjs'), `
Object.assign(process.env, {R2_ACCOUNT_ID: '${'a'.repeat(32)}', R2_ACCESS_KEY_ID: 'local-qa', R2_SECRET_ACCESS_KEY: 'local-qa',
  R2_PRIVATE_BUCKET: 'qa-private', R2_PREVIEW_BUCKET: 'qa-preview', R2_PREVIEW_BASE_URL: 'https://localhost'});
(${installSeams.toString()})(require('node:path').resolve(__dirname, '..'));
const setups = require('./lib/homeSetups.js');
for (const name of ['submitHomeSetup', 'withdrawHomeSetup', 'setHomeSetupSaved', 'reviewHomeSetup']) exports[name] = setups[name];
`);
  console.log(`Prepared ${runtime} with the setup callables.`);
}

/** Runs inside the functions emulator: R2 objects become files, and preview URLs get the fixture server's port. */
function installSeams(root) {
  const fs = require('node:fs');
  const path = require('node:path');
  const r2 = require(path.join(root, 'functions/lib/r2Storage.js'));
  const file = (kind, object) => {
    const target = path.resolve(root, 'r2', kind, object);
    if (!target.startsWith(path.join(root, 'r2', kind) + path.sep)) throw Error('R2 object escapes the runtime');
    return target;
  };
  const env = r2.r2Env;
  // The production check refuses a port in this address, so only the read of it is replaced.
  Object.defineProperty(r2, 'r2Env', {value: (name) => name === 'R2_PREVIEW_BASE_URL' ? 'https://localhost:19375' : env(name)});
  r2.R2Storage.prototype.put = async function (kind, object, bytes, metadata) {
    const target = file(kind, object);
    if (fs.existsSync(target)) return false;
    fs.mkdirSync(path.dirname(target), {recursive: true});
    fs.writeFileSync(target, bytes);
    fs.writeFileSync(`${target}.sha256`, metadata.sha256 || '');
    return true;
  };
  r2.R2Storage.prototype.head = async function (kind, object) {
    const target = file(kind, object);
    if (!fs.existsSync(target)) return null;
    return {size: fs.statSync(target).size, sha256: fs.readFileSync(`${target}.sha256`, 'utf8')};
  };
  r2.R2Storage.prototype.delete = async function (kind, object) {
    const target = file(kind, object);
    fs.rmSync(target, {force: true});
    fs.rmSync(`${target}.sha256`, {force: true});
  };
}

async function serve() {
  const manifest = JSON.parse(fs.readFileSync(path.join(runtime, 'manifest.json')));
  assert.equal(manifest.project, PROJECT);
  const server = https.createServer({key: fs.readFileSync(path.join(runtime, 'key.pem')), cert: fs.readFileSync(path.join(runtime, 'cert.pem'))},
    (req, res) => {
      const url = req.url ?? '';
      if (url === '/health') { res.end('{}'); return; }
      const target = /^\/previews\/setup-[a-f0-9]{64}\.jpg$/.test(url) ? path.join(runtime, 'r2/preview', url.slice(1)) :
        /^\/shots\/[a-z-]+\.jpg$/.test(url) || url === '/wallpaper.jpg' ? path.join(runtime, url.slice(1)) : '';
      if (req.method !== 'GET' || !target || !fs.existsSync(target)) { res.writeHead(404); res.end(); return; }
      res.setHeader('content-type', 'image/jpeg');
      res.end(fs.readFileSync(target));
    });
  server.listen(19375, '127.0.0.1', () => console.log('Setups fixture HTTPS on 127.0.0.1:19375. Ctrl-C stops only this server.'));
}

async function account(admin, db, uid, name, avatar) {
  try {
    await admin.auth().createUser({uid, email: `${uid}@example.test`, password: 'local-demo-only-password', displayName: name, emailVerified: true});
  } catch (e) {
    if (e.code !== 'auth/uid-already-exists' && e.code !== 'auth/email-already-exists') throw e;
  }
  const now = new Date().toISOString();
  const photo = `${PREVIEW}/shots/wall-${avatar}.jpg`;
  const profile = {id: uid, email: `${uid}@example.test`, username: uid.replaceAll('-', ''), name, loggedIn: true, createdAt: now,
    lastLoginAt: now, premium: true, subscriptionTier: 'pro', links: {}, followers: [], following: [], profilePhoto: photo,
    coverPhoto: photo, bio: 'Example account', badges: [], subPrisms: [], coins: 0, transactions: [], interestCategories: ['Nature'],
    onboardingV2: {completed: true}};
  await db.doc(`usersv2/${uid}`).set(profile);
  await db.doc(`usersv2/${uid}/private/session`).set({postAlerts: false});
  await db.doc(`profiles/${uid}`).set({...profile, followersCount: 0, followingCount: 0});
  await db.doc(`usernames/${profile.username}`).set({uid});
}

async function callable(uid, name, data) {
  const signIn = await fetch('http://127.0.0.1:19371/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=local', {method: 'POST',
    headers: {'content-type': 'application/json'}, body: JSON.stringify({email: `${uid}@example.test`, password: 'local-demo-only-password', returnSecureToken: true})});
  const {idToken} = await signIn.json();
  const response = await fetch(`http://127.0.0.1:19373/${PROJECT}/us-central1/${name}`, {method: 'POST',
    headers: {'content-type': 'application/json', authorization: `Bearer ${idToken}`}, body: JSON.stringify({data})});
  const body = await response.json();
  if (!response.ok) throw Error(`${name}: ${JSON.stringify(body)}`);
  return body.result;
}

/** Accounts, the walls, and the example setups. Each setup goes through the real submit and review callables. */
async function seed() {
  const {admin, db} = load(runtime);
  const {people, walls, setups} = JSON.parse(fs.readFileSync(path.join(runtime, 'shots/setups.json')));
  await account(admin, db, 'qa-viewer', 'Alex Rivera', 'dusk');
  await account(admin, db, 'qa-creator-a', 'Mira Sol', 'lavender');
  await account(admin, db, 'qa-admin', 'QA Admin', 'peaks');
  await admin.auth().setCustomUserClaims('qa-admin', {admin: true});
  await db.doc('admin_users/qa-admin@example.test').set({email: 'qa-admin@example.test'});
  for (const {uid, name, avatar} of people) await account(admin, db, uid, name, avatar);
  for (const [id, title] of Object.entries(walls)) {
    const url = `${PREVIEW}/shots/wall-${id}.jpg`;
    await db.doc(`walls/qa-${id}`).set({id: `QA${id.toUpperCase()}`, creatorUid: 'qa-creator-a', email: 'qa-creator-a@example.test', by: 'Mira Sol',
      uploadedBy: 'qa-creator-a', userPhoto: url, title, desc: 'Example wallpaper', wallpaper_thumb: url, wallpaper_url: '', wallpaper_path: '',
      wallpaper_sha: '', thumb_path: '', thumb_sha: '', wallpaper_provider: 'Prism', originalProtected: true, originalObjectId: `qa-object-${id}`,
      collections: ['community'], category: 'Nature', tags: ['local'], review: true, rejected: false, resolution: '1080x2340', size: '1 MB',
      createdAt: admin.firestore.Timestamp.now(), qaFixture: 'ADMIN SEEDED'});
  }
  const image = (name) => fs.readFileSync(path.join(runtime, `shots/${name}.jpg`)).toString('base64');
  for (const {uid, saves, id, waiting, reject, ...setup} of setups) {
    const {setupId} = await callable(uid, 'submitHomeSetup', {...setup, homeBase64: image(`${id}-home`), lockBase64: image(`${id}-lock`)});
    if (reject) await callable('qa-admin', 'reviewHomeSetup', {setupId, decision: 'reject', reason: reject});
    else if (!waiting) await callable('qa-admin', 'reviewHomeSetup', {setupId, decision: 'approve'});
    if (saves) await db.doc(`homeSetups/${setupId}`).update({saveCount: saves});
    console.log(`${id}: ${reject ? 'rejected' : waiting ? 'waiting' : 'live'} (${setupId})`);
  }
}

/** What the server holds now. */
async function evidence() {
  const {db} = load(runtime);
  const setups = (await db.collection('homeSetups').get()).docs.map((doc) => ({id: doc.id, name: doc.data().name, state: doc.data().state,
    by: doc.data().creatorUid, saves: doc.data().saveCount, reason: doc.data().reason ?? null, widgets: doc.data().widgets?.map((w) => w.name)}));
  const inbox = (await db.collection('notifications').get()).docs.map((doc) => ({to: doc.data().modifier, kind: doc.data().message?.kind,
    body: doc.data().notification?.body})).filter((row) => /^setup/.test(row.kind ?? ''));
  console.log(JSON.stringify({setups, inbox}, null, 2));
}

const commands = {prepare, serve, seed, evidence, emulators: () => weekly('emulators')};
const command = process.argv[2];
if (!commands[command]) throw Error(`Commands: ${Object.keys(commands).join(', ')}`);
Promise.resolve(commands[command]()).catch((error) => { console.error(error.stack); process.exitCode = 1; });
