#!/usr/bin/env node
'use strict';
// Proof for the #524 favourite key move on local emulators. Run `shared_folders_qa.cjs prepare`, `emulators`,
// `serve` and `seed` first (same --root), then: `seed` adds legacy raw-id Wallhaven and Pexels favourites for
// qa-viewer, `migrate [--apply]` runs functions/lib/scripts/qualifyFavouriteKeys.js on the emulator, and `report`
// prints qa-viewer's favourite doc ids. The shared guard refuses any project but demo-prism.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const {PROJECT, guardEnvironment} = require('./weekly_challenge_qa/backend.cjs');

const [command, ...rest] = process.argv.slice(2);
const rootIndex = rest.indexOf('--root');
const runtime = path.resolve(rootIndex >= 0 ? rest[rootIndex + 1] : '/tmp/prism-shared-folders-qa');
if (!/^\/tmp\/prism-shared-folders-qa[^/]*$/.test(runtime)) throw Error('Runtime must be /tmp/prism-shared-folders-qa*');
const VIEWER = 'qa-viewer';
// What builds before 3.25.0 wrote: doc id = raw wall id. 571713 is a real id on both Wallhaven and Pexels.
const LEGACY = [
  {id: '8oev1j', provider: 'WallHaven', pinned: true},
  {id: '571713', provider: 'WallHaven'},
  {id: '1853542', provider: 'Pexels'},
];

function loadBackend() {
  guardEnvironment();
  const manifest = JSON.parse(fs.readFileSync(path.join(runtime, 'manifest.json'), 'utf8'));
  assert.equal(manifest.project, PROJECT);
  const admin = require(path.join(runtime, 'functions/node_modules/firebase-admin'));
  admin.initializeApp({projectId: PROJECT, credential: admin.credential.cert({
    projectId: PROJECT,
    clientEmail: `local-qa@${PROJECT}.iam.gserviceaccount.com`,
    privateKey: fs.readFileSync(path.join(runtime, 'key.pem'), 'utf8'),
  })});
  return {admin, db: admin.firestore()};
}

async function seed() {
  const {admin, db} = loadBackend();
  const images = db.collection(`usersv2/${VIEWER}/images`);
  assert.ok((await images.limit(1).get()).size > 0, 'Run shared_folders_qa.cjs seed first');
  const fixtures = fs.readdirSync(path.join(runtime, 'fixtures')).sort();
  const now = Date.now();
  for (const [index, wall] of LEGACY.entries()) {
    const image = `https://localhost:19375/covers/${fixtures[(index + 6) % fixtures.length]}`;
    await images.doc(wall.id).set({id: wall.id, provider: wall.provider, url: image, thumb: image, category: 'General',
      resolution: '250x500', size: '', views: '', fav: '', photographer: '', collections: [],
      createdAt: admin.firestore.Timestamp.fromMillis(now - (index + 1) * 60000),
      favouritedAt: admin.firestore.Timestamp.fromMillis(now - (index + 1) * 60000),
      ...(wall.pinned ? {pinnedAt: admin.firestore.Timestamp.fromMillis(now)} : {})});
  }
  console.log(`Seeded ${LEGACY.length} legacy raw-id favourites for ${VIEWER}.`);
}

async function migrate() {
  const {db} = loadBackend();
  const {qualifyFavouriteKeys} = require(path.join(runtime, 'functions/lib/scripts/qualifyFavouriteKeys.js'));
  await qualifyFavouriteKeys(db, {apply: rest.includes('--apply')});
}

async function report() {
  const {db} = loadBackend();
  const docs = await db.collection(`usersv2/${VIEWER}/images`).get();
  console.log(docs.docs.map((d) => `${d.id} provider=${d.get('provider')}${d.get('pinnedAt') ? ' pinned' : ''}`)
    .sort().join('\n'));
}

const commands = {seed, migrate, report};
if (!commands[command]) throw Error('Commands: seed, migrate [--apply], report [--root /tmp/prism-shared-folders-qa*]');
commands[command]().catch((error) => { console.error(error.stack); process.exitCode = 1; });
