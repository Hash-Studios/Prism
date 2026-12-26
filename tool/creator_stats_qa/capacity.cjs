'use strict';
const assert = require('node:assert/strict');
const {connect} = require('./local.cjs');
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
async function waitForQueue(db, id, timeoutMs = 30000) {
  const ref = db.collection('creatorStatsDailyQueue').doc(id);
  const until = Date.now() + timeoutMs;
  while (Date.now() < until) {
    const snap = await ref.get();
    if (snap.exists) return snap;
    await pause(100);
  }
  throw new Error(`Timed out waiting for daily queue item ${id}`);
}
async function main() {
  const {admin, db, backend, history: h, daily} = connect();
  const uid = 'qa-stats-capacity';
  assert.equal((await db.collection('walls').where('creatorUid', '==', uid).limit(1).get()).empty, true,
    'Run capacity proof once per fresh dedicated emulator session.');
  await db.doc(`usersv2/${uid}`).set({email: 'capacity@demo-prism.test'});
  const batch = db.batch();
  for (let i = 0; i < 500; i++) batch.set(db.doc(`walls/qa-capacity-${i}`), {
    creatorUid: uid, review: true, id: `QA-CAPACITY-${i}`, title: `Capacity ${i}`, remixCount: 0,
  });
  await batch.commit();
  const counters = db.batch();
  for (let i = 0; i < 500; i++) counters.set(db.doc(`wallpaper_stats/QA-CAPACITY-${i}`), {views: 1});
  await counters.commit();
  let attempts = 0;
  const reads = [];
  const writes = [];
  const run = db.runTransaction.bind(db);
  db.runTransaction = (fn, options) => run(tx => {
    const attempt = attempts++;
    reads[attempt] = 0;
    writes[attempt] = 0;
    const get = tx.get.bind(tx);
    tx.get = async target => {
      const result = await get(target);
      reads[attempt] += result.docs ? Math.max(1, result.size) : 1;
      return result;
    };
    for (const method of ['set', 'create', 'update', 'delete']) {
      const write = tx[method].bind(tx);
      tx[method] = (...args) => {
        writes[attempt]++;
        return write(...args);
      };
    }
    return fn(tx);
  }, options);
  const now = Date.now();
  const cold = await backend.readCreatorStats(uid, {}, now);
  assert.equal(cold.walls.length, 500);
  assert.equal(cold.totals.views, 500);
  const coldAttempts = attempts;
  const coldReads = [...reads];
  reads.length = 0;
  attempts = 0;
  const warm = await backend.readCreatorStats(uid, {}, now + 1);
  assert.deepEqual(warm.walls, cold.walls);
  const warmAttempts = attempts;
  const warmReads = [...reads];
  reads.length = 0;
  attempts = 0;
  const races = await Promise.all(Array.from({length: 4}, () => backend.readCreatorStats(uid, {}, now + 300001)));
  assert.ok(races.every(result => result.walls.length === 500 && result.totals.views === 500));
  const raceAttempts = attempts;
  await db.doc('walls/qa-capacity-alias').set({id: 'QA-CAPACITY-499', creatorUid: 'qa-foreign', review: false});
  assert.equal((await backend.readCreatorStats(uid, {}, now + 300002)).totals.views, null);
  await db.doc('walls/qa-capacity-499').update({review: false});
  assert.equal((await backend.readCreatorStats(uid, {}, now + 300002)).walls.length, 499);
  const day = new Date(now).toISOString().slice(0, 10).replaceAll('-', '');
  const sources = [];
  for (let i = 0; i < 100; i++) {
    const id = `QA-CAPACITY-${i}`;
    const source = db.doc(`wallpaper_stats_daily/qa-capacity-batch-${i}`);
    sources.push(source);
    await source.set({wallId: id, day, views: i + 1, favs: 0, sets: 0, downloads: 0, shares: 0});
  }
  const queueIds = [];
  for (let i = 0; i < sources.length; i++) {
    const snapshot = await sources[i].get();
    const key = h.hash(`${sources[i].path}:${h.incarnation(snapshot)}`);
    queueIds.push(key);
    await waitForQueue(db, key);
  }
  attempts = 0;
  reads.length = 0;
  writes.length = 0;
  await daily.processCreatorStatsDailyQueue();
  const dailyAttempts = attempts;
  const dailyReads = reads.reduce((sum, count) => sum + count, 0);
  const dailyWrites = writes.reduce((sum, count) => sum + count, 0);
  assert.equal(dailyReads, 407, '100-item batch formula plus acquire/release and empty terminal batch');
  assert.equal(dailyWrites, 302, '100 queue deletes, 100 checkpoints, 100 histories, and lease acquire/release');
  assert.equal((await db.collection('creatorStatsDailyQueue').get()).size, 0,
    'the processor must consume a full 100-item batch');
  for (let i = 0; i < 100; i++) {
    const wall = await db.doc(`walls/qa-capacity-${i}`).get();
    const history = (await h.historyRef(wall).get()).data();
    assert.equal(history.weeks[h.isoWeek(now)].views, i + 1, `capacity batch contribution ${i}`);
    assert.equal((await db.collection('creatorStatsDailyCheckpoints').doc(queueIds[i]).get()).data().counters.views, i + 1);
  }

  console.log(JSON.stringify({passed: true, walls: 500, coldAttempts, warmAttempts, raceAttempts, coldReads, warmReads,
    dailyAttempts, dailyReads, dailyWrites, dailyBatch: 100,
    responseBytes: Buffer.byteLength(JSON.stringify(cold))}));
  await admin.app().delete();
}
main().catch(error => { console.error(error); process.exitCode = 1; });
