import assert from "node:assert/strict";
import test from "node:test";
import * as admin from "firebase-admin";
import {db} from "../common";
import {buildWrappedDocs, notifyWrapped, WRAPPED_RUN} from "../scripts/buildWrapped";
import {wrappedDocPath} from "../wrapped";

const NOW = new Date("2026-11-25T12:00:00Z");
const at = (iso: string) => admin.firestore.Timestamp.fromDate(new Date(`${iso}T10:00:00Z`));

async function clear() {
  await Promise.all(["usersv2", "walls", "profiles", "wrapped", "wrappedRuns", "coinTransactions", "aiGenerations",
    "folders", "weeklyChallenges", "notifications", "creatorDeletionState"]
    .map((name) => db.recursiveDelete(db.collection(name))));
}

/** heavy: 12 saves and more; light: 10 saves and a 3-day run; quiet: 3 saves; gone: a deleted account. */
async function seed() {
  const batch = db.batch();
  for (let i = 1; i <= 12; i++) {
    batch.set(db.doc(`walls/W${i}`), {id: `W${i}`, review: true, wallpaper_thumb: `https://img/W${i}.jpg`,
      colors: i % 2 ? ["purple", "blue"] : ["blue", "pink"], creatorUid: i <= 4 ? "maya" : `c${i}`,
      category: i <= 6 ? "Nature" : "Space"});
  }
  batch.set(db.doc("profiles/maya"), {username: "maya", name: "Maya", profilePhoto: ""});
  batch.set(db.doc("usersv2/maya"), {email: "maya@example.com"});
  // An account with no 2026 action: the job must not read its signals.
  batch.set(db.doc("usersv2/idle"), {email: "idle@example.com"});
  batch.set(db.doc("usersv2/idle/images/W1"), {id: "W1", provider: "Prism", thumb: "x", createdAt: at("2025-06-01")});
  for (const [uid, count] of [["heavy", 12], ["light", 10], ["quiet", 3], ["gone", 12]] as const) {
    batch.set(db.doc(`usersv2/${uid}`), {email: `${uid}@example.com`, ...(uid === "gone" ? {deleted: true} : {}),
      coinState: {streakTimezoneOffsetMinutes: 330}});
    for (let i = 1; i <= count; i++) {
      batch.set(db.doc(`usersv2/${uid}/images/W${i}`), {id: `W${i}`, provider: "Prism", thumb: `https://img/W${i}.jpg`,
        // Saves before 8 Oct carry only createdAt; one older save from 2025 must not count.
        ...(i % 3 ? {favouritedAt: at(`2026-10-1${i % 10}`)} : {createdAt: at(`2026-0${1 + (i % 9)}-15`)})});
    }
  }
  batch.set(db.doc("usersv2/heavy/images/OLD"), {id: "OLD", provider: "Prism", thumb: "x", createdAt: at("2025-12-30")});
  for (const [uid, days] of [["heavy", 6], ["light", 3]] as const) {
    for (let d = 1; d <= days; d++) {
      batch.set(db.doc(`coinTransactions/${uid}_${d}`), {userId: uid, action: "dailyLogin", delta: 5,
        createdAt: at(`2026-04-0${d}`)});
    }
  }
  batch.set(db.doc("aiGenerations/g1"), {userId: "heavy", createdAt: at("2026-06-01"), imageUrl: "https://img/ai.jpg",
    watermarkedImageUrl: "https://img/ai-w.jpg"});
  batch.set(db.doc("folders/f1"), {ownerId: "heavy", createdAt: at("2026-10-28"), covers: ["https://img/f.jpg"]});
  await batch.commit();
}

test("the Wrapped job builds private docs, resumes, stays idempotent and notifies once", {
  skip: !process.env.FIRESTORE_EMULATOR_HOST,
}, async () => {
  await clear();
  await seed();
  const quiet = () => undefined;

  const dry = await buildWrappedDocs(db, {apply: false, now: NOW, log: quiet});
  assert.equal(dry.eligible, 2);
  assert.equal(dry.scanned, 4, "only users with a 2026 action are read: gone, heavy, light, quiet");
  assert.equal((await db.collection("wrapped").get()).size, 0, "a dry run writes nothing");

  const first = await buildWrappedDocs(db, {apply: true, now: NOW, pageSize: 2, maxPages: 1, log: quiet});
  assert.equal(first.phase, "building");
  assert.equal((await db.doc(WRAPPED_RUN).get()).data()?.cursor, "heavy");
  const rest = await buildWrappedDocs(db, {apply: true, now: new Date("2026-11-30T00:00:00Z"), pageSize: 2, log: quiet});
  assert.equal(rest.phase, "built");
  assert.equal(rest.scanned, 2, "the resumed run starts after the checkpoint");

  const heavy = (await db.doc(wrappedDocPath("heavy")).get()).data();
  assert.ok(heavy);
  assert.equal(heavy.through.toMillis(), NOW.getTime(), "a resumed run keeps the first run's window");
  assert.deepEqual(heavy.cards.map((c: {id: string}) => c.id),
    ["intro", "saves", "colours", "creator", "streak", "ai", "category", "folders", "summary"]);
  assert.equal(heavy.cards[1].value, 12, "the 2025 save is outside the window");
  assert.equal(heavy.cards[3].creator.username, "maya");
  assert.equal(JSON.stringify(heavy).includes("@example.com"), false, "no email in the doc");
  const light = (await db.doc(wrappedDocPath("light")).get()).data();
  assert.deepEqual(light?.cards.map((c: {id: string}) => c.id),
    ["intro", "saves", "colours", "creator", "streak", "category", "summary"]);
  assert.equal((await db.doc(wrappedDocPath("quiet")).get()).exists, false);
  assert.equal((await db.doc(wrappedDocPath("gone")).get()).exists, false);
  assert.deepEqual((await db.collection("wrapped").listDocuments()).map((d) => d.id).sort(), ["heavy", "light"]);

  // A run that stops inside a page resumes there and writes no doc a second time.
  await db.recursiveDelete(db.collection("wrapped"));
  let crashed = false;
  await assert.rejects(() => buildWrappedDocs(db, {apply: true, restart: true, now: NOW, pageSize: 4, concurrency: 1,
    log: quiet, beforeGuardTransaction: async (uid) => {
      if (uid !== "light" || crashed) return;
      crashed = true;
      throw new Error("stopped");
    }}), /stopped/);
  const heavyWritten = (await db.doc(wrappedDocPath("heavy")).get()).updateTime;
  assert.ok(heavyWritten);
  assert.equal((await db.doc(wrappedDocPath("light")).get()).exists, false);
  const resumed = await buildWrappedDocs(db, {apply: true, now: new Date("2026-11-26T00:00:00Z"), pageSize: 4, log: quiet});
  assert.equal(resumed.phase, "built");
  assert.ok((await db.doc(wrappedDocPath("heavy")).get()).updateTime?.isEqual(heavyWritten),
    "the resumed run does not write heavy again");
  assert.ok((await db.doc(wrappedDocPath("light")).get()).exists);

  const again = await buildWrappedDocs(db, {apply: true, now: NOW, log: quiet});
  assert.equal(again.phase, "built", "a finished build does nothing without --restart");

  const sent: string[] = [];
  const sentPayloads: Array<{pushOnly?: boolean}> = [];
  const send = async (payload: unknown, recipient: {uid?: string}) => {
    sent.push(recipient.uid ?? "");
    sentPayloads.push(payload as {pushOnly?: boolean});
    return true;
  };
  await notifyWrapped(db, {apply: true, send, log: quiet});
  assert.deepEqual(sent.sort(), ["heavy", "light"]);
  assert.ok(sentPayloads.every((payload) => payload.pushOnly === true), "the generic helper sends push only");
  await notifyWrapped(db, {apply: true, send, log: quiet});
  assert.equal(sent.length, 2, "a second notify run sends nothing");
  await db.doc(WRAPPED_RUN).update({phase: "building"});
  await assert.rejects(() => notifyWrapped(db, {apply: true, send, log: quiet}), /Finish the build/);
  await db.doc(WRAPPED_RUN).update({phase: "built"});

  // Losing eligibility removes the year doc, but its notice claim survives on the parent.
  const savedLightWalls = await Promise.all(["W1", "W2"].map((id) => db.doc(`usersv2/light/images/${id}`).get()));
  await db.doc("wrapped/light").delete(); // Simulate a legacy doc with no parent marker.
  await Promise.all(["W1", "W2"].map((id) => db.doc(`usersv2/light/images/${id}`).delete()));
  const ineligible = await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet});
  assert.equal(ineligible.removed, 1, "a restart removes a doc whose owner is no longer eligible");
  assert.equal((await db.doc(wrappedDocPath("light")).get()).exists, false);
  assert.ok((await db.doc("wrapped/light").get()).data()?.notifiedAt_2026,
    "removing a legacy notified doc preserves its claim on the parent");
  await Promise.all(savedLightWalls.map((wall, index) =>
    db.doc(`usersv2/light/images/W${index + 1}`).set(wall.data() ?? {})));
  await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet});
  const eligibleAgain = (await db.doc(wrappedDocPath("light")).get()).data();
  assert.ok(eligibleAgain, "the user becomes eligible again");
  assert.ok(eligibleAgain.notifiedAt, "the rebuilt year doc restores its durable notification marker");
  await notifyWrapped(db, {apply: true, send, log: quiet});
  assert.equal(sent.length, 2, "ineligible then eligible rebuilds do not send a second notice");
  assert.ok((await db.doc(wrappedDocPath("heavy")).get()).data()?.notifiedAt, "a rebuild keeps notifiedAt");

  // Close the deletion barrier after signal reads but before the guarded write transaction starts.
  await db.doc(wrappedDocPath("heavy")).delete();
  let closedDuringWrite = false;
  await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet,
    beforeGuardTransaction: async (uid, operation) => {
      if (uid !== "heavy" || operation !== "write" || closedDuringWrite) return;
      closedDuringWrite = true;
      await db.doc("creatorDeletionState/heavy").set({closed: true});
      await db.recursiveDelete(db.doc(wrappedDocPath("heavy")));
    }});
  assert.equal(closedDuringWrite, true);
  assert.equal((await db.doc(wrappedDocPath("heavy")).get()).exists, false,
    "the guarded write sees the closed deletion barrier and cannot recreate Wrapped");

  // A same-endMs restart takes ownership while old cleanup is paused before its guarded delete transaction.
  await db.doc("creatorDeletionState/heavy").delete();
  await Promise.all(["W1", "W2"].map((id) => db.doc(`usersv2/light/images/${id}`).delete()));
  let restartedDuringRemove = false;
  const stale = await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet,
    beforeGuardTransaction: async (uid, operation) => {
      if (uid !== "light" || operation !== "remove" || restartedDuringRemove) return;
      restartedDuringRemove = true;
      await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet});
    }});
  assert.equal(restartedDuringRemove, true);
  assert.equal(stale.phase, "superseded", "the stale runner stops after a same-window restart takes ownership");
  assert.equal((await db.doc(WRAPPED_RUN).get()).data()?.phase, "built");
  await clear();
});

test("focused Wrapped regressions: orphan restart, exact-fit pages, concurrent runners, same-endMs restart", {
  skip: !process.env.FIRESTORE_EMULATOR_HOST,
}, async () => {
  const quiet = () => undefined;

  await clear();
  // No usersv2/orphan doc and no wrappedRuns checkpoint: the orphan is found through its window action and year doc.
  await db.doc("aiGenerations/orphan_ai").set({userId: "orphan", createdAt: at("2026-06-01"),
    imageUrl: "https://img/o.jpg", watermarkedImageUrl: "https://img/o-w.jpg"});
  await db.doc(wrappedDocPath("orphan")).set({uid: "orphan", year: 2026, notifiedAt: at("2026-11-20")});
  const orphan = await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet});
  assert.equal(orphan.phase, "built");
  assert.equal(orphan.scanned, 1);
  assert.equal(orphan.skipped, 1, "a missing account is skipped");
  assert.equal(orphan.removed, 1, "a restart removes the orphan year doc");
  assert.equal((await db.doc(wrappedDocPath("orphan")).get()).exists, false);
  assert.ok((await db.doc("wrapped/orphan").get()).data()?.notifiedAt_2026,
    "the notice claim moves to the parent marker");
  await clear();

  // An exact-fit maxPages page must finish the build without a third, empty page.
  await seed();
  const first = await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, pageSize: 2, maxPages: 1,
    log: quiet});
  assert.equal(first.phase, "building");
  assert.equal(first.cursor, "heavy");
  const second = await buildWrappedDocs(db, {apply: true, now: NOW, pageSize: 2, maxPages: 1, log: quiet});
  assert.equal(second.phase, "built");
  assert.equal(second.cursor, null);
  assert.equal(second.scanned, 2, "light and quiet finish the build on the last page");
  await clear();

  // A second runner without --restart joins the same build. It must not rewrite heavy, and the outer runner stops.
  await seed();
  const state: {launched: boolean; heavyBefore?: admin.firestore.Timestamp; inner: Array<{phase: string}>} =
    {launched: false, inner: []};
  const outer = await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, pageSize: 4, concurrency: 1,
    log: quiet,
    beforeGuardTransaction: async (uid, operation) => {
      if (uid !== "light" || operation !== "write" || state.launched) return;
      state.launched = true;
      state.heavyBefore = (await db.doc(wrappedDocPath("heavy")).get()).updateTime;
      state.inner.push(await buildWrappedDocs(db, {apply: true, now: NOW, pageSize: 4, log: quiet}));
    }});
  assert.equal(state.launched, true);
  assert.equal(state.inner[0]?.phase, "built", "the second runner finishes the shared build");
  assert.equal(outer.phase, "superseded", "the outer runner stops when the checkpoint moved");
  assert.ok(state.heavyBefore);
  assert.ok((await db.doc(wrappedDocPath("heavy")).get()).updateTime?.isEqual(state.heavyBefore),
    "heavy is written once, not rewritten by the second runner");
  await clear();

  // A same-endMs restart writes heavy under a new runId and keeps the notice claim.
  await seed();
  await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet});
  const notifiedAt = at("2026-11-20");
  await db.doc("wrapped/heavy").set({notifiedAt_2026: notifiedAt}, {merge: true});
  await db.doc(wrappedDocPath("heavy")).update({notifiedAt});
  const before = await db.doc(wrappedDocPath("heavy")).get();
  const beforeRunId = before.data()?.runId;
  const beforeUpdate = before.updateTime;
  assert.ok(beforeRunId);
  assert.ok(beforeUpdate);
  const rebuilt = await buildWrappedDocs(db, {apply: true, restart: true, now: NOW, log: quiet});
  assert.equal(rebuilt.phase, "built");
  const after = await db.doc(wrappedDocPath("heavy")).get();
  assert.notEqual(after.data()?.runId, beforeRunId, "the restart writes heavy under a new runId");
  assert.equal(after.updateTime?.isEqual(beforeUpdate), false, "the restart rewrites heavy");
  assert.equal(after.data()?.notifiedAt?.toMillis(), notifiedAt.toMillis(), "the rebuild keeps notifiedAt");
  await clear();
});
