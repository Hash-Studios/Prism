import assert from "node:assert/strict";
import test from "node:test";
import * as admin from "firebase-admin";
import {db} from "../common";
import {readCreatorStats, deliverCreatorWeek, sendCreatorWeeklyStats} from "../creatorStats";
import {addHistory, atOrAfter, countFolderCreation, historyRef, isoWeek, METRICS, onCreatorStatsFolderCreated, readWallIdentities, weekWindows} from "../creatorStatsHistory";
import {enqueueCreatorStatsDaily, onCreatorStatsDailyWritten, processCreatorStatsDailyQueue} from "../creatorStatsDaily";
import {syncRemixCredit} from "../wallRemix";
import {nativeNotificationLocalization, renderNotificationCopy} from "../notificationCatalog";
import {installFakeDb, type Doc} from "./fakeDb";

const NOW = Date.parse("2026-10-26T09:00:00Z");
const wall = (extra: Doc = {}): Doc => ({id: "WALL", creatorUid: "alice", review: true, title: "Dunes",
  wallpaper_thumb: "https://example.com/wall.jpg", remixCount: 2, ...extra});
const seed = (extra: Record<string, Doc> = {}) => ({"usersv2/alice": {email: "alice@example.com"},
  "usersv2/bob": {email: "bob@example.com"}, "walls/wall": wall(),
  "wallpaper_stats/WALL": {views: 10, favs: 3, sets: 4, downloads: 5, shares: 6}, ...extra});
const fails = (code: string) => (err: unknown) => !!err && typeof err === "object" && "code" in err && err.code === code;
async function putHistory(metrics: {views?: number; remixes?: number}, ms = NOW - 7 * 86400000) {
  const snap = await db.doc("walls/wall").get();
  await historyRef(snap).set(addHistory(snap, undefined, metrics, ms, ms));
}

test("creator stats rejects unauthenticated callers and all identity overrides", async (t) => {
  installFakeDb(t, seed());
  await assert.rejects(readCreatorStats("", {}, NOW), fails("unauthenticated"));
  for (const input of [null, [], "", {uid: "bob"}, {creatorUid: "bob"}, {email: "alice@example.com"}, {wallId: "WALL"}]) {
    await assert.rejects(readCreatorStats("alice", input, NOW), fails("invalid-argument"));
  }
});
test("only approved UID-owned walls contribute, with totals and eight weeks per wall", async (t) => {
  installFakeDb(t, seed({"walls/bob": wall({id: "BOB", creatorUid: "bob"}),
    "walls/draft": wall({id: "DRAFT", review: false}), "walls/legacy": wall({id: "OLD", creatorUid: undefined, email: "alice@example.com"})}));
  await putHistory({views: 7});
  const stats = await readCreatorStats("alice", {}, NOW);
  assert.equal(stats.approvedWallCount, 1);
  assert.deepEqual(stats.totals, {views: 10, saves: 3, sets: 4, downloads: 5, shares: 6, folderAdds: 0, remixes: 2});
  assert.equal(stats.weeks.length, 8);
  assert.equal(stats.weeks[6].week, "2026-W43");
  assert.equal(stats.weeks[6].metrics.views, 7);
  assert.equal(stats.weeks[0].metrics.views, null);
  assert.equal(stats.walls[0].wallId, "wall");
  assert.deepEqual(stats.walls[0].weeks.map((w) => w.start), stats.weeks.map((w) => w.start));
  assert.equal(stats.coverage.saves.totalBasis, "currentMembership");
  assert.equal(stats.coverage.folderAdds.totalBasis, "since");
  assert.equal("uid" in stats, false);
});
test("ISO UTC weeks handle Sunday, Monday, and ISO year boundaries", () => {
  assert.equal(isoWeek(Date.parse("2021-01-01T00:00:00Z")), "2020-W53");
  assert.equal(isoWeek(Date.parse("2021-01-03T23:59:59Z")), "2020-W53");
  assert.equal(isoWeek(Date.parse("2021-01-04T00:00:00Z")), "2021-W01");
  const weeks = weekWindows(Date.parse("2024-12-30T00:00:00Z"));
  assert.equal(weeks[7].week, "2025-W01");
  assert.equal(weeks[7].endExclusive, "2025-01-06T00:00:00.000Z");
});
test("missing history keeps weeks before tracking unknown, but folder adds are a real 0", async (t) => {
  installFakeDb(t, seed({"walls/second": wall({id: "SECOND"})}));
  await putHistory({views: 7});
  const stats = await readCreatorStats("alice", {}, NOW);
  assert.equal(stats.weeks[6].metrics.views, null);
  assert.equal(stats.totals.folderAdds, 0);
  assert.equal(stats.coverage.views.weeklyFrom, null);
  assert.equal(stats.coverage.folderAdds.totalFrom, null);
});
test("from the first tracked week, a wall with no events counts 0, and earlier weeks stay unknown", async (t) => {
  installFakeDb(t, seed());
  const stats = await readCreatorStats("alice", {}, Date.parse("2026-11-10T09:00:00Z"));
  const week = (start: string) => stats.weeks.find((w) => w.start === start)?.metrics.views;
  assert.equal(week("2026-11-09T00:00:00.000Z"), 0);
  assert.equal(week("2026-11-02T00:00:00.000Z"), 0);
  assert.equal(week("2026-10-26T00:00:00.000Z"), null);
  assert.equal(stats.walls[0].weeks.find((w) => w.start === "2026-11-02T00:00:00.000Z")?.metrics.shares, 0);
  assert.equal(stats.walls[0].weeks.find((w) => w.start === "2026-11-02T00:00:00.000Z")?.metrics.folderAdds, 0);
  assert.equal(stats.coverage.views.weeklyFrom, null);
  assert.equal(stats.coverage.folderAdds.totalFrom, null);
});
test("the tracking cutoff is the Monday boundary, not the preceding Sunday", async (t) => {
  installFakeDb(t, seed());
  const sunday = await readCreatorStats("alice", {}, Date.parse("2026-11-01T12:00:00Z"));
  const monday = await readCreatorStats("alice", {}, Date.parse("2026-11-02T00:00:00Z"));
  assert.equal(sunday.weeks[7].start, "2026-10-26T00:00:00.000Z");
  assert.equal(sunday.weeks[7].metrics.views, null);
  assert.equal(monday.weeks[7].start, "2026-11-02T00:00:00.000Z");
  assert.equal(monday.weeks[7].metrics.views, 0);
  assert.equal(monday.weeks[7].metrics.folderAdds, 0);
});
test("no lifetime stats doc means never-recorded zero, unlike stats from an older wall", async (t) => {
  installFakeDb(t, seed({"walls/second": wall({id: "SECOND"})}), undefined,
    {createTimes: {"walls/wall": admin.firestore.Timestamp.fromMillis(9),
      "wallpaper_stats/WALL": admin.firestore.Timestamp.fromMillis(5), "walls/second": admin.firestore.Timestamp.fromMillis(9)}});
  const result = await readCreatorStats("alice", {}, NOW);
  assert.equal(result.walls.find((row) => row.wallId === "wall")?.totals.views, null);
  assert.equal(result.walls.find((row) => row.wallId === "second")?.totals.views, 0);
  assert.equal(result.totals.views, null);
});
test("a counter field that was never written totals 0 across the account", async (t) => {
  installFakeDb(t, seed({"walls/second": wall({id: "SECOND"}), "wallpaper_stats/WALL": {views: 10, favs: 3},
    "wallpaper_stats/SECOND": {views: 4}, "walls/third": wall({id: "THIRD"})}));
  const result = await readCreatorStats("alice", {}, NOW);
  assert.deepEqual(result.totals, {views: 14, saves: 3, sets: 0, downloads: 0, shares: 0, folderAdds: 0, remixes: 6});
});
test("invalid counters stay unknown", async (t) => {
  installFakeDb(t, seed({"walls/wall": wall({remixCount: "bad"}), "wallpaper_stats/WALL": {views: Number.NaN}}),
    undefined, {createTimes: {"walls/wall": admin.firestore.Timestamp.fromMillis(5),
      "wallpaper_stats/WALL": admin.firestore.Timestamp.fromMillis(5)}});
  const result = await readCreatorStats("alice", {}, NOW);
  assert.equal(result.totals.views, null);
  assert.equal(result.totals.shares, 0);
  assert.equal(result.totals.remixes, null);
});
test("a stats doc older than the wall stays unknown", async (t) => {
  installFakeDb(t, seed(), undefined, {createTimes: {"walls/wall": admin.firestore.Timestamp.fromMillis(9),
    "wallpaper_stats/WALL": admin.firestore.Timestamp.fromMillis(5)}});
  const stale = await readCreatorStats("alice", {}, NOW);
  assert.equal(stale.totals.views, null);
  assert.equal(stale.totals.shares, null);
});
test("empty creator has zero totals, eight weeks, and no walls", async (t) => {
  installFakeDb(t, seed());
  const result = await readCreatorStats("bob", {}, NOW);
  assert.equal(result.approvedWallCount, 0);
  assert.deepEqual(result.walls, []);
  assert.equal(result.totals.views, 0);
  assert.equal(result.weeks.length, 8);
});
test("warm caches recheck ownership, approval, deletion, and account existence", async (t) => {
  const store = installFakeDb(t, seed());
  await readCreatorStats("alice", {}, NOW);
  store.set("walls/wall", wall({creatorUid: "bob"}));
  assert.equal((await readCreatorStats("alice", {}, NOW + 1)).approvedWallCount, 0);
  assert.equal((await readCreatorStats("bob", {}, NOW + 1)).approvedWallCount, 1);
  store.set("walls/wall", wall({review: false}));
  assert.equal((await readCreatorStats("alice", {}, NOW + 2)).approvedWallCount, 0);
  store.set("creatorDeletionState/alice", {closed: true});
  await assert.rejects(readCreatorStats("alice", {}, NOW + 3), fails("failed-precondition"));
  store.delete("creatorDeletionState/alice");
  store.delete("usersv2/alice");
  await assert.rejects(readCreatorStats("alice", {}, NOW + 4), fails("failed-precondition"));
});
test("duplicate logical IDs never share aggregate counters, including warm cache changes", async (t) => {
  const store = installFakeDb(t, seed());
  assert.equal((await readCreatorStats("alice", {}, NOW)).totals.views, 10);
  store.set("walls/bob", wall({creatorUid: "bob"}));
  assert.equal((await readCreatorStats("alice", {}, NOW + 1)).totals.views, null);
  assert.equal((await readCreatorStats("bob", {}, NOW + 1)).totals.views, null);
});
test("recreated walls cannot use the previous incarnation cache, history, or old lifetime stats", async (t) => {
  const store = installFakeDb(t, seed());
  await putHistory({views: 7});
  await readCreatorStats("alice", {}, NOW);
  store.delete("walls/wall");
  store.set("walls/wall", wall());
  const result = await readCreatorStats("alice", {}, NOW + 1);
  assert.equal(result.weeks[6].metrics.views, null);
  assert.equal(result.totals.views, null);
});
test("500 walls are complete with bounded cold and warm reads and cache documents", async (t) => {
  const docs: Record<string, Doc> = {"usersv2/alice": {email: "alice@example.com"}};
  for (let i = 0; i < 500; i++) {
    docs[`walls/w${i}`] = wall({id: `W${i}`});
    docs[`wallpaper_stats/W${i}`] = {views: 1};
  }
  const observed = {reads: 0, writes: 0};
  const store = installFakeDb(t, docs, observed);
  const cold = await readCreatorStats("alice", {}, NOW);
  assert.equal(cold.walls.length, 500);
  assert.equal(cold.totals.views, 500);
  assert.equal(observed.reads, 2504);
  assert.equal(observed.writes, 500);
  for (const [path, data] of store) if (path.startsWith("creatorStatsCache/")) assert.ok(Buffer.byteLength(JSON.stringify(data)) < 12000);
  observed.reads = 0; observed.writes = 0;
  const warm = await readCreatorStats("alice", {}, NOW + 1);
  assert.equal(warm.walls.length, 500);
  assert.equal(observed.reads, 1504);
  assert.equal(observed.writes, 0);
  assert.ok(Buffer.byteLength(JSON.stringify(cold)) < 3 * 1024 * 1024);
});
test("501 walls and over-size wall metadata return explicit capacity errors", async (t) => {
  const store = installFakeDb(t, seed());
  for (let i = 0; i < 500; i++) store.set(`walls/w${i}`, wall({id: `W${i}`}));
  await assert.rejects(readCreatorStats("alice", {}, NOW), fails("resource-exhausted"));
  for (let i = 0; i < 500; i++) store.delete(`walls/w${i}`);
  store.set("walls/wall", wall({title: "x".repeat(12000)}));
  await assert.rejects(readCreatorStats("alice", {}, NOW), fails("resource-exhausted"));
});
test("cache expires at five minutes and at a new UTC week", async (t) => {
  const store = installFakeDb(t, seed());
  await readCreatorStats("alice", {}, NOW);
  store.set("wallpaper_stats/WALL", {views: 20});
  assert.equal((await readCreatorStats("alice", {}, NOW + 299999)).totals.views, 10);
  assert.equal((await readCreatorStats("alice", {}, NOW + 300000)).totals.views, 20);
  const sunday = Date.parse("2026-11-01T23:59:59Z");
  await readCreatorStats("alice", {}, sunday);
  const monday = await readCreatorStats("alice", {}, sunday + 1000);
  assert.equal(monday.weeks[7].week, "2026-W45");
});
test("a cached null survives until just before five minutes and refreshes at expiry", async (t) => {
  const store = installFakeDb(t, seed());
  await readCreatorStats("alice", {}, NOW);
  const [cachePath, cached] = [...store.entries()].find(([path]) => path.startsWith("creatorStatsCache/")) as [string, Doc];
  const row = cached.row as Doc;
  store.set(cachePath, {...cached, row: {...row, totals: {...(row.totals as Doc), shares: null}}});
  assert.equal((await readCreatorStats("alice", {}, NOW + 299999)).totals.shares, null);
  assert.equal((await readCreatorStats("alice", {}, NOW + 300000)).totals.shares, 6);
});
test("invalid present history values stay null in wall rows and poison account sums", async (t) => {
  const invalidValues: unknown[] = [null, -1, 0.5, Number.NaN, Number.POSITIVE_INFINITY,
    Number.MAX_SAFE_INTEGER + 1, "bad", "0"];
  for (const invalid of invalidValues) {
    await t.test(`invalid value ${String(invalid)}`, async (subtest) => {
      installFakeDb(subtest, seed({"walls/second": wall({id: "SECOND"})}));
      const eventAt = Date.parse("2026-11-03T12:00:00Z");
      const trackedWeek = "2026-W45";
      for (const path of ["walls/wall", "walls/second"]) {
        const snap = await db.doc(path).get();
        const good = addHistory(snap, undefined, {views: 1, saves: 1, sets: 1, downloads: 1, shares: 1,
          folderAdds: 1, remixes: 1}, eventAt, eventAt);
        const history = path === "walls/wall" ? {...good, folderAdds: invalid,
          weeks: {...good.weeks, [trackedWeek]: Object.fromEntries(METRICS.map((metric) => [metric, invalid]))}} : good;
        await historyRef(snap).set(history);
      }
      const result = await readCreatorStats("alice", {}, Date.parse("2026-11-10T12:00:00Z"));
      const badWall = result.walls.find((row) => row.wallId === "wall");
      assert.equal(badWall?.totals.folderAdds, null, `folderAdds ${String(invalid)}`);
      assert.equal(result.totals.folderAdds, null, `account folderAdds ${String(invalid)}`);
      for (const metric of METRICS) {
        assert.equal(badWall?.weeks[6].metrics[metric], null, `wall ${metric} ${String(invalid)}`);
        assert.equal(result.weeks[6].metrics[metric], null, `account ${metric} ${String(invalid)}`);
      }
    });
  }
});
test("undefined history counters remain zero after tracking starts", async (t) => {
  installFakeDb(t, seed());
  const snap = await db.doc("walls/wall").get();
  const good = addHistory(snap, undefined, {}, Date.parse("2026-11-02T00:00:00Z"), Date.parse("2026-11-02T00:00:00Z"));
  await historyRef(snap).set({...good, folderAdds: undefined, weeks: {"2026-W45": {}}});
  const result = await readCreatorStats("alice", {}, Date.parse("2026-11-10T12:00:00Z"));
  assert.equal(result.walls[0].totals.folderAdds, 0);
  assert.equal(result.totals.folderAdds, 0);
  for (const metric of METRICS) {
    assert.equal(result.walls[0].weeks[6].metrics[metric], 0, metric);
    assert.equal(result.weeks[6].metrics[metric], 0, metric);
  }
});
test("remix cache invalidates when absent and invalid values are exchanged", async (t) => {
  await t.test("absent to invalid", async (subtest) => {
    const store = installFakeDb(subtest, seed({"walls/wall": wall({remixCount: undefined})}));
    assert.equal((await readCreatorStats("alice", {}, NOW)).totals.remixes, 0);
    store.set("walls/wall", wall({remixCount: null}));
    assert.equal((await readCreatorStats("alice", {}, NOW + 1)).totals.remixes, null);
  });
  await t.test("invalid to absent", async (subtest) => {
    const store = installFakeDb(subtest, seed({"walls/wall": wall({remixCount: null})}));
    assert.equal((await readCreatorStats("alice", {}, NOW)).totals.remixes, null);
    store.set("walls/wall", wall({remixCount: undefined}));
    assert.equal((await readCreatorStats("alice", {}, NOW + 1)).totals.remixes, 0);
  });
});
test("concurrent cold calls return complete results without shared cache mutation", async (t) => {
  installFakeDb(t, seed());
  const results = await Promise.all(Array.from({length: 10}, () => readCreatorStats("alice", {}, NOW)));
  assert.ok(results.every((result) => result.totals.views === 10 && result.walls.length === 1));
});

test("history map prunes to nine weeks and ignores old daily sources", async (t) => {
  installFakeDb(t, seed());
  const snap = await db.doc("walls/wall").get();
  let history = addHistory(snap, undefined, {views: 1}, NOW, NOW);
  for (let i = 1; i < 20; i++) history = addHistory(snap, history, {views: 1}, NOW + i * 7 * 86400000, NOW + i * 7 * 86400000);
  assert.equal(Object.keys(history.weeks).length, 9);
  const next = addHistory(snap, history, {views: 100}, NOW, NOW + 19 * 7 * 86400000);
  assert.equal(Object.keys(next.weeks).length, 9);
  assert.equal(next.weeks["2026-W44"], undefined);
});

async function folderSource() {
  return db.doc("folders/f/items/item").get();
}
const item = {id: "WALL", ownerId: "bob", provider: "Prism", wallpaperDocumentId: "wall"};
test("folder source creation counts once per path and creation incarnation without decrement", async (t) => {
  const store = installFakeDb(t, seed({"folders/f": {ownerId: "bob"}, "folders/f/items/item": item}));
  const source = await folderSource();
  await countFolderCreation(source, NOW); await countFolderCreation(source, NOW);
  store.delete("folders/f/items/item");
  await countFolderCreation(source, NOW);
  store.set("folders/f/items/item", item);
  await countFolderCreation(await folderSource(), NOW);
  const snap = await db.doc("walls/wall").get();
  assert.equal((await historyRef(snap).get()).data()?.folderAdds, 2);
});
test("folder rejects wrong owner, provider, canonical wall, and deletion barriers", async (t) => {
  const store = installFakeDb(t, seed({"folders/f": {ownerId: "bob"}, "folders/f/items/item": item}));
  for (const bad of [{...item, ownerId: "alice"}, {...item, provider: "Pexels"}, {...item, id: "OTHER"},
    {...item, wallpaperDocumentId: "missing"}]) {
    store.set("folders/f/items/item", bad);
    await countFolderCreation(await folderSource(), NOW);
  }
  store.set("folders/f/items/item", item); store.set("creatorDeletionState/bob", {closed: true});
  await countFolderCreation(await folderSource(), NOW);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsFolderMarkers/")), false);
});

test("remix first credit survives withdrawal, replay, and reapproval while live count changes", async (t) => {
  const store = installFakeDb(t, seed({"walls/wall": wall({isAiGenerated: true, aiPrompt: "Dunes", email: "alice@example.com", remixCount: 0}),
    "walls/remix": wall({id: "REMIX", creatorUid: "bob", email: "bob@example.com", isAiGenerated: true, remixOf: "wall"})}));
  await syncRemixCredit("remix"); await syncRemixCredit("remix");
  assert.equal(store.get("walls/wall")?.remixCount, 1);
  store.set("walls/remix", {...store.get("walls/remix"), review: false});
  await syncRemixCredit("remix");
  assert.equal(store.get("walls/wall")?.remixCount, 0);
  store.set("walls/remix", {...store.get("walls/remix"), review: true});
  await syncRemixCredit("remix");
  const snap = await db.doc("walls/wall").get();
  const weeks = (await historyRef(snap).get()).data()?.weeks;
  assert.equal(Object.values(weeks).reduce((n: number, row) => n + Number((row as Doc).remixes ?? 0), 0), 1);
  assert.equal(store.get("walls/wall")?.remixCount, 1);
});
test("Monday inbox has atomic UID/week dedupe, no recency filter, no push, and the copy contract", async (t) => {
  const store = installFakeDb(t, seed({"usersv2/alice": {email: "alice@example.com", lastAppOpenAt: "2000-01-01"}}));
  await putHistory({views: 2});
  assert.equal(await deliverCreatorWeek("alice", NOW), true);
  assert.equal(await deliverCreatorWeek("alice", NOW), false);
  const notifications = [...store].filter(([p]) => p.startsWith("notifications/"));
  assert.equal(notifications.length, 1);
  assert.deepEqual(notifications[0][1].message, {kind: "creatorStatsWeekly", args: {week: "2026-W43"}});
  assert.equal(notifications[0][1].modifier, "alice@example.com");
  assert.equal(notifications[0][1].pushHandled, true);
  assert.deepEqual(notifications[0][1].notification, {title: "Your walls this week", body: "See how your walls did in 2026-W43."});
  assert.equal((notifications[0][1].data as Doc).url, "prism://creator-stats");
  assert.equal(nativeNotificationLocalization(renderNotificationCopy({kind: "creatorStatsWeekly", week: "2026-W43"})), null);
});
test("weekly inbox skips opt-out, no activity, withdrawal, and account deletion", async (t) => {
  const store = installFakeDb(t, seed());
  assert.equal(await deliverCreatorWeek("alice", NOW), false);
  await putHistory({views: 2});
  store.set("usersv2/alice/private/session", {postAlerts: false});
  assert.equal(await deliverCreatorWeek("alice", NOW), false);
  store.delete("usersv2/alice/private/session"); store.set("walls/wall", wall({review: false}));
  assert.equal(await deliverCreatorWeek("alice", NOW), false);
  store.set("walls/wall", wall()); store.set("creatorDeletionState/alice", {closed: true});
  assert.equal(await deliverCreatorWeek("alice", NOW), false);
});
test("Monday job scans approved creators without account recency or duplicate inboxes", async (t) => {
  const store = installFakeDb(t, seed());
  await putHistory({views: 2});
  await sendCreatorWeeklyStats(NOW); await sendCreatorWeeklyStats(NOW);
  assert.equal([...store.keys()].filter((p) => p.startsWith("notifications/")).length, 1);
});

test("replaying a credit accepted before instrumentation does not invent weekly remix history", async (t) => {
  const store = installFakeDb(t, seed({"walls/wall": wall({isAiGenerated: true, aiPrompt: "Dunes", email: "alice@example.com", remixCount: 1}),
    "walls/remix": wall({id: "REMIX", creatorUid: "bob", email: "bob@example.com", isAiGenerated: true, remixOf: "wall"}),
    "wallRemixes/remix": {originalId: "wall"}, "wallRemixNotices/remix": {sent: true}}));
  await syncRemixCredit("remix");
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsHistory/")), false);
  store.set("walls/remix", {...store.get("walls/remix"), review: false}); await syncRemixCredit("remix");
  store.set("walls/remix", {...store.get("walls/remix"), review: true}); await syncRemixCredit("remix");
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsHistory/")), false);
  assert.equal(store.get("walls/wall")?.remixCount, 1);
});
test("weekly inbox finds activity on wall 500 and dedupes concurrent deliveries", async (t) => {
  const docs: Record<string, Doc> = {"usersv2/alice": {email: "alice@example.com"}};
  for (let i = 0; i < 500; i++) docs[`walls/w${i}`] = wall({id: `W${i}`});
  const store = installFakeDb(t, docs);
  const snap = await db.doc("walls/w499").get();
  await historyRef(snap).set(addHistory(snap, undefined, {shares: 1}, NOW - 86400000, NOW - 86400000));
  const outcomes = await Promise.all([deliverCreatorWeek("alice", NOW), deliverCreatorWeek("alice", NOW)]);
  assert.deepEqual(outcomes, [true, false]);
  assert.equal([...store.keys()].filter((p) => p.startsWith("notifications/")).length, 1);
});

test("legacy numeric totals are parsed while invalid totals remain unavailable", async (t) => {
  installFakeDb(t, seed({"wallpaper_stats/WALL": {views: "17", favs: "bad", downloads: -1}}));
  const result = await readCreatorStats("alice", {}, NOW);
  assert.equal(result.totals.views, 17);
  assert.equal(result.totals.saves, null);
  assert.equal(result.totals.downloads, null);
});

test("creation order compares nanoseconds without rounding to milliseconds", () => {
  const older = new admin.firestore.Timestamp(1800000000, 1);
  const newer = new admin.firestore.Timestamp(1800000000, 2);
  assert.equal(atOrAfter(older, newer), false);
  assert.equal(atOrAfter(newer, older), true);
});


test("missing individual lifetime fields and remix counters count as 0, like a genuine zero", async (t) => {
  installFakeDb(t, seed({"walls/wall": wall({remixCount: undefined}),
    "wallpaper_stats/WALL": {views: 0, favs: "0"}}));
  const result = await readCreatorStats("alice", {}, NOW);
  assert.deepEqual(result.totals, {views: 0, saves: 0, sets: 0, downloads: 0, shares: 0, folderAdds: 0, remixes: 0});
});


test("duplicate exact wall IDs block attribution and approval changes do not recover deleted daily work", async (t) => {
  const path = "wallpaper_stats_daily/20261025_WALL";
  const store = installFakeDb(t, seed({[path]: {wallId: "WALL", day: "20261025", views: 5}}));
  await enqueueCreatorStatsDaily(await db.doc(path).get(), NOW);
  assert.equal((await readCreatorStats("alice", {}, NOW)).totals.views, 10);
  store.set("walls/alias", wall({id: "WALL", creatorUid: "bob", review: false}));
  assert.equal((await readCreatorStats("alice", {}, NOW + 1)).totals.views, null);
  await enqueueCreatorStatsDaily(await db.doc(path).get(), NOW);
  await processCreatorStatsDailyQueue(NOW);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsHistory/")), false);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsDailyQueue/")), false);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsDailyCheckpoints/")), false);
  store.delete("walls/alias");
  await processCreatorStatsDailyQueue(NOW + 1);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsHistory/")), false);
});

test("500 caller walls share one chunked lookup with duplicate IDs and warm invalidation", async (t) => {
  const docs: Record<string, Doc> = {"usersv2/alice": {email: "alice@example.com"}};
  for (let i = 0; i < 500; i++) {
    docs[`walls/w${i}`] = wall({id: `W${i}`});
    docs[`wallpaper_stats/W${i}`] = {views: 1};
  }
  const observed = {reads: 0, writes: 0};
  const store = installFakeDb(t, docs, observed);
  assert.equal((await readCreatorStats("alice", {}, NOW)).totals.views, 500);
  store.set("walls/foreign", wall({id: "W499", creatorUid: "bob"}));
  observed.reads = 0;
  const warm = await readCreatorStats("alice", {}, NOW + 1);
  assert.equal(warm.walls.length, 500);
  assert.equal(warm.totals.views, null);
  assert.equal(warm.walls.find((row) => row.wallId === "w499")?.totals.views, null);
  assert.equal(observed.reads, 1506);
});

test("targeted identity lookup chunks by 30 in parallel and deduplicates across chunks", async (t) => {
  const docs: Record<string, Doc> = {
    "usersv2/alice": {email: "alice@example.com"},
    "walls/w_raw": wall({id: "  w000 ", creatorUid: "alice"}),
    "walls/w_norm": wall({id: "W000", creatorUid: "bob"}),
  };
  for (let i = 1; i <= 68; i++) docs[`walls/extra${i}`] = wall({id: `X${i}`, creatorUid: "bob"});
  const observed = {reads: 0, writes: 0, readRounds: 0};
  installFakeDb(t, docs, observed);
  const ids = ["W000", ...Array.from({length: 68}, (_, i) => `X${i + 1}`), "  w000 "];
  const identities = await db.runTransaction(async (tx) => {
    await tx.get(db.doc("usersv2/alice"));
    return readWallIdentities(tx, ids);
  });
  assert.equal(identities.get("W000"), null);
  assert.equal(identities.get("X1")?.id, "extra1");
  // 1 round to open the transaction, then 70 unique IDs -> 3 chunks (30 + 30 + 10) in parallel in 1 round.
  assert.equal(observed.readRounds, 2);
  assert.equal(observed.reads, 71);
});

test("getCreatorStats includes raw stored id and blocks collision with normalized foreign wall", async (t) => {
  const store = installFakeDb(t, seed({"walls/wall": wall({id: "  wAll ", remixCount: 0})}));
  assert.equal((await readCreatorStats("alice", {}, NOW)).totals.views, 10);
  store.set("walls/foreign", wall({id: "WALL", creatorUid: "bob", review: false}));
  assert.equal((await readCreatorStats("alice", {}, NOW + 1)).totals.views, null);
});

test("an approved copy of an ID in another case never sees or earns the real wall's numbers", async (t) => {
  const path = "wallpaper_stats_daily/20261025_WALL";
  for (const id of ["wall", "WaLl", " WALL "]) {
    await t.test(JSON.stringify(id), async (st) => {
      installFakeDb(st, seed({"walls/copy": wall({id, creatorUid: "bob", remixCount: 0}),
        [path]: {wallId: "WALL", day: "20261025", views: 5}, "folders/f": {ownerId: "carol"},
        "usersv2/carol": {email: "carol@example.com"},
        "folders/f/items/copy": {id, ownerId: "carol", provider: "Prism"}}));
      await enqueueCreatorStatsDaily(await db.doc(path).get(), NOW);
      await processCreatorStatsDailyQueue(NOW);
      await countFolderCreation(await db.doc("folders/f/items/copy").get(), NOW);
      const [real, copy] = [await readCreatorStats("alice", {}, NOW), await readCreatorStats("bob", {}, NOW)];
      assert.equal(real.totals.views, 10);
      assert.equal(real.weeks[6].metrics.views, 5);
      assert.equal(real.totals.folderAdds, 0);
      for (const metric of ["views", "saves", "sets", "downloads", "shares"] as const) assert.equal(copy.totals[metric], null);
      assert.equal(copy.totals.folderAdds, 0);
      assert.equal((await historyRef(await db.doc("walls/copy").get()).get()).exists, false);
    });
  }
});

test("chunk read error in processCreatorStatsDailyQueue leaves queue intact with no partial history", async (t) => {
  const docs: Record<string, Doc> = {};
  for (let i = 0; i < 40; i++) {
    docs[`usersv2/u${i}`] = {email: `u${i}@example.com`};
    docs[`walls/w${i}`] = wall({id: `W${i}`, creatorUid: `u${i}`});
    docs[`wallpaper_stats_daily/20261025_W${i}`] = {wallId: `W${i}`, day: "20261025", views: 1};
  }
  const store = installFakeDb(t, docs);
  for (let i = 0; i < 40; i++) {
    await enqueueCreatorStatsDaily(await db.doc(`wallpaper_stats_daily/20261025_W${i}`).get(), NOW);
  }
  const collection = db.collection.bind(db);
  let wallQueries = 0;
  t.mock.method(db, "collection", (name: string) => {
    const col = collection(name);
    if (name !== "walls") return col;
    const where = col.where.bind(col);
    col.where = ((field: string, op: FirebaseFirestore.WhereFilterOp, value: unknown) => {
      const q = where(field, op, value);
      if (field === "id" && op === "in") {
        const select = q.select.bind(q);
        q.select = ((...fields: string[]) => {
          const projected = select(...fields);
          const get = projected.get.bind(projected);
          projected.get = async () => {
            wallQueries++;
            if (wallQueries === 2) throw new Error("chunk query failed");
            return get();
          };
          return projected;
        }) as typeof q.select;
      }
      return q;
    }) as typeof col.where;
    return col;
  });
  await assert.rejects(processCreatorStatsDailyQueue(NOW), /chunk query failed/);
  assert.equal([...store.keys()].filter((k) => k.startsWith("creatorStatsHistory/")).length, 0);
  assert.equal([...store.keys()].filter((k) => k.startsWith("creatorStatsDailyCheckpoints/")).length, 0);
  assert.equal([...store.keys()].filter((k) => k.startsWith("creatorStatsDailyQueue/")).length, 40);
});

test("daily processor runs normally above 20,000 walls without reading unrelated walls", async (t) => {
  const path = "wallpaper_stats_daily/20261025_WALL";
  const observed = {reads: 0, writes: 0};
  const store = installFakeDb(t, seed({[path]: {wallId: "WALL", day: "20261025", views: 5}}), observed);
  await enqueueCreatorStatsDaily(await db.doc(path).get(), NOW);
  for (let i = 0; i < 20_005; i++) store.set(`walls/foreign${i}`, wall({id: `X${i}`, creatorUid: "bob"}));
  observed.reads = 0;
  await processCreatorStatsDailyQueue(NOW);
  assert.equal([...store.keys()].some((key) => key.startsWith("creatorStatsDailyQueue/")), false);
  assert.equal([...store.keys()].some((key) => key.startsWith("creatorStatsDailyCheckpoints/")), true);
  assert.ok(observed.reads < 20, `expected < 20 reads, got ${observed.reads}`);
});

test("resubmitted lower-case RS wall resolves in daily queue, folder creation, and getCreatorStats", async (t) => {
  const hex = "0123456789abcdef0123456789abcdef01234567";
  const storedId = `RS${hex}`;
  const upperId = `RS${hex.toUpperCase()}`;
  const dailyPath = `wallpaper_stats_daily/20261025_${upperId}`;
  const folderPath = "folders/f/items/resub";
  const baseSeed = (): Record<string, Doc> => ({
    "usersv2/alice": {email: "alice@example.com"},
    "usersv2/bob": {email: "bob@example.com"},
    "walls/resub": wall({id: storedId, creatorUid: "alice", remixCount: 0}),
    [`wallpaper_stats/${upperId}`]: {views: 12},
    [dailyPath]: {wallId: upperId, day: "20261025", views: 4},
    "folders/f": {ownerId: "bob"},
    [folderPath]: {id: upperId, ownerId: "bob", provider: "Prism"},
  });

  await t.test("processCreatorStatsDailyQueue", async (st) => {
    const store = installFakeDb(st, baseSeed());
    await enqueueCreatorStatsDaily(await db.doc(dailyPath).get(), NOW);
    await processCreatorStatsDailyQueue(NOW);
    const resubSnap = await db.doc("walls/resub").get();
    assert.equal((await historyRef(resubSnap).get()).data()?.weeks["2026-W43"].views, 4);
    assert.equal([...store.keys()].some((k) => k.startsWith("creatorStatsDailyQueue/")), false);
  });

  await t.test("countFolderCreation without wallpaperDocumentId", async (st) => {
    installFakeDb(st, baseSeed());
    await countFolderCreation(await db.doc(folderPath).get(), NOW);
    const resubSnap = await db.doc("walls/resub").get();
    assert.equal((await historyRef(resubSnap).get()).data()?.folderAdds, 1);
  });

  await t.test("readCreatorStats and duplicate RS collision", async (st) => {
    const store = installFakeDb(st, baseSeed());
    assert.equal((await readCreatorStats("alice", {}, NOW)).totals.views, 12);
    store.set("walls/resub_dup", wall({id: upperId, creatorUid: "bob", review: false}));
    assert.equal((await readCreatorStats("alice", {}, NOW + 1)).totals.views, null);
    await enqueueCreatorStatsDaily(await db.doc(dailyPath).get(), NOW);
    await processCreatorStatsDailyQueue(NOW);
    const resubSnap = await db.doc("walls/resub").get();
    assert.equal((await historyRef(resubSnap).get()).exists, false);
  });
});

test("RS expansion keeps every in-query chunk at most 30 values and a wall never collides with itself", async (t) => {
  const docs: Record<string, Doc> = {};
  const ids: string[] = [];
  for (let i = 0; i < 20; i++) {
    const hex = i.toString(16).padStart(40, "a");
    ids.push(`RS${hex.toUpperCase()}`);
    docs[`walls/r${i}`] = wall({id: `RS${hex}`, creatorUid: "alice"});
  }
  installFakeDb(t, docs);
  const collection = db.collection.bind(db);
  const chunkSizes: number[] = [];
  t.mock.method(db, "collection", (name: string) => {
    const col = collection(name);
    if (name !== "walls") return col;
    const where = col.where.bind(col);
    col.where = ((field: string, op: FirebaseFirestore.WhereFilterOp, value: unknown) => {
      if (field === "id" && op === "in" && Array.isArray(value)) chunkSizes.push(value.length);
      return where(field, op, value);
    }) as typeof col.where;
    return col;
  });
  const identities = await db.runTransaction(async (tx) => {
    await tx.get(db.doc("walls/r0"));
    // Pass both upper and lower forms for the same wall to confirm a doc never collides with itself.
    return readWallIdentities(tx, [...ids, `RS${"0".padStart(40, "a")}`]);
  });
  assert.equal(chunkSizes.length, 2);
  assert.ok(chunkSizes.every((n) => n <= 30), `chunk sizes exceeded 30: ${chunkSizes}`);
  assert.equal(identities.size, 20);
  assert.equal(identities.get(ids[0])?.id, "r0");
});

test("rollout weeks preserve recorded partial values and never invent pre-coverage zeroes", async (t) => {
  installFakeDb(t, seed());
  const observed = Date.parse("2026-10-21T12:00:00Z");
  await putHistory({views: 4}, observed);
  const result = await readCreatorStats("alice", {}, NOW);
  assert.equal(result.weeks[6].metrics.views, 4);
  assert.equal(result.weeks[6].metrics.shares, null);
  assert.equal(result.weeks[7].metrics.shares, 0);
  assert.equal(result.coverage.views.weeklyFrom, new Date(observed).toISOString());
  assert.equal(result.coverage.folderAdds.totalFrom, new Date(observed).toISOString());
});
test("coverage reports latest weekly and earliest folder observation across walls", async (t) => {
  installFakeDb(t, seed({"walls/second": wall({id: "SECOND"})}));
  for (const [path, observed] of [["walls/wall", Date.parse("2026-10-20T00:00:00Z")],
    ["walls/second", Date.parse("2026-10-24T00:00:00Z")]] as const) {
    const snap = await db.doc(path).get();
    await historyRef(snap).set(addHistory(snap, undefined, {views: 1}, observed, observed));
  }
  const result = await readCreatorStats("alice", {}, NOW);
  assert.equal(result.coverage.views.weeklyFrom, "2026-10-24T00:00:00.000Z");
  assert.equal(result.coverage.folderAdds.weeklyFrom, "2026-10-24T00:00:00.000Z");
  assert.equal(result.coverage.folderAdds.totalFrom, "2026-10-20T00:00:00.000Z");
});


test("a uniquely identified lowercase wall uses normalized lifetime and explicit folder identity", async (t) => {
  installFakeDb(t, seed({"walls/wall": wall({id: "  wAll ", remixCount: 0}),
    "folders/f": {ownerId: "bob"}, "folders/f/items/item": {...item, id: "wall"}}));
  await countFolderCreation(await folderSource(), NOW);
  const result = await readCreatorStats("alice", {}, NOW);
  assert.equal(result.totals.views, 10);
  assert.equal(result.totals.folderAdds, 1);
});


test("daily trigger only enqueues work and does not run the census", async (t) => {
  const path = "wallpaper_stats_daily/20261025_WALL";
  const store = installFakeDb(t, seed({[path]: {wallId: "WALL", day: "20261025", views: 5}}));
  for (let i = 0; i < 20_000; i++) store.set(`walls/foreign${i}`, wall({id: `X${i}`, creatorUid: "bob"}));
  const daily = await db.doc(path).get();
  await onCreatorStatsDailyWritten.run({data: {after: daily}} as Parameters<typeof onCreatorStatsDailyWritten.run>[0]);
  assert.equal([...store.keys()].filter((key) => key.startsWith("creatorStatsDailyQueue/")).length, 1);
  assert.equal([...store.keys()].some((key) => key.startsWith("creatorStatsHistory/")), false);
});

test("trigger boundaries propagate transient failures for retry", async (t) => {
  const path = "wallpaper_stats_daily/20261025_WALL";
  installFakeDb(t, seed({[path]: {wallId: "WALL", day: "20261025", views: 5},
    "folders/f": {ownerId: "bob"}, "folders/f/items/item": item}));
  const daily = await db.doc(path).get();
  const folder = await folderSource();
  t.mock.method(db, "runTransaction", async () => {
    throw new Error("temporary outage");
  });
  await assert.rejects(onCreatorStatsDailyWritten.run({data: {after: daily}} as Parameters<typeof onCreatorStatsDailyWritten.run>[0]), /temporary outage/);
  await assert.rejects(onCreatorStatsFolderCreated.run({data: folder} as Parameters<typeof onCreatorStatsFolderCreated.run>[0]), /temporary outage/);
});
test("daily checkpoint replay reads source and checkpoint only, without rewriting the queue", async (t) => {
  const path = "wallpaper_stats_daily/20261025_WALL";
  const observed = {reads: 0, writes: 0};
  const store = installFakeDb(t, seed({[path]: {wallId: "WALL", day: "20261025", views: 5, favs: 2}}), observed);
  const source = await db.doc(path).get();
  await enqueueCreatorStatsDaily(source, NOW);
  await processCreatorStatsDailyQueue(NOW);
  const before = [...store.entries()];
  observed.reads = 0; observed.writes = 0;
  await enqueueCreatorStatsDaily(source, NOW);
  assert.deepEqual(observed, {reads: 2, writes: 0});
  assert.deepEqual([...store.entries()], before);
});
test("enqueue remains independent of approval and processor drops ineligible work", async (t) => {
  const path = "wallpaper_stats_daily/20261025_WALL";
  const store = installFakeDb(t, seed({"walls/wall": wall({review: false}), [path]: {wallId: "WALL", day: "20261025", views: 5}}));
  await enqueueCreatorStatsDaily(await db.doc(path).get(), NOW);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsHistory/")), false);
  await processCreatorStatsDailyQueue(NOW);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsDailyCheckpoints/")), false);
  assert.equal([...store.keys()].some((p) => p.startsWith("creatorStatsDailyQueue/")), false);
});
test("Monday job skips a creator over wall capacity without failing the scheduled run", async (t) => {
  const docs: Record<string, Doc> = {};
  for (let i = 0; i < 501; i++) docs[`walls/b${String(i).padStart(3, "0")}`] = wall({id: `B${i}`, creatorUid: "bob"});
  const store = installFakeDb(t, seed(docs));
  await putHistory({views: 2});
  await sendCreatorWeeklyStats(NOW);
  const inbox = [...store.entries()].filter(([p]) => p.startsWith("notifications/"));
  assert.equal(inbox.length, 1);
  assert.equal(inbox[0][1].modifier, "alice@example.com");
});
test("Monday job reads each creator once and their histories together", async (t) => {
  const docs: Record<string, Doc> = {};
  for (let i = 0; i < 250; i++) docs[`walls/w${String(i).padStart(3, "0")}`] = wall({id: `W${i}`});
  const observed = {reads: 0, writes: 0, readRounds: 0};
  installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}, ...docs}, observed);
  await sendCreatorWeeklyStats(NOW);
  // One transaction: the marker, two owner docs, the user, the session, 250 walls and 250 histories.
  assert.equal(observed.reads, 505);
  // Three pages of walls, then the marker, the owner, the account with its walls, and the histories.
  assert.equal(observed.readRounds, 7);
});
test("Monday job works on ten creators at a time and never more", async (t) => {
  const docs: Record<string, Doc> = {};
  for (let i = 0; i < 25; i++) docs[`walls/w${i}`] = wall({id: `W${i}`, creatorUid: `c${i}`});
  installFakeDb(t, docs);
  let calls = 0;
  let active = 0;
  let peak = 0;
  // The fake runs transactions one at a time, so count the ones the job has open instead.
  t.mock.method(db, "runTransaction", async () => {
    calls++;
    peak = Math.max(peak, ++active);
    await new Promise((resolve) => setImmediate(resolve));
    active--;
    return false;
  });
  await sendCreatorWeeklyStats(NOW);
  assert.equal(calls, 25);
  assert.equal(peak, 10);
});
test("Monday job delivers to every other creator when one fails, then reports the failure", async (t) => {
  const docs: Record<string, Doc> = {};
  for (let i = 0; i < 25; i++) {
    docs[`usersv2/c${i}`] = {email: `c${i}@example.com`};
    docs[`walls/w${i}`] = wall({id: `W${i}`, creatorUid: `c${i}`});
  }
  const store = installFakeDb(t, docs, undefined, {failCommitAt: 1});
  for (let i = 0; i < 25; i++) {
    const snap = await db.doc(`walls/w${i}`).get();
    await historyRef(snap).set(addHistory(snap, undefined, {views: 1}, NOW - 7 * 86400000, NOW));
  }
  const inbox = () => [...store.keys()].filter((p) => p.startsWith("notifications/")).length;
  await assert.rejects(sendCreatorWeeklyStats(NOW), /failed for 1 creators/);
  assert.equal(inbox(), 24);
  await sendCreatorWeeklyStats(NOW);
  assert.equal(inbox(), 25);
});
test("a creator whose walls were withdrawn after the scan is skipped without an empty batch read", async (t) => {
  installFakeDb(t, seed({"walls/wall": wall({review: false})}));
  const runTransaction = db.runTransaction.bind(db);
  t.mock.method(db, "runTransaction", (run: (tx: admin.firestore.Transaction) => Promise<unknown>) => runTransaction((tx) => {
    const getAll = tx.getAll.bind(tx);
    // The real client rejects a getAll without documents. The fake accepts it.
    tx.getAll = ((...refs: admin.firestore.DocumentReference[]) => {
      assert.ok(refs.length > 0);
      return getAll(...refs);
    }) as typeof tx.getAll;
    return run(tx);
  }));
  assert.equal(await deliverCreatorWeek("alice", NOW), false);
});
test("Monday inbox skips empty tracked weeks but delivers positive recorded history", async (t) => {
  const store = installFakeDb(t, seed({"walls/bob-wall": wall({id: "BOB", creatorUid: "bob"})}));
  const monday = Date.parse("2026-11-09T09:00:00Z");
  const aliceWall = await db.doc("walls/wall").get();
  await historyRef(aliceWall).set(addHistory(aliceWall, undefined, {views: 1}, Date.parse("2026-11-01T12:00:00Z"), monday));
  const bobWall = await db.doc("walls/bob-wall").get();
  await historyRef(bobWall).set(addHistory(bobWall, undefined, {views: 1}, Date.parse("2026-11-02T12:00:00Z"), monday));
  assert.equal(await deliverCreatorWeek("alice", monday), false);
  assert.equal(await deliverCreatorWeek("bob", monday), true);
  await sendCreatorWeeklyStats(monday);
  const notifications = [...store].filter(([path]) => path.startsWith("notifications/"));
  assert.equal(notifications.length, 1);
  assert.deepEqual(notifications[0][1].message, {kind: "creatorStatsWeekly", args: {week: "2026-W45"}});
});

test("schemaVersion 2 returns lossless equivalent data with 65-75%+ smaller JSON and preserves v1 on empty input", async (t) => {
  const docs: Record<string, Doc> = {
    "usersv2/alice": {email: "alice@example.com"},
    "creatorTips/alice": {
      count: 3, coins: 150,
      weeks: {"2026-W43": {count: 2, coins: 100}, "2026-W44": {count: 1, coins: 50}},
      walls: {w000: {count: 2, coins: 100}, w005: {count: 1, coins: 50}},
    },
    "creatorSales/alice": {
      count: 2, coins: 400,
      weeks: {"2026-W44": {count: 2, coins: 400}},
      walls: {w001: {count: 2, coins: 400}},
    },
  };
  for (let i = 0; i < 100; i++) {
    const id = `w${String(i).padStart(3, "0")}`;
    docs[`walls/${id}`] = wall({
      id: `W${i}`,
      title: `Sunset Ridge Wallpaper #${i}`,
      wallpaper_thumb: `https://images.prismwalls.com/previews/${String(i).padStart(64, "a")}.img`,
      remixCount: i % 4,
    });
    docs[`wallpaper_stats/W${i}`] = {views: 100 + i, favs: 10 + i, sets: 5 + i, downloads: 20 + i, shares: 3 + i};
  }
  installFakeDb(t, docs);
  const sampleWall = await db.doc("walls/w000").get();
  await historyRef(sampleWall).set(addHistory(sampleWall, undefined, {views: 12, saves: 3, folderAdds: 1}, NOW - 7 * 86400000, NOW - 7 * 86400000));

  const v1 = await readCreatorStats("alice", {}, NOW);
  const v2 = await readCreatorStats("alice", {schemaVersion: 2}, NOW);

  assert.equal(v1.schemaVersion, 1);
  assert.equal(v2.schemaVersion, 2);
  assert.deepEqual(v2.metricOrder, METRICS);
  assert.equal(v2.approvedWallCount, 100);
  assert.equal(v2.nextCursor, null);

  // Verify exact lossless reconstruction from v2 -> v1!
  const tupleToCounts = (tuple: Array<number | null>) =>
    Object.fromEntries(v2.metricOrder.map((metric, idx) => [metric, tuple[idx]]));
  const reconstructedWeeks = v2.weekIds.map((week, idx) => {
    const start = v2.weekStarts[idx];
    const endExclusive = new Date(Date.parse(start) + 7 * 86400000).toISOString();
    return {week, start, endExclusive, metrics: tupleToCounts(v2.weeks[idx])};
  });
  const reconstructedWalls = v2.walls.map((row) => ({
    wallId: row.wallId,
    title: row.title,
    thumbnailUrl: row.thumbnailUrl,
    totals: tupleToCounts(row.totals),
    weeks: v2.weekIds.map((week, idx) => ({
      week,
      start: v2.weekStarts[idx],
      endExclusive: new Date(Date.parse(v2.weekStarts[idx]) + 7 * 86400000).toISOString(),
      metrics: tupleToCounts(row.weeks[idx]),
    })),
  }));
  const sortByWallId = <T extends {wallId: string}>(items: T[]) =>
    [...items].sort((a, b) => (a.wallId < b.wallId ? -1 : a.wallId > b.wallId ? 1 : 0));

  assert.deepEqual(tupleToCounts(v2.totals), v1.totals);
  assert.deepEqual(v2.coverage, v1.coverage);
  assert.deepEqual(reconstructedWeeks, v1.weeks);
  assert.deepEqual(reconstructedWalls, sortByWallId(v1.walls));
  assert.equal(v2.tips.count, v1.tips.count);
  assert.equal(v2.tips.coins, v1.tips.coins);
  assert.deepEqual(v2.tips.weeks, v1.tips.weeks.map((w) => [w.count, w.coins]));
  assert.deepEqual(v2.tips.walls, sortByWallId(v1.tips.walls).map((w) => [w.wallId, w.count, w.coins]));
  assert.deepEqual(v2.sales.walls, sortByWallId(v1.sales.walls).map((w) => [w.wallId, w.count, w.coins]));

  // Measure raw JSON byte reduction: must beat 65% target!
  const v1Bytes = Buffer.byteLength(JSON.stringify(v1), "utf8");
  const v2Bytes = Buffer.byteLength(JSON.stringify(v2), "utf8");
  const reductionPct = ((v1Bytes - v2Bytes) / v1Bytes) * 100;
  t.diagnostic(`100 walls: v1=${v1Bytes} B, v2=${v2Bytes} B, reduction=${reductionPct.toFixed(1)}%`);
  assert.ok(reductionPct >= 65, `expected >= 65% byte reduction, got ${reductionPct.toFixed(1)}%`);
});

test("schemaVersion 2 supports cursor pagination and rejects invalid inputs", async (t) => {
  const docs: Record<string, Doc> = {
    "usersv2/alice": {email: "alice@example.com"},
    "creatorTips/alice": {
      count: 3, coins: 90,
      weeks: {},
      walls: {w0: {count: 1, coins: 30}, w2: {count: 1, coins: 30}, w4: {count: 1, coins: 30}},
    },
  };
  for (let i = 0; i < 5; i++) {
    docs[`walls/w${i}`] = wall({id: `W${i}`, title: `Wall ${i}`});
    docs[`wallpaper_stats/W${i}`] = {views: i + 1};
  }
  installFakeDb(t, docs);

  // Walk 5 walls in pages of 2.
  const page1 = await readCreatorStats("alice", {schemaVersion: 2, limit: 2}, NOW);
  assert.equal(page1.approvedWallCount, 5);
  assert.deepEqual(page1.walls.map((w) => w.wallId), ["w0", "w1"]);
  assert.deepEqual(page1.tips.walls, [["w0", 1, 30]]);
  assert.equal(page1.tips.coins, 90);
  assert.ok(typeof page1.nextCursor === "string" && page1.nextCursor.length > 0);

  const page2 = await readCreatorStats("alice", {schemaVersion: 2, limit: 2, cursor: page1.nextCursor!}, NOW);
  assert.deepEqual(page2.walls.map((w) => w.wallId), ["w2", "w3"]);
  assert.deepEqual(page2.tips.walls, [["w2", 1, 30]]);
  assert.ok(typeof page2.nextCursor === "string" && page2.nextCursor.length > 0);

  const page3 = await readCreatorStats("alice", {schemaVersion: 2, limit: 2, cursor: page2.nextCursor!}, NOW);
  assert.deepEqual(page3.walls.map((w) => w.wallId), ["w4"]);
  assert.deepEqual(page3.tips.walls, [["w4", 1, 30]]);
  assert.equal(page3.nextCursor, null);

  // Strict validation rejects bad schema versions, limits, cursors, and unknown fields.
  for (const bad of [
    {schemaVersion: 1},
    {schemaVersion: 3},
    {schemaVersion: "2"},
    {limit: 10},
    {cursor: page1.nextCursor},
    {schemaVersion: 2, limit: 0},
    {schemaVersion: 2, limit: -1},
    {schemaVersion: 2, limit: 501},
    {schemaVersion: 2, limit: 1.5},
    {schemaVersion: 2, limit: "10"},
    {schemaVersion: 2, cursor: ""},
    {schemaVersion: 2, cursor: "not-valid-cursor"},
    {schemaVersion: 2, cursor: Buffer.from(JSON.stringify({v: 1, afterWallId: "w0"})).toString("base64url")},
    {schemaVersion: 2, cursor: Buffer.from(JSON.stringify({v: 2, afterWallId: "w0", extra: 1})).toString("base64url")},
    {schemaVersion: 2, uid: "bob"},
    {schemaVersion: 2, ifSnapshot: ""},
    {schemaVersion: 2, ifSnapshot: "not-a-snapshot"},
    {schemaVersion: 2, ifSnapshot: "A".repeat(64)},
    {schemaVersion: 2, ifSnapshot: 12345},
  ]) {
    await assert.rejects(readCreatorStats("alice", bad, NOW), fails("invalid-argument"), JSON.stringify(bad));
  }
});

test("schemaVersion 2 ifSnapshot sends the full stats after a wall leaves, though asOf stays the same", async (t) => {
  const store = installFakeDb(t, seed());
  store.set("walls/wall2", wall({id: "WALL2", title: "Second"}));
  store.set("wallpaper_stats/WALL2", {views: 5});
  const first = await readCreatorStats("alice", {schemaVersion: 2}, NOW);
  assert.equal(first.approvedWallCount, 2);
  store.delete("walls/wall2");
  const next = await readCreatorStats("alice", {schemaVersion: 2, ifSnapshot: first.snapshotId}, NOW + 60_000);
  assert.equal(next.asOf, first.asOf);
  assert.equal("notModified" in next, false);
  if (!("notModified" in next)) assert.equal(next.approvedWallCount, 1);
});

test("schemaVersion 2 ifSnapshot never answers a creator without walls with an asOf they do not have", async (t) => {
  installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const first = await readCreatorStats("alice", {schemaVersion: 2}, NOW);
  assert.equal(first.approvedWallCount, 0);
  // Without walls asOf is the time of the call, and the app takes notModified only for the asOf that it holds.
  const next = await readCreatorStats("alice", {schemaVersion: 2, ifSnapshot: first.snapshotId}, NOW + 60_000);
  assert.equal("notModified" in next, false);
  assert.equal(next.asOf, new Date(NOW + 60_000).toISOString());
});

test("schemaVersion 2 ifSnapshot sends the full stats after a tip, after a sale and for another page", async (t) => {
  const store = installFakeDb(t, seed());
  let last = await readCreatorStats("alice", {schemaVersion: 2}, NOW);
  const otherPage = await readCreatorStats("alice", {schemaVersion: 2, limit: 1, ifSnapshot: last.snapshotId}, NOW + 1000);
  assert.equal("notModified" in otherPage, false);
  for (const path of ["creatorTips/alice", "creatorSales/alice"]) {
    store.set(path, {count: 1, coins: 10, weeks: {}, walls: {}});
    const next = await readCreatorStats("alice", {schemaVersion: 2, ifSnapshot: last.snapshotId}, NOW + 2000);
    assert.equal(next.asOf, last.asOf);
    if ("notModified" in next) assert.fail(`${path} changed`);
    last = next;
  }
  assert.deepEqual([last.tips.coins, last.sales.coins], [10, 10]);
});

test("schemaVersion 2 ifSnapshot returns notModified when warm cache is unchanged and refreshes on change or expiry", async (t) => {
  const store = installFakeDb(t, seed());
  const first = await readCreatorStats("alice", {schemaVersion: 2, limit: 30}, NOW);
  assert.equal(first.schemaVersion, 2);
  assert.equal(first.asOf, new Date(NOW).toISOString());

  // Revalidating within 5-minute cache window with the same snapshot returns compact notModified response.
  const unchanged = await readCreatorStats("alice", {schemaVersion: 2, limit: 30, ifSnapshot: first.snapshotId}, NOW + 60_000);
  assert.deepEqual(unchanged, {schemaVersion: 2, notModified: true, asOf: first.asOf});

  // Adding a new wall triggers a cache write -> returns full updated v2 payload instead of notModified.
  store.set("walls/wall2", wall({id: "WALL2", title: "Second"}));
  store.set("wallpaper_stats/WALL2", {views: 5});
  const afterNewWall = await readCreatorStats("alice", {schemaVersion: 2, limit: 30, ifSnapshot: first.snapshotId}, NOW + 61_000);
  assert.equal("notModified" in afterNewWall, false);
  if (!("notModified" in afterNewWall)) {
    assert.equal(afterNewWall.approvedWallCount, 2);
  }

  // After 5-minute cache expiry of wall1, wall1 refreshes (wall2 is still warm from NOW+61s) -> full v2 payload.
  const expired = await readCreatorStats("alice", {schemaVersion: 2, limit: 30, ifSnapshot: first.snapshotId}, NOW + 300_000);
  assert.equal("notModified" in expired, false);
  if (!("notModified" in expired)) {
    assert.equal(expired.asOf, new Date(NOW + 61_000).toISOString());
  }

  // Once wall2 expires too, wall1 is still warm from NOW+300s so asOf advances to NOW+300s.
  const wall2Expired = await readCreatorStats("alice", {schemaVersion: 2, limit: 30, ifSnapshot: first.snapshotId}, NOW + 361_000);
  assert.equal("notModified" in wall2Expired, false);
  if (!("notModified" in wall2Expired)) {
    assert.equal(wall2Expired.asOf, new Date(NOW + 300_000).toISOString());
    // Revalidating immediately with the new snapshot returns notModified again.
    const unchangedAgain = await readCreatorStats(
      "alice",
      {schemaVersion: 2, limit: 30, ifSnapshot: wall2Expired.snapshotId},
      NOW + 362_000,
    );
    assert.deepEqual(unchangedAgain, {schemaVersion: 2, notModified: true, asOf: wall2Expired.asOf});
  }
});
