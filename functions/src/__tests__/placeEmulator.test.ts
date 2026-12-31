import assert from "node:assert/strict";
import test, {type TestContext} from "node:test";
import {randomUUID} from "node:crypto";
import * as admin from "firebase-admin";
import {db} from "../common";
import {weekBounds, weekKey} from "../economy";
import {
  compactCanvas, compactChunk, freezeCanvas, hourKey, myFinalPixels, PLACE_BASE_COOLDOWN_MS, PLACE_CHUNK_PIXELS,
  PLACE_CHUNKS, PLACE_HEIGHT, PLACE_PALETTE, PLACE_WIDTH, placeCooldownMs, placeIo, placePixelFor, pixelSlot, renderCanvas,
  purgeFrozenSnapshots, removePlaceOwnership, rollbackArea, runPlaceTick, sendPlacePush,
} from "../place";

const emulator = !!process.env.FIRESTORE_EMULATOR_HOST;
const HOUR = 3_600_000;
const req = () => `req-${randomUUID()}`;

test("cooldown: 3 minutes, 15 s off at a 7 day streak, 30 s off at 30 days, nothing else changes it", () => {
  assert.equal(placeCooldownMs(0), PLACE_BASE_COOLDOWN_MS);
  assert.equal(placeCooldownMs(6), 180_000);
  assert.equal(placeCooldownMs(7), 165_000);
  assert.equal(placeCooldownMs(29), 165_000);
  assert.equal(placeCooldownMs(30), 150_000);
  assert.equal(placeCooldownMs(400), 150_000);
});

test("pixelSlot splits the canvas into 15 bands of 13 rows", () => {
  assert.deepEqual(pixelSlot(0, 0), {chunk: 0, offset: 0});
  assert.deepEqual(pixelSlot(89, 12), {chunk: 0, offset: PLACE_CHUNK_PIXELS - 1});
  assert.deepEqual(pixelSlot(0, 13), {chunk: 1, offset: 0});
  assert.deepEqual(pixelSlot(89, PLACE_HEIGHT - 1), {chunk: 14, offset: PLACE_CHUNK_PIXELS - 1});
});

test("compactChunk applies the overlay and ignores bad letters and offsets", () => {
  const out = compactChunk("b".repeat(10), {"0": "x", "5": "z", "9999": "c", "-1": "c", "3": "cc"});
  assert.equal(out.length, PLACE_CHUNK_PIXELS);
  assert.equal(out.slice(0, 11), "xbbbbbbbbba");
  assert.equal(compactChunk(undefined, undefined), "a".repeat(PLACE_CHUNK_PIXELS));
});

test("renderCanvas is 1440 x 3120 with sharp squares of the palette colours", async () => {
  const {default: sharp} = await import("sharp");
  const pixels = Array.from({length: PLACE_WIDTH * PLACE_HEIGHT}, (_, i) => String.fromCharCode(97 + (i % 24))).join("");
  const png = await renderCanvas(pixels, 16);
  const metadata = await sharp(png).metadata();
  assert.equal(metadata.format, "png");
  assert.equal(metadata.isPalette, true);
  assert.ok(png.length < 150_000, `expected palette PNG (${png.length} B) to stay compact`);
  const {data, info} = await sharp(png).raw().toBuffer({resolveWithObject: true});
  assert.equal(info.width, 1440);
  assert.equal(info.height, 3120);
  const at = (x: number, y: number) => {
    const i = (y * info.width + x) * info.channels;
    return "#" + [data[i], data[i + 1], data[i + 2]].map((v) => v.toString(16).padStart(2, "0").toUpperCase()).join("");
  };
  // Canvas pixel (1, 0) is palette 1; its whole 16 x 16 square, edges included, has that one colour.
  assert.equal(at(16, 0), PLACE_PALETTE[1]);
  assert.equal(at(31, 15), PLACE_PALETTE[1]);
  assert.equal(at(32, 0), PLACE_PALETTE[2]);
  // Canvas pixel (5, 2) is index 185, palette 185 % 24 = 17.
  assert.equal(at(5 * 16 + 8, 2 * 16 + 8), PLACE_PALETTE[17]);
});

async function setup(t: TestContext, opts: {open?: boolean; enabled?: boolean} = {}) {
  const key = weekKey(Date.now());
  await db.recursiveDelete(db.collection("placeCanvases").doc(key));
  const users: string[] = [];
  t.after(async () => {
    await db.recursiveDelete(db.collection("placeCanvases").doc(key));
    await Promise.all(users.flatMap((uid) => [
      db.collection("usersv2").doc(uid).delete(), db.collection("placeUsers").doc(`${key}_${uid}`).delete(),
      db.collection("placeBans").doc(uid).delete(),
    ]));
  });
  if (opts.open !== false) {
    await db.collection("placeCanvases").doc(key).set({
      weekKey: key, status: "open", startsAt: Date.now() - 2 * HOUR, endsAt: Date.now() + HOUR,
    });
  }
  t.mock.method(placeIo, "enabled", async () => opts.enabled !== false);
  t.mock.method(placeIo, "account", async () => ({createdMs: Date.now() - 3 * 86_400_000, member: true}));
  const user = async (data: Record<string, unknown> = {}) => {
    const uid = `place_${randomUUID().replace(/-/g, "")}`;
    users.push(uid);
    await db.collection("usersv2").doc(uid).set({coins: 0, ...data});
    return uid;
  };
  const chunk = async (n: number) => (await db.doc(`placeCanvases/${key}/chunks/${n}`).get()).data();
  const owners = async (n: number) => (await db.doc(`placeCanvases/${key}/owners/${n}`).get()).data()?.o ?? {};
  const me = async (uid: string) => (await db.collection("placeUsers").doc(`${key}_${uid}`).get()).data();
  return {key, user, chunk, owners, me};
}

const emu = {skip: emulator ? false : "needs FIRESTORE_EMULATOR_HOST"};

test("a placement writes the pixel, the owner and the cooldown", emu, async (t) => {
  const {user, chunk, owners, me} = await setup(t);
  const uid = await user();
  const before = Date.now();
  const res = await placePixelFor(uid, {x: 3, y: 14, colour: 8, requestId: req()});
  assert.equal(res.ok, true);
  assert.equal((await chunk(1))?.d?.["93"], "i");
  assert.equal((await owners(1))["93"], uid);
  const mine = await me(uid);
  assert.equal(mine?.count, 1);
  assert.ok(mine?.nextAtMs >= before + PLACE_BASE_COOLDOWN_MS);
});

test("the cooldown refuses a second pixel, then lets it through once it ends", emu, async (t) => {
  const {key, user, me} = await setup(t);
  const uid = await user();
  assert.equal((await placePixelFor(uid, {x: 0, y: 0, colour: 1, requestId: req()})).ok, true);
  const refused = await placePixelFor(uid, {x: 1, y: 0, colour: 1, requestId: req()});
  assert.equal(refused.ok, false);
  assert.equal(refused.ok === false && refused.reason, "place_cooldown");
  assert.equal(refused.ok === false && refused.nextAtMs, (await me(uid))?.nextAtMs);
  const first = await me(uid);
  assert.ok(first?.firstAtMs > 0);
  await db.collection("placeUsers").doc(`${key}_${uid}`).update({nextAtMs: Date.now() - 1});
  assert.equal((await placePixelFor(uid, {x: 1, y: 0, colour: 1, requestId: req()})).ok, true);
  const second = await me(uid);
  assert.equal(second?.count, 2);
  assert.equal(second?.firstAtMs, first?.firstAtMs);
});

test("coins and Pro do not shorten the cooldown; the streak does", emu, async (t) => {
  const {user, me} = await setup(t);
  const rich = await user({coins: 1_000_000, premium: true});
  const streaker = await user({coinState: {streakCount: 30, lastDailyClaimDate: new Date().toISOString().slice(0, 10), streakTimezoneOffsetMinutes: 0}});
  await placePixelFor(rich, {x: 0, y: 0, colour: 1, requestId: req()});
  await placePixelFor(streaker, {x: 1, y: 0, colour: 1, requestId: req()});
  assert.equal((await me(rich))?.cooldownMs, 180_000);
  assert.equal((await me(streaker))?.cooldownMs, 150_000);
});

test("bounds and palette are checked", emu, async (t) => {
  const {user} = await setup(t);
  const uid = await user();
  for (const bad of [
    {x: PLACE_WIDTH, y: 0, colour: 0}, {x: -1, y: 0, colour: 0}, {x: 0, y: PLACE_HEIGHT, colour: 0},
    {x: 0.5, y: 0, colour: 0}, {x: 0, y: 0, colour: 24}, {x: 0, y: 0, colour: -1}, {x: "1", y: 0, colour: 0},
  ]) {
    await assert.rejects(placePixelFor(uid, {...bad, requestId: req()}), /invalid/, JSON.stringify(bad));
  }
  await assert.rejects(placePixelFor(uid, {x: 0, y: 0, colour: 0, requestId: "x"}), /requestId/);
});

test("banned, deleted, too new, guests, flag off and a closed canvas are refused", emu, async (t) => {
  const {key, user} = await setup(t);
  const banned = await user();
  await db.collection("placeBans").doc(banned).set({by: "admin"});
  const reason = async (uid: string) => {
    const res = await placePixelFor(uid, {x: 0, y: 0, colour: 1, requestId: req()});
    return res.ok ? "ok" : res.reason;
  };
  assert.equal(await reason(banned), "place_banned");
  assert.equal(await reason(await user({deleted: true})), "place_guest");
  t.mock.method(placeIo, "account", async () => ({createdMs: Date.now() - 1000, member: true}));
  assert.equal(await reason(await user()), "place_too_new");
  t.mock.method(placeIo, "account", async () => ({createdMs: 0, member: false}));
  assert.equal(await reason(await user()), "place_guest");
  t.mock.method(placeIo, "account", async () => ({createdMs: 0, member: true}));
  await db.collection("placeCanvases").doc(key).update({endsAt: Date.now() - 1});
  assert.equal(await reason(await user()), "place_closed");
  t.mock.method(placeIo, "enabled", async () => false);
  assert.equal(await reason(await user()), "place_disabled");
});

test("a repeated requestId returns the first result and does not place twice", emu, async (t) => {
  const {user, me} = await setup(t);
  const uid = await user();
  const id = req();
  const first = await placePixelFor(uid, {x: 4, y: 4, colour: 2, requestId: id});
  const again = await placePixelFor(uid, {x: 4, y: 4, colour: 2, requestId: id});
  assert.equal(again.ok && again.duplicate, true);
  assert.equal(again.ok && again.nextAtMs, first.ok && first.nextAtMs);
  assert.equal((await me(uid))?.count, 1);
  await assert.rejects(placePixelFor(uid, {x: 5, y: 4, colour: 2, requestId: id}), /another pixel/);
});

test("50 users on one pixel: all land, the last write wins, owner and colour agree, no cooldown is lost", emu, async (t) => {
  const {user, chunk, owners, me} = await setup(t);
  const uids = await Promise.all(Array.from({length: 50}, () => user()));
  const results = await Promise.all(uids.map((uid, i) =>
    placePixelFor(uid, {x: 10, y: 20, colour: i % 24, requestId: req()})));
  assert.equal(results.filter((r) => r.ok).length, 50);
  const {chunk: n, offset} = pixelSlot(10, 20);
  const colour = (await chunk(n))?.d?.[String(offset)];
  const owner = (await owners(n))[String(offset)];
  const winner = await me(owner);
  assert.equal(String.fromCharCode(97 + winner?.last?.colour), colour);
  for (const uid of uids) {
    const mine = await me(uid);
    assert.equal(mine?.count, 1);
    assert.ok(mine?.nextAtMs > Date.now());
  }
});

test("50 parallel requests from one user place exactly one pixel", emu, async (t) => {
  const {user, me} = await setup(t);
  const uid = await user();
  const results = await Promise.all(Array.from({length: 50}, (_, i) =>
    placePixelFor(uid, {x: i, y: 0, colour: 3, requestId: req()})));
  assert.equal(results.filter((r) => r.ok).length, 1);
  assert.ok(results.filter((r) => !r.ok).every((r) => !r.ok && r.reason === "place_cooldown"));
  assert.equal((await me(uid))?.count, 1);
});

test("transaction lock timeout returns cooldown or duplicate instead of crashing", emu, async (t) => {
  const {user} = await setup(t);
  const uid = await user();
  const id = req();
  const first = await placePixelFor(uid, {x: 0, y: 0, colour: 2, requestId: id});
  assert.equal(first.ok, true);
  t.mock.method(db, "runTransaction", async () => {
    const err = Object.assign(new Error("10 ABORTED: Transaction lock timeout."), {code: 10});
    throw err;
  });
  const dup = await placePixelFor(uid, {x: 0, y: 0, colour: 2, requestId: id});
  assert.equal(dup.ok && dup.duplicate, true);
  const cooled = await placePixelFor(uid, {x: 1, y: 0, colour: 2, requestId: req()});
  assert.equal(!cooled.ok && cooled.reason, "place_cooldown");
});

test("concurrent placements with compaction lose no pixels and keep owners aligned", emu, async (t) => {
  const {key, user, chunk, owners} = await setup(t);
  const uids = await Promise.all(Array.from({length: 15}, () => user()));
  await Promise.all([
    ...uids.map((uid, i) => placePixelFor(uid, {x: i, y: 0, colour: (i % 23) + 1, requestId: req()})),
    compactCanvas(key, Date.now()),
  ]);
  const c0 = await chunk(0);
  const pixels = compactChunk(c0?.base, c0?.d);
  const o0 = await owners(0);
  for (let i = 0; i < uids.length; i += 1) {
    assert.equal(pixels[i], String.fromCharCode(97 + (i % 23) + 1));
    assert.equal(o0[String(i)], uids[i]);
  }
});

test("concurrent placements with rollback keep pixels outside the area and align owners", emu, async (t) => {
  const {key, user, chunk, owners} = await setup(t);
  const [griefer, ...outside] = await Promise.all(Array.from({length: 11}, () => user()));
  const snapAt = Date.now() - HOUR;
  await compactCanvas(key, snapAt, () => snapAt);
  await placePixelFor(griefer, {x: 2, y: 2, colour: 4, requestId: req()});
  await Promise.all([
    ...outside.map((uid, i) => placePixelFor(uid, {x: 20 + i, y: 2, colour: (i % 23) + 1, requestId: req()})),
    rollbackArea(key, {x0: 0, y0: 0, x1: 9, y1: 9}, 1, "admin", Date.now()),
  ]);
  const c0 = await chunk(0);
  const pixels = compactChunk(c0?.base, c0?.d);
  const o0 = await owners(0);
  const griefOffset = pixelSlot(2, 2).offset;
  assert.equal(pixels[griefOffset], "a");
  assert.equal(o0[String(griefOffset)], undefined);
  for (let i = 0; i < outside.length; i += 1) {
    const off = pixelSlot(20 + i, 2).offset;
    assert.equal(pixels[off], String.fromCharCode(97 + (i % 23) + 1));
    assert.equal(o0[String(off)], outside[i]);
  }
});

test("compaction folds the overlay into the base and snapshots chunk and owners", emu, async (t) => {
  const {key, user, chunk} = await setup(t);
  const uid = await user();
  await placePixelFor(uid, {x: 2, y: 0, colour: 5, requestId: req()});
  const now = Date.now();
  await compactCanvas(key, now);
  const c0 = await chunk(0);
  assert.equal(c0?.base[2], "f");
  assert.deepEqual(c0?.d, {});
  const snap = (await db.doc(`placeCanvases/${key}/snapshots/${hourKey(now)}_0`).get()).data();
  assert.equal(snap?.base, c0?.base);
  assert.equal(snap?.owners["2"], uid);
});

test("rollback restores an area and its owners from the snapshot and leaves the rest", emu, async (t) => {
  const {key, user, chunk, owners} = await setup(t);
  const [good, griefer] = await Promise.all([user(), user()]);
  await placePixelFor(good, {x: 5, y: 12, colour: 14, requestId: req()});
  const snapAt = Date.now() - HOUR;
  await compactCanvas(key, snapAt, () => snapAt);
  // The griefer paints over the good pixel, a pixel in the next band, and one outside the area.
  for (const [x, y] of [[5, 12], [6, 13], [40, 40]]) {
    await db.collection("placeUsers").doc(`${key}_${griefer}`).set({nextAtMs: 0}, {merge: true});
    assert.equal((await placePixelFor(griefer, {x, y, colour: 4, requestId: req()})).ok, true);
  }
  const result = await rollbackArea(key, {x0: 0, y0: 10, x1: 9, y1: 14}, 1, "admin", Date.now());
  assert.equal(result.snapshotHour, hourKey(snapAt));
  assert.equal(result.changed, 2);
  const c0 = await chunk(0);
  const c1 = await chunk(1);
  assert.equal(c0?.base[pixelSlot(5, 12).offset], "o");
  assert.equal(c1?.base[pixelSlot(6, 13).offset], "a");
  assert.equal((await owners(0))[String(pixelSlot(5, 12).offset)], good);
  assert.equal((await owners(1))[String(pixelSlot(6, 13).offset)], undefined);
  const {chunk: far, offset} = pixelSlot(40, 40);
  assert.equal(compactChunk((await chunk(far))?.base, (await chunk(far))?.d)[offset], "e");
});

test("rollback with no snapshot that old is refused on an old canvas", emu, async (t) => {
  const {key} = await setup(t);
  await assert.rejects(rollbackArea(key, {x0: 0, y0: 0, x1: 1, y1: 1}, 1, "admin", Date.now()), /No snapshot/);
});

test("the tick freezes an ended canvas, renders it, and find my pixels returns only mine", emu, async (t) => {
  const {key, user} = await setup(t);
  const [a, b] = await Promise.all([user(), user()]);
  await placePixelFor(a, {x: 0, y: 0, colour: 8, requestId: req()});
  await placePixelFor(b, {x: 1, y: 0, colour: 18, requestId: req()});
  const uploads: Record<string, number> = {};
  t.mock.method(placeIo, "upload", async (object: string, bytes: Buffer) => {
    uploads[object] = bytes.length;
    return `https://img.test/${object}`;
  });
  const pushes: unknown[] = [];
  t.mock.method(placeIo, "notify", async (payload: unknown) => {
    pushes.push(payload);
    return true;
  });
  t.mock.method(placeIo, "pushEnabled", async () => false);
  await db.collection("placeCanvases").doc(key).update({endsAt: Date.now() - 1});
  assert.equal(await freezeCanvas(key, Date.now()), true);
  assert.equal(await freezeCanvas(key, Date.now()), false);
  const meta = (await db.collection("placeCanvases").doc(key).get()).data();
  assert.equal(meta?.status, "frozen");
  assert.equal(meta?.final.length, PLACE_WIDTH * PLACE_HEIGHT);
  assert.equal(meta?.final.slice(0, 3), "isa");
  assert.equal(meta?.contributors, 2);
  assert.equal(meta?.placements, 2);
  assert.equal(meta?.wallUrl, `https://img.test/place/${key}/wall.png`);
  assert.ok(uploads[`place/${key}/wall.png`] > 0);
  assert.deepEqual(await myFinalPixels(key, a), [0]);
  assert.deepEqual(await myFinalPixels(key, b), [1]);
  const late = await placePixelFor(a, {x: 2, y: 0, colour: 8, requestId: req()});
  assert.equal(!late.ok && late.reason, "place_closed");

  assert.equal(await sendPlacePush(key, Date.now()), false, "push flag off");
  t.mock.method(placeIo, "pushEnabled", async () => true);
  await db.doc("placeState/push").delete();
  assert.equal(await sendPlacePush(key, Date.now()), true);
  assert.equal(await sendPlacePush(key, Date.now()), false, "once per canvas");
  assert.equal(pushes.length, 1);
  await db.doc("placeState/push").delete();
});

test("a delayed retry of an older request id is still a duplicate", emu, async (t) => {
  const {key, user, me} = await setup(t);
  const uid = await user();
  const first = req();
  await placePixelFor(uid, {x: 1, y: 1, colour: 2, requestId: first});
  await db.collection("placeUsers").doc(`${key}_${uid}`).update({nextAtMs: Date.now() - 1});
  await placePixelFor(uid, {x: 2, y: 1, colour: 3, requestId: req()});
  const again = await placePixelFor(uid, {x: 1, y: 1, colour: 2, requestId: first});
  assert.equal(again.ok && again.duplicate, true);
  assert.equal((await me(uid))?.count, 2);
});


test("rollback never restores from an hour whose snapshot is missing a chunk", emu, async (t) => {
  const {key, user, chunk} = await setup(t);
  const uid = await user();
  await placePixelFor(uid, {x: 5, y: 12, colour: 14, requestId: req()});
  const snapAt = Date.now() - HOUR;
  await compactCanvas(key, snapAt, () => snapAt);
  await db.doc(`placeCanvases/${key}/snapshots/${hourKey(snapAt)}_1`).delete();
  const before = (await chunk(0))?.base;
  await assert.rejects(rollbackArea(key, {x0: 0, y0: 10, x1: 9, y1: 14}, 1, "admin", Date.now()), /No snapshot/);
  assert.equal((await chunk(0))?.base, before);
});

test("rollback skips a snapshot taken after targetMs in the same hour", emu, async (t) => {
  const {key, user, chunk, owners} = await setup(t);
  const griefer = await user();
  const hourStart = Math.floor(Date.now() / HOUR) * HOUR;
  const cleanAt = hourStart - 2 * HOUR + 5 * 60_000;
  const griefSnapAt = hourStart - HOUR + 5 * 60_000;
  const rollbackAt = hourStart + 2 * 60_000;
  await db.collection("placeCanvases").doc(key).update({startsAt: hourStart - 3 * HOUR, endsAt: hourStart + 2 * HOUR});
  await compactCanvas(key, cleanAt, () => cleanAt);
  await placePixelFor(griefer, {x: 5, y: 12, colour: 4, requestId: req()});
  await compactCanvas(key, griefSnapAt, () => griefSnapAt);
  const result = await rollbackArea(key, {x0: 0, y0: 10, x1: 9, y1: 14}, 1, "admin", rollbackAt);
  assert.equal(result.snapshotHour, hourKey(cleanAt));
  assert.equal((await chunk(0))?.base[pixelSlot(5, 12).offset], "a");
  assert.equal((await owners(0))[String(pixelSlot(5, 12).offset)], undefined);
});

test("a failed push keeps its claim and is never sent again, and a later canvas can still send", emu, async (t) => {
  const {key} = await setup(t);
  await db.collection("placeCanvases").doc(key).update({
    status: "frozen", contributors: 1, placements: 1, thumbUrl: "https://img.test/t.png",
  });
  await db.doc("placeState/push").delete();
  t.after(() => db.doc("placeState/push").delete().then(() => undefined));
  t.mock.method(placeIo, "pushEnabled", async () => true);
  let calls = 0;
  t.mock.method(placeIo, "notify", async () => (calls += 1) > 1);
  await runPlaceTick(Date.now());
  await runPlaceTick(Date.now());
  await runPlaceTick(Date.now());
  // The failed send may have reached FCM, so it is not repeated.
  assert.equal(calls, 1);
  const meta = (await db.collection("placeCanvases").doc(key).get()).data();
  assert.equal(meta?.pushSentAtMs, undefined);
  assert.ok(meta?.pushClaimAtMs > 0);
  assert.ok(meta?.pushFailedAtMs > 0);
  // The global claim was freed and no send was recorded, so another frozen canvas can push now.
  const other = "2026-W02";
  await db.collection("placeCanvases").doc(other).set({
    weekKey: other, status: "frozen", contributors: 1, placements: 1, thumbUrl: "https://img.test/o.png",
  });
  t.after(() => db.collection("placeCanvases").doc(other).delete().then(() => undefined));
  assert.equal(await sendPlacePush(other, Date.now()), true);
  assert.equal(calls, 2);
});

test("an empty frozen canvas never sends a push", emu, async (t) => {
  const {key} = await setup(t);
  await db.collection("placeCanvases").doc(key).update({
    status: "frozen", contributors: 0, placements: 0, thumbUrl: "https://img.test/t.png",
  });
  await db.doc("placeState/push").delete();
  t.after(() => db.doc("placeState/push").delete().then(() => undefined));
  t.mock.method(placeIo, "pushEnabled", async () => true);
  let calls = 0;
  t.mock.method(placeIo, "notify", async () => {
    calls += 1;
    return true;
  });
  assert.equal(await sendPlacePush(key, Date.now()), false);
  assert.equal(calls, 0);
});

test("concurrent pushes across two frozen canvases honour the 6 day gap", emu, async (t) => {
  const {key} = await setup(t);
  const other = "2026-W01";
  await db.collection("placeCanvases").doc(key).update({
    status: "frozen", contributors: 2, placements: 3, thumbUrl: "https://img.test/a.png",
  });
  await db.collection("placeCanvases").doc(other).set({
    weekKey: other, status: "frozen", contributors: 2, placements: 3, thumbUrl: "https://img.test/b.png",
  });
  await db.doc("placeState/push").delete();
  t.after(async () => {
    await db.collection("placeCanvases").doc(other).delete();
    await db.doc("placeState/push").delete();
  });
  t.mock.method(placeIo, "pushEnabled", async () => true);
  let calls = 0;
  t.mock.method(placeIo, "notify", async () => {
    calls += 1;
    await new Promise((resolve) => setTimeout(resolve, 40));
    return true;
  });
  const now = Date.now();
  const results = await Promise.all([sendPlacePush(key, now), sendPlacePush(other, now)]);
  assert.equal(results.filter(Boolean).length, 1);
  assert.equal(calls, 1);
});

test("the tick opens this week's canvas only while the flag is on", emu, async (t) => {
  const {key} = await setup(t, {open: false, enabled: false});
  await runPlaceTick(Date.now());
  assert.equal((await db.collection("placeCanvases").doc(key).get()).exists, false);
  t.mock.method(placeIo, "enabled", async () => true);
  await runPlaceTick(Date.now());
  const meta = (await db.collection("placeCanvases").doc(key).get()).data();
  assert.equal(meta?.status, "open");
  assert.equal((await db.doc(`placeCanvases/${key}/chunks/14`).get()).exists, true);
});

test("the tick still opens this week's canvas when freezing last week fails, then rethrows", emu, async (t) => {
  const {key} = await setup(t, {open: false});
  const last = weekKey(weekBounds(Date.now()).start - 1);
  await db.collection("placeCanvases").doc(last).set({weekKey: last, status: "open", startsAt: 0, endsAt: 1});
  t.after(() => db.recursiveDelete(db.collection("placeCanvases").doc(last)));
  t.mock.method(placeIo, "upload", async () => {
    throw new Error("r2 down");
  });
  await assert.rejects(runPlaceTick(Date.now()), /r2 down/);
  assert.equal((await db.collection("placeCanvases").doc(key).get()).data()?.status, "open");
  assert.equal((await db.collection("placeCanvases").doc(last).get()).data()?.status, "open");
});

test("a snapshot's atMs is taken after its read, not at the tick start", emu, async (t) => {
  const {key} = await setup(t);
  const reads = t.mock.method(admin.firestore.Transaction.prototype, "getAll");
  const readsSeenByClock: number[] = [];
  await compactCanvas(key, Date.now(), () => {
    readsSeenByClock.push(reads.mock.callCount());
    return Date.now();
  });
  // Each chunk's transaction reads first and only then samples the clock for that chunk's atMs.
  assert.deepEqual(readsSeenByClock, Array.from({length: PLACE_CHUNKS}, (_, i) => i + 1));
});

test("a long-broken streak gets the base cooldown, a live one the reduced cooldown", emu, async (t) => {
  const {user, me} = await setup(t);
  const day = (ago: number) => new Date(Date.now() - ago * 86_400_000).toISOString().slice(0, 10);
  const stale = await user({coinState: {streakCount: 30, lastDailyClaimDate: day(21), streakTimezoneOffsetMinutes: 0}});
  const live = await user({coinState: {streakCount: 30, lastDailyClaimDate: day(0), streakTimezoneOffsetMinutes: 0}});
  await placePixelFor(stale, {x: 0, y: 0, colour: 1, requestId: req()});
  await placePixelFor(live, {x: 1, y: 0, colour: 1, requestId: req()});
  assert.equal((await me(stale))?.cooldownMs, 180_000);
  assert.equal((await me(live))?.cooldownMs, 150_000);
});

test("weekKey in a placement: bad format is refused, other week is closed without a write, same or absent places", emu, async (t) => {
  const {key, user, chunk, me} = await setup(t);
  const uid = await user();
  await assert.rejects(placePixelFor(uid, {x: 0, y: 0, colour: 1, requestId: req(), weekKey: "2026-13"}), /weekKey/);
  const other = weekKey(Date.now() - 14 * 86_400_000);
  const closed = await placePixelFor(uid, {x: 0, y: 0, colour: 1, requestId: req(), weekKey: other});
  assert.equal(!closed.ok && closed.reason, "place_closed");
  assert.equal(await me(uid), undefined);
  assert.equal((await chunk(0))?.d, undefined);
  assert.equal((await placePixelFor(uid, {x: 0, y: 0, colour: 1, requestId: req(), weekKey: key})).ok, true);
  await db.collection("placeUsers").doc(`${key}_${uid}`).update({nextAtMs: Date.now() - 1});
  assert.equal((await placePixelFor(uid, {x: 1, y: 0, colour: 1, requestId: req()})).ok, true);
});

test("a retry of a request that landed last week is a duplicate, not a new pixel", emu, async (t) => {
  const {user, chunk} = await setup(t);
  const uid = await user();
  const other = weekKey(Date.now() - 7 * 86_400_000);
  const id = req();
  await db.collection("placeUsers").doc(`${other}_${uid}`).set({
    uid, weekKey: other, recent: [{id, x: 4, y: 2, colour: 3, nextAtMs: 123, cooldownMs: 180_000}],
  });
  t.after(() => db.collection("placeUsers").doc(`${other}_${uid}`).delete().then(() => undefined));
  const res = await placePixelFor(uid, {x: 4, y: 2, colour: 3, requestId: id, weekKey: other});
  assert.equal(res.ok && res.duplicate, true);
  assert.equal((await chunk(0))?.d, undefined);
});

test("a push claim that is old and never finished is not sent again", emu, async (t) => {
  const {key} = await setup(t);
  await db.collection("placeCanvases").doc(key).update({
    status: "frozen", contributors: 1, placements: 1, thumbUrl: "https://img.test/t.png",
    pushClaimAtMs: Date.now() - 2 * HOUR,
  });
  await db.doc("placeState/push").delete();
  t.after(() => db.doc("placeState/push").delete().then(() => undefined));
  t.mock.method(placeIo, "pushEnabled", async () => true);
  let calls = 0;
  t.mock.method(placeIo, "notify", async () => {
    calls += 1;
    return true;
  });
  assert.equal(await sendPlacePush(key, Date.now()), false);
  assert.equal(calls, 0);
});

test("the tick's snapshot atMs counts the time spent on last week before the compaction", emu, async (t) => {
  const {key} = await setup(t);
  t.mock.method(placeIo, "pushEnabled", async () => {
    await new Promise((resolve) => setTimeout(resolve, 300));
    return false;
  });
  const start = Date.now();
  await runPlaceTick(start);
  const snaps = await db.collection(`placeCanvases/${key}/snapshots`).get();
  const atMs = Math.max(...snaps.docs.filter((doc) => doc.id.endsWith("_0")).map((doc) => doc.data().atMs));
  // Two push checks of 300 ms ran before the compaction read the chunk.
  assert.ok(atMs >= start + 600, `atMs ${atMs} should be at least ${start + 600}`);
});

test("a snapshot's atMs is the real time after its read, even when the caller sampled nowMs earlier", emu, async (t) => {
  const {key} = await setup(t);
  const sampled = Date.now();
  // The process pauses between sampling nowMs and the compaction, as a scheduler can.
  await new Promise((resolve) => setTimeout(resolve, 300));
  const called = Date.now();
  await compactCanvas(key, sampled);
  const snap = (await db.doc(`placeCanvases/${key}/snapshots/${hourKey(sampled)}_0`).get()).data();
  assert.ok(snap?.atMs >= called, `atMs ${snap?.atMs} should be at least ${called}`);
});

test("deleting an account blanks its uid in owners and snapshots and keeps colours and other owners", emu, async (t) => {
  const {key, user, chunk, owners} = await setup(t);
  const [gone, stays] = await Promise.all([user(), user()]);
  await placePixelFor(gone, {x: 0, y: 0, colour: 8, requestId: req()});
  await placePixelFor(stays, {x: 1, y: 0, colour: 18, requestId: req()});
  // The cooldown would refuse the second placement and leave chunk 1 untouched.
  await db.collection("placeUsers").doc(`${key}_${gone}`).set({nextAtMs: 0}, {merge: true});
  assert.equal((await placePixelFor(gone, {x: 0, y: 13, colour: 9, requestId: req()})).ok, true);
  const now = Date.now();
  await compactCanvas(key, now);
  assert.deepEqual(Object.values(await owners(1)), [gone]);
  const colours = [(await chunk(0))?.base, (await chunk(1))?.base];
  const snapPath = `placeCanvases/${key}/snapshots/${hourKey(now)}_0`;
  // Another canvas that already froze and kept no snapshots is scrubbed too.
  const other = `1999-W01-${randomUUID().slice(0, 4)}`;
  t.after(() => db.recursiveDelete(db.collection("placeCanvases").doc(other)));
  await db.doc(`placeCanvases/${other}`).set({weekKey: other, status: "frozen"});
  await db.doc(`placeCanvases/${other}/owners/3`).set({o: {"7": gone, "8": stays}});

  await removePlaceOwnership(gone);
  await removePlaceOwnership(gone);

  assert.deepEqual(await owners(0), {"1": stays});
  assert.deepEqual(await owners(1), {});
  assert.deepEqual((await db.doc(snapPath).get()).data()?.owners, {"1": stays});
  assert.deepEqual((await db.doc(`placeCanvases/${other}/owners/3`).get()).data()?.o, {"8": stays});
  assert.deepEqual([(await chunk(0))?.base, (await chunk(1))?.base], colours);
});

test("a rollback after an account deletion restores the colour but not the uid", emu, async (t) => {
  const {key, user, chunk, owners} = await setup(t);
  const [gone, other] = await Promise.all([user(), user()]);
  await placePixelFor(gone, {x: 5, y: 12, colour: 14, requestId: req()});
  const snapAt = Date.now() - HOUR;
  await compactCanvas(key, snapAt, () => snapAt);
  await placePixelFor(other, {x: 5, y: 12, colour: 4, requestId: req()});
  await removePlaceOwnership(gone);
  await rollbackArea(key, {x0: 5, y0: 12, x1: 5, y1: 12}, 1, "admin", Date.now());
  const offset = pixelSlot(5, 12).offset;
  assert.equal((await chunk(0))?.base[offset], "o");
  assert.equal((await owners(0))[String(offset)], undefined);
  assert.equal(JSON.stringify(await owners(0)).includes(gone), false);
});

test("freezing deletes the snapshots, and a later tick deletes leftovers", emu, async (t) => {
  const {key, user} = await setup(t);
  const uid = await user();
  await placePixelFor(uid, {x: 0, y: 0, colour: 8, requestId: req()});
  await compactCanvas(key, Date.now());
  t.mock.method(placeIo, "upload", async (object: string) => `https://img.test/${object}`);
  t.mock.method(placeIo, "pushEnabled", async () => false);
  const snaps = () => db.collection(`placeCanvases/${key}/snapshots`).get();
  assert.ok((await snaps()).size > 0);
  await db.collection("placeCanvases").doc(key).update({endsAt: Date.now() - 1});
  assert.equal(await freezeCanvas(key, Date.now()), true);
  assert.equal((await snaps()).size, 0);
  // A failed purge leaves snapshots behind; the tick removes them, and an open canvas keeps its own.
  await db.doc(`placeCanvases/${key}/snapshots/leftover_0`).set({base: "a", owners: {"0": uid}, atMs: 1});
  await runPlaceTick(Date.now());
  assert.equal((await snaps()).size, 0);
  await db.collection("placeCanvases").doc(key).update({status: "open"});
  await db.doc(`placeCanvases/${key}/snapshots/leftover_0`).set({base: "a", owners: {}, atMs: 1});
  await purgeFrozenSnapshots(key);
  assert.equal((await snaps()).size, 1);
});

test("a frozen canvas with a pending purge is purged by a tick even weeks later, and a failed purge stays pending", emu, async (t) => {
  const {user} = await setup(t);
  const uid = await user();
  t.mock.method(placeIo, "pushEnabled", async () => false);
  const old = `2000-W01-${randomUUID().slice(0, 4)}`;
  t.after(() => db.recursiveDelete(db.collection("placeCanvases").doc(old)));
  await db.doc(`placeCanvases/${old}`).set({weekKey: old, status: "frozen", snapshotsPending: true});
  await db.doc(`placeCanvases/${old}/snapshots/a_0`).set({base: "a", owners: {"0": uid}, atMs: 1});
  const realDelete = db.recursiveDelete.bind(db);
  let fail = true;
  t.mock.method(db, "recursiveDelete", async (...args: Parameters<typeof realDelete>) => {
    if (fail) throw new Error("purge down");
    return realDelete(...args);
  });
  await runPlaceTick(Date.now());
  assert.equal((await db.collection(`placeCanvases/${old}/snapshots`).get()).size, 1);
  assert.equal((await db.doc(`placeCanvases/${old}`).get()).data()?.snapshotsPending, true);
  fail = false;
  await runPlaceTick(Date.now());
  assert.equal((await db.collection(`placeCanvases/${old}/snapshots`).get()).size, 0);
  assert.equal((await db.doc(`placeCanvases/${old}`).get()).data()?.snapshotsPending, undefined);
});

test("a taken-down canvas with a pending purge is purged and leaves the backlog", emu, async (t) => {
  const {user} = await setup(t);
  const uid = await user();
  t.mock.method(placeIo, "pushEnabled", async () => false);
  const removed = `2000-W02-${randomUUID().slice(0, 4)}`;
  t.after(() => db.recursiveDelete(db.collection("placeCanvases").doc(removed)));
  // The purge failed at the freeze, then an admin set `removed` before the next tick.
  await db.doc(`placeCanvases/${removed}`).set({weekKey: removed, status: "removed", snapshotsPending: true});
  await db.doc(`placeCanvases/${removed}/snapshots/a_0`).set({base: "a", owners: {"0": uid}, atMs: 1});
  await runPlaceTick(Date.now());
  assert.equal((await db.collection(`placeCanvases/${removed}/snapshots`).get()).size, 0);
  assert.equal((await db.doc(`placeCanvases/${removed}`).get()).data()?.snapshotsPending, undefined);
});

test("the snapshot scrub runs its transactions in parallel", emu, async (t) => {
  const {key, user} = await setup(t);
  const [gone, stays] = await Promise.all([user(), user()]);
  const refs = Array.from({length: 12}, (_, i) => db.doc(`placeCanvases/${key}/snapshots/p${String(i).padStart(2, "0")}_0`));
  await Promise.all(refs.map((ref) => ref.set({base: "a", owners: {"1": gone, "2": stays}, atMs: 1})));
  const realRun = db.runTransaction.bind(db);
  let inFlight = 0;
  let most = 0;
  t.mock.method(db, "runTransaction", async (...args: Parameters<typeof realRun>) => {
    most = Math.max(most, ++inFlight);
    try {
      return await realRun(...args);
    } finally {
      inFlight -= 1;
    }
  });
  await removePlaceOwnership(gone);
  assert.ok(most > 1, `at most ${most} scrub transaction ran at once`);
  for (const ref of refs) assert.deepEqual((await ref.get()).data()?.owners, {"2": stays});
});

test("freezing marks the purge pending until the snapshots are deleted", emu, async (t) => {
  const {key, user} = await setup(t);
  const uid = await user();
  await placePixelFor(uid, {x: 0, y: 0, colour: 8, requestId: req()});
  await compactCanvas(key, Date.now());
  t.mock.method(placeIo, "upload", async (object: string) => `https://img.test/${object}`);
  const realDelete = db.recursiveDelete.bind(db);
  let down = true;
  t.mock.method(db, "recursiveDelete", async (...args: Parameters<typeof realDelete>) => {
    if (down) throw new Error("purge down");
    return realDelete(...args);
  });
  await db.collection("placeCanvases").doc(key).update({endsAt: Date.now() - 1});
  assert.equal(await freezeCanvas(key, Date.now()), true);
  assert.equal((await db.doc(`placeCanvases/${key}`).get()).data()?.snapshotsPending, true);
  down = false;
  await purgeFrozenSnapshots(key);
  assert.equal((await db.doc(`placeCanvases/${key}`).get()).data()?.snapshotsPending, undefined);
});

test("the snapshot scrub keeps another user's owner that a compaction wrote at the same offset", emu, async (t) => {
  const {key, user} = await setup(t);
  const [gone, other] = await Promise.all([user(), user()]);
  const ref = db.doc(`placeCanvases/${key}/snapshots/x_0`);
  t.after(() => ref.delete().then(() => undefined));
  await ref.set({base: "a", owners: {"3": gone, "4": gone}, atMs: 1});
  const realGet = db.runTransaction.bind(db);
  let rewritten = false;
  // A compaction rewrites the snapshot between the listing and the scrub write.
  t.mock.method(db, "runTransaction", async (...args: Parameters<typeof realGet>) => {
    if (!rewritten) {
      rewritten = true;
      await ref.set({base: "a", owners: {"3": other, "4": gone}, atMs: 2});
    }
    return realGet(...args);
  });
  await removePlaceOwnership(gone);
  assert.deepEqual((await ref.get()).data()?.owners, {"3": other});
});

test("a canvas read that fails after the push claim cannot strand the claim", emu, async (t) => {
  const {key} = await setup(t);
  await db.collection("placeCanvases").doc(key).update({
    status: "frozen", contributors: 3, placements: 3, thumbUrl: "https://img.test/t.png",
  });
  await db.doc("placeState/push").delete();
  t.after(() => db.doc("placeState/push").delete().then(() => undefined));
  t.mock.method(placeIo, "pushEnabled", async () => true);
  const sent: Array<{imageUrl?: string; title?: string; body?: string}> = [];
  t.mock.method(placeIo, "notify", async (payload: {imageUrl?: string; title?: string; body?: string}) => {
    sent.push(payload);
    return true;
  });
  // Any plain document read now throws; the claim transaction reads through the transaction and is not affected.
  const guard = t.mock.method(admin.firestore.DocumentReference.prototype, "get", async () => {
    throw new Error("read failed");
  });
  let result: boolean;
  try {
    result = await sendPlacePush(key, Date.now());
  } finally {
    guard.mock.restore();
  }
  assert.equal(result, true);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].imageUrl, "https://img.test/t.png");
  assert.match(JSON.stringify(sent[0]), /3/);
  assert.ok((await db.collection("placeCanvases").doc(key).get()).data()?.pushSentAtMs > 0);
});

test("a rollback that lands in the middle of an account deletion does not bring the uid back", emu, async (t) => {
  const {key, user, owners} = await setup(t);
  const gone = await user();
  await placePixelFor(gone, {x: 5, y: 12, colour: 14, requestId: req()});
  await compactCanvas(key, Date.now() - HOUR, () => Date.now() - HOUR);
  // The rollback runs right after the first owners doc is scrubbed, while the snapshot still holds the uid.
  const runTransaction = db.runTransaction.bind(db);
  let raced = false;
  t.mock.method(db, "runTransaction", async (...args: Parameters<typeof db.runTransaction>) => {
    const result = await runTransaction(...args);
    if (!raced) {
      raced = true;
      await rollbackArea(key, {x0: 5, y0: 12, x1: 5, y1: 12}, 1, "admin", Date.now());
    }
    return result;
  });
  await removePlaceOwnership(gone);
  assert.equal(raced, true);
  assert.equal(JSON.stringify(await owners(0)).includes(gone), false);
  const snaps = await db.collection(`placeCanvases/${key}/snapshots`).get();
  assert.equal(JSON.stringify(snaps.docs.map((snap) => snap.data().owners)).includes(gone), false);
});

test("deleting an account that never placed a pixel opens no transaction", emu, async (t) => {
  const {key, user, owners} = await setup(t);
  const [never, stays] = await Promise.all([user(), user()]);
  await placePixelFor(stays, {x: 1, y: 0, colour: 18, requestId: req()});
  await compactCanvas(key, Date.now());
  const transactions = t.mock.method(db, "runTransaction");
  await removePlaceOwnership(never);
  assert.equal(transactions.mock.callCount(), 0);
  assert.deepEqual(await owners(0), {"1": stays});
});

test("a tick whose push throws still deletes the leftover snapshots of a frozen canvas", emu, async (t) => {
  const {key} = await setup(t);
  await db.collection("placeCanvases").doc(key).update({status: "frozen", contributors: 1, placements: 1});
  await db.doc(`placeCanvases/${key}/snapshots/leftover_0`).set({base: "a", owners: {"0": "someone"}, atMs: 1});
  t.mock.method(placeIo, "pushEnabled", async () => {
    throw new Error("flag read failed");
  });
  await assert.rejects(() => runPlaceTick(Date.now()), /flag read failed/);
  assert.equal((await db.collection(`placeCanvases/${key}/snapshots`).get()).size, 0);
});
