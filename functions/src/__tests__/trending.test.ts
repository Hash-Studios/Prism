import assert from "node:assert/strict";
import test from "node:test";
import * as admin from "firebase-admin";
import {db} from "../common";
import {computeTrending, mergeBoosted, popularWallIds, trendingDays, trendingWallIds} from "../trending";
import {installFakeDb} from "./fakeDb";

const NOW = new Date("2026-01-10T12:00:00Z");

test("the trending window is the last 7 UTC days, newest first", () => {
  assert.deepEqual(trendingDays(NOW.getTime()), [
    "20260110", "20260109", "20260108", "20260107", "20260106", "20260105", "20260104",
  ]);
});

test("a day scores sets x3, downloads x2, favs x2, shares x2 and views, and older days count 0.8 per day", () => {
  const days = trendingDays(NOW.getTime());
  const ids = trendingWallIds([
    {wallId: "A", day: "20260110", sets: 1}, // 3
    {wallId: "B", day: "20260110", downloads: 1}, // 2
    {wallId: "B", day: "20260109", sets: 1, views: 2}, // (3 + 2) * 0.8 = 4, so B = 6
    {wallId: "C", day: "20260110", favs: 1, shares: 1, views: 1}, // 5
    {wallId: "D", day: "20260103", sets: 100}, // outside the window
    {wallId: "E", day: "20260110"}, // no score
  ], days);
  assert.deepEqual(ids, ["B", "C", "A"]);
});

test("an old burst loses to steady recent activity", () => {
  const days = trendingDays(NOW.getTime());
  const ids = trendingWallIds([
    {wallId: "OLD", day: "20260104", sets: 3}, // 9 * 0.8^6 = 2.36
    {wallId: "NEW", day: "20260110", sets: 1}, // 3
  ], days);
  assert.deepEqual(ids, ["NEW", "OLD"]);
});

test("the trending list holds at most 100 ids and ignores bad docs", () => {
  const days = trendingDays(NOW.getTime());
  const docs: Array<Record<string, unknown>> = Array.from({length: 150}, (_, i) => ({
    wallId: `W${i}`, day: "20260110", sets: i + 1,
  }));
  docs.push({day: "20260110", sets: 999}, {wallId: "X", day: "20260110", sets: "many"});
  const ids = trendingWallIds(docs, days);
  assert.equal(ids.length, 100);
  assert.equal(ids[0], "W149");
});

test("popular ranks all-time sets x3, downloads x2, favs x2 and views", () => {
  const ids = popularWallIds([
    {id: "A", data: {views: 10}},
    {id: "B", data: {views: 1, sets: 2, downloads: 1}}, // 1 + 6 + 2 = 9
    {id: "C", data: {views: "30"}}, // legacy string views
    {id: "D", data: {favs: 4}}, // 8
    {id: "E", data: {}},
  ]);
  assert.deepEqual(ids, ["C", "A", "B", "D"]);
});

test("computeTrending writes trending/current and popular/current from the stats docs", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  const store = installFakeDb(t, {
    "wallpaper_stats_daily/20260110_A": {wallId: "A", day: "20260110", sets: 2},
    "wallpaper_stats_daily/20260109_B": {wallId: "B", day: "20260109", downloads: 1},
    "wallpaper_stats_daily/20260101_Z": {wallId: "Z", day: "20260101", sets: 50},
    "wallpaper_stats/A": {views: 5, sets: 2},
    "wallpaper_stats/B": {views: 50},
    "wallpaper_stats/Z": {views: 1, sets: 50},
  });
  await computeTrending.run({jobName: "t", scheduleTime: NOW.toISOString()});
  const trending = store.get("trending/current");
  assert.deepEqual(trending?.wallIds, ["A", "B"]);
  assert.ok(trending?.updatedAt instanceof admin.firestore.Timestamp);
  const popular = store.get("popular/current");
  assert.deepEqual(popular?.wallIds, ["Z", "B", "A"]);
  assert.ok(popular?.updatedAt instanceof admin.firestore.Timestamp);
});

const HOUR_MS = 60 * 60 * 1000;

test("computeTrending skips wallpaper_stats and popular/current write when refreshed 3 hours ago", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  const observed = {reads: 0, writes: 0, outsideReads: 0, outsideWrites: 0};
  const store = installFakeDb(t, {
    "wallpaper_stats_daily/20260110_A": {wallId: "A", day: "20260110", sets: 2},
    "wallpaper_stats/A": {views: 5, sets: 2},
    "wallpaper_stats/B": {views: 50},
  }, observed);

  await computeTrending.run({jobName: "t", scheduleTime: NOW.toISOString()});
  const firstPopular = store.get("popular/current");
  assert.deepEqual(firstPopular?.wallIds, ["B", "A"]);
  assert.equal(observed.outsideWrites, 1);

  let statsQueried = false;
  const fakeCollection = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => {
    if (name === "wallpaper_stats") statsQueried = true;
    return fakeCollection(name);
  });

  observed.outsideWrites = 0;
  const later = new Date(NOW.getTime() + 3 * HOUR_MS);
  t.mock.timers.setTime(later.getTime());
  store.set("wallpaper_stats_daily/20260110_C", {wallId: "C", day: "20260110", sets: 5});
  store.set("wallpaper_stats/C", {views: 500});

  await computeTrending.run({jobName: "t", scheduleTime: later.toISOString()});

  assert.equal(statsQueried, false);
  assert.equal(observed.outsideWrites, 0);
  assert.deepEqual(store.get("popular/current"), firstPopular);
  assert.deepEqual(store.get("trending/current")?.wallIds, ["C", "A"]);
});

test("computeTrending refreshes popular/current when updatedAt is 23 hours old", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  const staleAt = admin.firestore.Timestamp.fromMillis(NOW.getTime() - 23 * HOUR_MS);
  const store = installFakeDb(t, {
    "popular/current": {wallIds: ["OLD"], updatedAt: staleAt},
    "wallpaper_stats_daily/20260110_A": {wallId: "A", day: "20260110", sets: 2},
    "wallpaper_stats/B": {views: 50},
  });

  await computeTrending.run({jobName: "t", scheduleTime: NOW.toISOString()});

  const popular = store.get("popular/current");
  assert.deepEqual(popular?.wallIds, ["B"]);
  assert.deepEqual(popular?.updatedAt, admin.firestore.Timestamp.fromDate(NOW));
});

test("computeTrending refreshes popular/current when updatedAt is missing or malformed or wallIds is invalid or empty", async (t) => {
  const cases: Array<[string, Record<string, unknown>]> = [
    ["missing updatedAt", {wallIds: ["OLD"]}],
    ["string updatedAt", {wallIds: ["OLD"], updatedAt: NOW.toISOString()}],
    ["future updatedAt", {wallIds: ["OLD"], updatedAt: admin.firestore.Timestamp.fromMillis(NOW.getTime() + HOUR_MS)}],
    ["missing wallIds", {updatedAt: admin.firestore.Timestamp.fromDate(NOW)}],
    ["non-array wallIds", {wallIds: "OLD", updatedAt: admin.firestore.Timestamp.fromDate(NOW)}],
    ["empty wallIds", {wallIds: [], updatedAt: admin.firestore.Timestamp.fromDate(NOW)}],
  ];
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  for (const [label, seedDoc] of cases) {
    await t.test(label, async (st) => {
      const store = installFakeDb(st, {
        "popular/current": seedDoc,
        "wallpaper_stats/B": {views: 50},
      });
      await computeTrending.run({jobName: "t", scheduleTime: NOW.toISOString()});
      const popular = store.get("popular/current");
      assert.deepEqual(popular?.wallIds, ["B"]);
      assert.deepEqual(popular?.updatedAt, admin.firestore.Timestamp.fromDate(NOW));
    });
  }
});

test("computeTrending keeps active boosts, newest first, ahead of the scored list", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  const ms = NOW.getTime();
  const store = installFakeDb(t, {
    "wallpaper_stats_daily/20260110_A": {wallId: "A", day: "20260110", sets: 2},
    "wallpaper_stats_daily/20260110_B": {wallId: "B", day: "20260110", sets: 1},
    "boosts/B": {wallId: "B", uid: "u1", startsAt: ms - 1000, endsAt: ms + 1000},
    "boosts/n": {wallId: "n", uid: "u2", startsAt: ms - 500, endsAt: ms + 2000},
    "boosts/docId": {wallId: "docId", trendingId: "LEGACY", uid: "u4", startsAt: ms - 200, endsAt: ms + 3000},
    "boosts/OLD": {wallId: "OLD", uid: "u3", startsAt: ms - 9000, endsAt: ms - 1},
  });
  await computeTrending.run({jobName: "t", scheduleTime: NOW.toISOString()});
  assert.deepEqual(store.get("trending/current")?.wallIds, ["LEGACY", "N", "B", "A"]);
});

test("computeTrending keeps a boost bought while the job reads the stats", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  const ms = NOW.getTime();
  const store = installFakeDb(t, {"wallpaper_stats_daily/20260110_A": {wallId: "A", day: "20260110", sets: 2}});
  const fakeCollection = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => {
    const collection = fakeCollection(name);
    if (name !== "wallpaper_stats") return collection;
    return {
      orderBy: (...args: Parameters<typeof collection.orderBy>) => ({
        limit: (n: number) => ({
          get: async () => {
            store.set("boosts/LATE", {wallId: "LATE", uid: "u1", startsAt: ms, endsAt: ms + 1000});
            return collection.orderBy(...args).limit(n).get();
          },
        }),
      }),
    };
  });
  await computeTrending.run({jobName: "t", scheduleTime: NOW.toISOString()});
  assert.deepEqual(store.get("trending/current")?.wallIds, ["LATE", "A"]);
});

test("mergeBoosted keeps the boosted ids first and the list at 100", () => {
  assert.deepEqual(mergeBoosted([], ["A", "B"]), ["A", "B"]);
  assert.deepEqual(mergeBoosted(["x", "X", "b"], ["A", "B"]), ["X", "B", "A"]);
  const merged = mergeBoosted(["Z"], Array.from({length: 100}, (_, i) => `W${i}`));
  assert.equal(merged.length, 100);
  assert.equal(merged[0], "Z");
  assert.equal(merged[99], "W98");
});
