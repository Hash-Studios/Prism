import assert from "node:assert/strict";
import {spawnSync} from "node:child_process";
import {createHash} from "node:crypto";
import {db} from "../common";
import {syncPublicProfile} from "../profiles";
import test, {type TestContext} from "node:test";
import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {
  creatorDirectoryDeps,
  FOLLOWING_SCAN_CAP,
  followedBy,
  planCandidates,
  rebuildCreatorDirectory,
  similarCreators,
  type FollowEdge,
  type WallRow,
} from "../creatorDirectory";
import type {Doc} from "./fakeDb";
import {installFakeDb} from "./fakeDb";

const NOW = Date.parse("2026-10-31T12:00:00Z");
const DAY = 86_400_000;
const TODAY = "20261031";
const ALLOWED_KEYS = ["uid", "name", "username", "profilePhoto", "followerCount", "walls", "categories", "similar",
  "rank", "updatedAt"];

type Seed = Record<string, Doc>;

const ts = (ms: number) => admin.firestore.Timestamp.fromMillis(ms);
const seedOf = (...parts: Seed[]): Seed => Object.assign({}, ...parts);

function wall(id: string, creatorUid: string, ageDays: number, extra: Doc = {}): Seed {
  return {
    [`walls/${id}`]: {
      id, creatorUid, review: true, originalProtected: true, collections: ["community"],
      wallpaper_thumb: `https://img.example.com/${id.toLowerCase()}.jpg`, category: "Nature",
      createdAt: ts(NOW - ageDays * DAY), ...extra,
    },
  };
}

/** Walls `${prefix}1`, `${prefix}2`, ... for one creator, one per age in days. */
function walls(prefix: string, creatorUid: string, ages: number[]): Seed {
  return seedOf(...ages.map((age, i) => wall(`${prefix}${i + 1}`, creatorUid, age)));
}

/** A listed creator: usersv2 doc plus a public profile with private-ish fields that must never be copied. */
function creator(uid: string, user: Doc = {}): Seed {
  return {
    [`usersv2/${uid}`]: user,
    [`profiles/${uid}`]: {
      name: `Name ${uid}`, username: `user_${uid}`, profilePhoto: `https://img.example.com/${uid}.jpg`,
      followerCount: 7, bio: "private-ish", links: {site: "https://example.com"},
    },
  };
}

function stubSeams(t: TestContext, {premium = [], disabled = []}: {premium?: string[]; disabled?: string[]} = {}) {
  t.mock.method(creatorDirectoryDeps, "premium", async () => premium);
  t.mock.method(creatorDirectoryDeps, "disabledUids", async (uids: string[]) => new Set<string>(disabled.filter((uid) => uids.includes(uid))));
}

const listedIds = (store: Map<string, Doc>) =>
  [...store.keys()].filter((k) => k.startsWith("creatorDirectory/")).map((k) => k.slice("creatorDirectory/".length)).sort();

const row = (id: string, creatorUid: string, ageDays: number, category = "Nature"): WallRow =>
  ({id, creatorUid, thumb: `https://img.example.com/${id.toLowerCase()}.jpg`, category, createdMs: NOW - ageDays * DAY});

test("only eligible creators are listed", async (t) => {
  stubSeams(t, {disabled: ["banned"]});
  const store = installFakeDb(t, seedOf(
    walls("G", "good", [10, 11, 12]), creator("good"),
    walls("T", "two", [10, 11]), creator("two"),
    walls("S", "stale", [62, 63, 64]), creator("stale"),
    walls("D", "deleted", [10, 11, 12]), creator("deleted", {deleted: true}),
    walls("O", "optout", [10, 11, 12]), creator("optout", {creatorDirectoryOptOut: true}),
    walls("B", "banned", [10, 11, 12]), creator("banned"),
    walls("C", "closed", [10, 11, 12]), creator("closed"), {"creatorDeletionState/closed": {closed: true}},
    walls("N", "noprofile", [10, 11, 12]), {"usersv2/noprofile": {}},
  ));

  assert.deepEqual(await rebuildCreatorDirectory(NOW), {listed: 1, removed: 0});
  assert.deepEqual(listedIds(store), ["good"]);
});

test("walls that are not public do not count toward the minimum", async (t) => {
  stubSeams(t, {premium: ["pro"]});
  const bad: Array<[string, Doc]> = [
    ["origin", {originalProtected: false}],
    ["drop", {dropReserved: true}],
    ["streak", {is_streak_exclusive: true}],
    ["premium", {collections: ["pro"]}],
    ["creator-priced", {creatorPrice: 40}],
  ];
  const mixed = bad.map(([name, extra]) => seedOf(
    wall(`${name}-1`, `k-${name}`, 10), wall(`${name}-2`, `k-${name}`, 11),
    wall(`${name}-3`, `k-${name}`, 12, extra), creator(`k-${name}`),
  ));
  const store = installFakeDb(t, seedOf(walls("C", "ctl", [10, 11, 12]), creator("ctl"), ...mixed));

  assert.deepEqual(await rebuildCreatorDirectory(NOW), {listed: 1, removed: 0});
  assert.deepEqual(listedIds(store), ["ctl"]);
});

test("planCandidates scores new creators, old creators, and recent follows", () => {
  const old = [row("O1", "old", 40), row("O2", "old", 41), row("O3", "old", 42)];
  const fresh = [row("N1", "new", 5), row("N2", "new", 2), row("N3", "new", 1)];
  const scored = (candidates: ReturnType<typeof planCandidates>, uid: string) =>
    candidates.find((c) => c.uid === uid)?.score;

  const noActivity = planCandidates({walls: [...old, ...fresh], daily: [], edges: [], nowMs: NOW});
  assert.equal(scored(noActivity, "new"), 3);
  assert.equal(scored(noActivity, "old"), 0);

  const active = planCandidates({
    walls: fresh,
    daily: [{wallId: "N1", day: TODAY, favs: 4, sets: 0}],
    edges: [],
    nowMs: NOW,
  });
  assert.equal(scored(active, "new"), 13);

  const followed: FollowEdge[] = [{followerUid: "x", targetUid: "old", createdMs: NOW}];
  const withFollow = planCandidates({walls: old, daily: [], edges: followed, nowMs: NOW});
  assert.equal(scored(withFollow, "old"), 4);
});

test("creators with more recent activity rank first", async (t) => {
  stubSeams(t);
  const store = installFakeDb(t, seedOf(
    walls("RA", "rankA", [40, 41, 42]), creator("rankA"),
    walls("RB", "rankB", [40, 41, 42]), creator("rankB"),
    {[`wallpaper_stats_daily/${TODAY}_RA1`]: {wallId: "RA1", day: TODAY, favs: 3, sets: 1}},
  ));

  assert.deepEqual(await rebuildCreatorDirectory(NOW), {listed: 2, removed: 0});
  assert.equal(store.get("creatorDirectory/rankA")?.rank, 1);
  assert.equal(store.get("creatorDirectory/rankB")?.rank, 2);
});

test("a creator lists the top four walls by today's saves and sets, then newest", async (t) => {
  stubSeams(t);
  const store = installFakeDb(t, seedOf(
    walls("T", "top", [20, 19, 18, 17, 16, 15]), creator("top"),
    {[`wallpaper_stats_daily/${TODAY}_T3`]: {wallId: "T3", day: TODAY, favs: 5, sets: 0}},
    {[`wallpaper_stats_daily/${TODAY}_T1`]: {wallId: "T1", day: TODAY, favs: 3, sets: 0}},
    {[`wallpaper_stats_daily/${TODAY}_T5`]: {wallId: "T5", day: TODAY, favs: 1, sets: 2}},
  ));

  await rebuildCreatorDirectory(NOW);
  const doc = store.get("creatorDirectory/top");
  assert.deepEqual(doc?.walls, [
    {id: "T3", thumb: "https://img.example.com/t3.jpg"},
    {id: "T5", thumb: "https://img.example.com/t5.jpg"},
    {id: "T1", thumb: "https://img.example.com/t1.jpg"},
    {id: "T6", thumb: "https://img.example.com/t6.jpg"},
  ]);
});

test("the directory doc keeps only public fields, with the top three categories", async (t) => {
  stubSeams(t);
  const categories = ["Nature", "Nature", "Nature", "Space", "Space", "Abstract", "Abstract", "Flat"];
  const fieldWalls = seedOf(...categories.map((category, i) => wall(`F${i + 1}`, "fields", i + 1, {category})));
  const store = installFakeDb(t, seedOf(
    fieldWalls,
    creator("fields", {email: "fields@example.com", coins: 5, xp: 9}),
  ));

  await rebuildCreatorDirectory(NOW);
  const doc = store.get("creatorDirectory/fields") as Doc;
  assert.ok(Object.keys(doc).every((key) => ALLOWED_KEYS.includes(key)), Object.keys(doc).join(","));
  for (const hidden of ["bio", "links", "email", "coins", "xp"]) assert.equal(doc[hidden], undefined, hidden);
  assert.equal(doc.uid, "fields");
  assert.equal(doc.name, "Name fields");
  assert.equal(doc.username, "user_fields");
  assert.equal(doc.profilePhoto, "https://img.example.com/fields.jpg");
  assert.equal(doc.followerCount, 7);
  assert.deepEqual(doc.categories, ["Nature", "Abstract", "Space"]);
});

test("a stale directory doc for a creator that is no longer eligible is deleted", async (t) => {
  stubSeams(t);
  const store = installFakeDb(t, {"creatorDirectory/old": {uid: "old", name: "Old"}});

  assert.deepEqual(await rebuildCreatorDirectory(NOW), {listed: 0, removed: 1});
  assert.equal(store.has("creatorDirectory/old"), false);
});

test("with no walls the rebuild writes nothing", async (t) => {
  stubSeams(t);
  const store = installFakeDb(t);

  assert.deepEqual(await rebuildCreatorDirectory(NOW), {listed: 0, removed: 0});
  assert.equal(store.size, 0);
});

test("similarCreators ranks co-followed creators above shared categories", () => {
  const entries = [
    {uid: "A", categories: ["Nature"]},
    {uid: "B", categories: ["Nature"]},
    {uid: "C", categories: ["Space"]},
  ];
  const edges: FollowEdge[] = [
    {followerUid: "x", targetUid: "A", createdMs: NOW},
    {followerUid: "x", targetUid: "C", createdMs: NOW},
    {followerUid: "y", targetUid: "A", createdMs: NOW},
    {followerUid: "y", targetUid: "C", createdMs: NOW},
    {followerUid: "x", targetUid: "Z", createdMs: NOW},
    {followerUid: "y", targetUid: "Z", createdMs: NOW},
  ];
  const similar = similarCreators(entries, edges);

  assert.deepEqual(similar.get("A"), ["C", "B"]);
  assert.deepEqual(similar.get("B"), ["A"]);
  assert.deepEqual(similar.get("C"), ["A"]);
  for (const [uid, list] of similar) {
    assert.equal(list.includes("Z"), false);
    assert.equal(list.includes(uid), false);
  }

  const apart = similarCreators([{uid: "D", categories: ["Art"]}, {uid: "E", categories: ["Music"]}], []);
  assert.deepEqual(apart.get("D"), []);
  assert.deepEqual(apart.get("E"), []);
});

function installFollowDb(t: TestContext, seed: Seed = {}) {
  if (!seed["usersv2/v"]) stubSeams(t);
  return installFakeDb(t, seedOf(creator("v"), creator("c"),
    {"usersv2/a": {}, "usersv2/b": {}}, seed));
}

test("followedBy counts only people the viewer follows and returns names and photos", async (t) => {
  installFollowDb(t, {
    "profiles/v/following/a": {targetUid: "a", createdAt: ts(NOW - DAY)},
    "profiles/v/following/b": {targetUid: "b", createdAt: ts(NOW - 2 * DAY)},
    "profiles/c/followers/a": {followerUid: "a", createdAt: ts(NOW)},
    "profiles/c/followers/z": {followerUid: "z", createdAt: ts(NOW)},
    "profiles/c/followers/b": {followerUid: "b", createdAt: ts(NOW)},
    "profiles/a": {name: "Ann", username: "ann", profilePhoto: "https://img.example.com/a.jpg"},
    "profiles/b": {name: "Ben", username: "ben"},
    "profiles/z": {name: "Zed", username: "zed"},
  });

  const result = await followedBy("v", "c", NOW);
  assert.deepEqual(Object.keys(result).sort(), ["count", "people"]);
  assert.equal(result.count, 2);
  assert.deepEqual(result.people, [
    {name: "Ann", photo: "https://img.example.com/a.jpg"},
    {name: "Ben", photo: ""},
  ]);
  for (const person of result.people) assert.deepEqual(Object.keys(person).sort(), ["name", "photo"]);
  assert.equal(JSON.stringify(result).includes("Zed"), false);
});

test("followedBy scans only the viewer's newest follows", async (t) => {
  const following: Seed = {};
  for (let i = 0; i <= FOLLOWING_SCAN_CAP; i++) {
    following[`profiles/v/following/u${i}`] = {targetUid: `u${i}`, createdAt: ts(NOW - i * 1000)};
  }
  installFollowDb(t, seedOf(following, {
    [`profiles/c/followers/u${FOLLOWING_SCAN_CAP}`]: {followerUid: `u${FOLLOWING_SCAN_CAP}`, createdAt: ts(NOW)},
  }));

  assert.equal(FOLLOWING_SCAN_CAP, 500);
  assert.deepEqual(await followedBy("v", "c", NOW), {count: 0, people: []});
});

test("followedBy caches its result for a day", async (t) => {
  const store = installFollowDb(t, {
    "profiles/v/following/a": {targetUid: "a", createdAt: ts(NOW)},
    "profiles/a": {name: "Ann"},
  });

  assert.deepEqual(await followedBy("v", "c", NOW), {count: 0, people: []});
  const key = createHash("sha256").update(JSON.stringify(["v", "c"])).digest("hex");
  assert.equal((store.get(`followedByCache/${key}`)?.expireAt as admin.firestore.Timestamp).toMillis(), NOW + DAY);

  store.set("profiles/c/followers/a", {followerUid: "a", createdAt: ts(NOW)});
  assert.deepEqual(await followedBy("v", "c", NOW + 1000), {count: 0, people: []});
  assert.deepEqual(await followedBy("v", "c", NOW + DAY + 1), {
    count: 1,
    people: [{name: "Ann", photo: ""}],
  });
});

test("a cached person who unfollows the creator is dropped on the next hit", async (t) => {
  const store = installFollowDb(t, {
    "profiles/v/following/a": {targetUid: "a", createdAt: ts(NOW)},
    "profiles/c/followers/a": {followerUid: "a", createdAt: ts(NOW)},
    "profiles/a": {name: "Ann"},
  });

  assert.deepEqual(await followedBy("v", "c", NOW), {count: 1, people: [{name: "Ann", photo: ""}]});
  store.delete("profiles/c/followers/a");
  assert.deepEqual(await followedBy("v", "c", NOW + 1000), {count: 0, people: []});
});

test("followedBy returns zero when the viewer follows nobody", async (t) => {
  installFollowDb(t);

  assert.deepEqual(await followedBy("v", "c", NOW), {count: 0, people: []});
});

test("cache keys cannot collide for custom UIDs containing underscores", async (t) => {
  installFollowDb(t, seedOf(creator("a_b"), creator("a"), creator("b_c"), creator("friend"), {
    "profiles/a_b/following/friend": {createdAt: ts(NOW)},
    "profiles/c/followers/friend": {followerUid: "friend", createdAt: ts(NOW)},
  }));
  assert.equal((await followedBy("a_b", "c", NOW)).count, 1);
  assert.deepEqual(await followedBy("a", "b_c", NOW), {count: 0, people: []});
});

test("cached followed-by people disappear after unfollow or either-direction block", async (t) => {
  stubSeams(t);
  const store = installFollowDb(t, seedOf(creator("v"), creator("c"), creator("a"), {
    "profiles/v/following/a": {createdAt: ts(NOW)},
    "profiles/c/followers/a": {followerUid: "a", createdAt: ts(NOW)},
  }));
  assert.equal((await followedBy("v", "c", NOW)).count, 1);
  store.delete("profiles/v/following/a");
  assert.deepEqual(await followedBy("v", "c", NOW + 1), {count: 0, people: []});
  store.set("profiles/v/following/a", {createdAt: ts(NOW)});
  store.set("usersv2/a/blockedUsers/v", {});
  assert.deepEqual(await followedBy("v", "c", NOW + 2), {count: 0, people: []});
});

test("followed-by hides disabled people and a creator who blocks the viewer", async (t) => {
  stubSeams(t, {disabled: ["a"]});
  const store = installFollowDb(t, seedOf(creator("v"), creator("c"), creator("a"), {
    "profiles/v/following/a": {createdAt: ts(NOW)},
    "profiles/c/followers/a": {followerUid: "a", createdAt: ts(NOW)},
  }));
  assert.deepEqual(await followedBy("v", "c", NOW), {count: 0, people: []});
  store.set("usersv2/c/blockedUsers/v", {});
  assert.deepEqual(await followedBy("v", "c", NOW + 1), {count: 0, people: []});
});

test("profile sync removes opted-out directory entries from current source state", async (t) => {
  const store = installFakeDb(t, seedOf(creator("v", {creatorDirectoryOptOut: true}),
    {"creatorDirectory/v": {name: "Old"}}));
  await syncPublicProfile("v");
  assert.equal(store.has("creatorDirectory/v"), false);
});

test("cached lookups still count toward the daily rate limit", async (t) => {
  const store = installFollowDb(t);
  await followedBy("v", "c", NOW);
  store.set("followedByRateDaily/v", {day: "2026-10-31", count: 300});
  await assert.rejects(followedBy("v", "c", NOW + 1), {code: "resource-exhausted"});
});

test("similar creator planning stays within a bounded heap for a dense follower", () => {
  const result = spawnSync(process.execPath, ["--max-old-space-size=128", "-e", `
    const {similarCreators} = require(${JSON.stringify(require.resolve("../creatorDirectory"))});
    const entries = Array.from({length: 2000}, (_, i) => ({uid: 'c' + i, categories: []}));
    const edges = entries.map(({uid}) => ({followerUid: 'viewer', targetUid: uid, createdMs: 0}));
    const similar = similarCreators(entries, edges);
    require('node:assert/strict').deepEqual(similar.get('c0'), entries.slice(1, 13).map(({uid}) => uid));
  `], {timeout: 30_000, encoding: "utf8"});
  assert.equal(result.status, 0, result.stderr);
});

test("publication rechecks an opt-out that occurs after candidate reads", async (t) => {
  stubSeams(t);
  const store = installFakeDb(t, seedOf(walls("R", "race", [1, 2, 3]), creator("race")));
  t.mock.method(creatorDirectoryDeps, "disabledUids", async () => {
    store.set("usersv2/race", {creatorDirectoryOptOut: true});
    return new Set<string>();
  });
  await rebuildCreatorDirectory(NOW);
  assert.equal(store.has("creatorDirectory/race"), false);
});

test("cached followed-by counts exclude deleted people and closed deletion barriers", async (t) => {
  const store = installFollowDb(t, {
    "profiles/v/following/a": {createdAt: ts(NOW)},
    "profiles/c/followers/a": {followerUid: "a", createdAt: ts(NOW)},
    "profiles/a": {name: "Ann"},
  });
  assert.equal((await followedBy("v", "c", NOW)).count, 1);
  store.set("usersv2/a", {deleted: true});
  assert.deepEqual(await followedBy("v", "c", NOW + 1), {count: 0, people: []});
  store.set("usersv2/a", {});
  store.set("creatorDeletionState/a", {closed: true});
  assert.deepEqual(await followedBy("v", "c", NOW + 2), {count: 0, people: []});
});

test("followed-by suppresses blocks in either direction for every returned relationship", async (t) => {
  const store = installFollowDb(t, {
    "profiles/v/following/a": {createdAt: ts(NOW)},
    "profiles/c/followers/a": {followerUid: "a", createdAt: ts(NOW)},
    "profiles/a": {name: "Ann"},
  });
  assert.equal((await followedBy("v", "c", NOW)).count, 1);
  for (const path of [
    "usersv2/v/blockedUsers/a", "usersv2/a/blockedUsers/v",
    "usersv2/c/blockedUsers/a", "usersv2/a/blockedUsers/c",
    "usersv2/v/blockedUsers/c", "usersv2/c/blockedUsers/v",
  ]) {
    store.set(path, {});
    assert.deepEqual(await followedBy("v", "c", NOW + 1), {count: 0, people: []}, path);
    store.delete(path);
  }
});

test("rebuildCreatorDirectory does not read follow edges older than 7 days", async (t) => {
  stubSeams(t);
  const oldEdges: Seed = {};
  for (let i = 0; i < 25; i++) {
    oldEdges[`profiles/u${i}/following/other`] = {targetUid: "other", createdAt: ts(NOW - 8 * DAY)};
  }
  const observed = {reads: 0, writes: 0, outsideReads: 0, outsideWrites: 0};
  const store = installFakeDb(t, seedOf(
    walls("A", "alice", [10, 11, 12]), creator("alice"),
    walls("B", "bob", [10, 11, 12]), creator("bob"),
    oldEdges,
    // Exact 7-day boundary: planCandidates ignores ago === 7, so it must not be read.
    {"profiles/boundary/following/bob": {targetUid: "bob", createdAt: ts(NOW - 7 * DAY)}},
    // Just inside 7 days: must be read and lift bob above alice.
    {"profiles/recent/following/bob": {targetUid: "bob", createdAt: ts(NOW - 7 * DAY + 1)}},
  ), observed);

  await rebuildCreatorDirectory(NOW);
  assert.equal(store.get("creatorDirectory/bob")?.rank, 1);
  assert.equal(store.get("creatorDirectory/alice")?.rank, 2);
  // 6 walls + 1 empty daily + 1 recent follow + 1 empty directory + 6 candidate docs + 2 empty follower scans = 17.
  assert.equal(observed.outsideReads, 17);
});

test("rebuildCreatorDirectory skips follower reads when 0 or 1 creators are listed", async (t) => {
  stubSeams(t);
  const followerQueries: string[] = [];
  const spyOnFollowers = () => {
    const orig = db.collection.bind(db);
    t.mock.method(db, "collection", (name: string) => {
      const col = orig(name);
      if (name !== "profiles") return col;
      const origDoc = col.doc.bind(col);
      return {
        ...col,
        doc: (id: string) => {
          const docRef = origDoc(id);
          const origSub = docRef.collection.bind(docRef);
          return {
            ...docRef,
            collection: (sub: string) => {
              if (sub === "followers") followerQueries.push(`${id}/${sub}`);
              return origSub(sub);
            },
          };
        },
      };
    });
  };

  installFakeDb(t, {"profiles/x/followers/f1": {followerUid: "f1", createdAt: ts(NOW)}});
  spyOnFollowers();
  assert.deepEqual(await rebuildCreatorDirectory(NOW), {listed: 0, removed: 0});
  assert.deepEqual(followerQueries, []);

  installFakeDb(t, seedOf(
    walls("A", "alice", [10, 11, 12]), creator("alice"),
    {"profiles/alice/followers/f1": {followerUid: "f1", createdAt: ts(NOW)}},
  ));
  spyOnFollowers();
  assert.deepEqual(await rebuildCreatorDirectory(NOW), {listed: 1, removed: 0});
  assert.deepEqual(followerQueries, []);
});

test("rebuildCreatorDirectory computes similar creators from mirrored followers including old edges", async (t) => {
  stubSeams(t);
  const mirrored = (followerUid: string, targetUid: string, ageDays: number): Seed => ({
    [`profiles/${followerUid}/following/${targetUid}`]: {targetUid, createdAt: ts(NOW - ageDays * DAY), notify: false},
    [`profiles/${targetUid}/followers/${followerUid}`]: {followerUid, createdAt: ts(NOW - ageDays * DAY), notify: false},
  });
  const seed = seedOf(
    walls("A", "a", [10, 11, 12]), creator("a"),
    walls("B", "b", [10, 11, 12]), creator("b"),
    walls("C", "c", [10, 11, 12]), creator("c"),
    walls("D", "d", [10, 11, 12]), creator("d"),
    mirrored("u1", "a", 30), mirrored("u1", "c", 45),
    mirrored("u2", "a", 20), mirrored("u2", "c", 2),
    mirrored("u3", "a", 15), mirrored("u3", "d", 100),
    mirrored("u1", "unlisted", 1), mirrored("u2", "unlisted", 1),
  );
  // Override category on c and d so co-follow ranking clearly beats shared Nature category with b.
  for (const id of ["C1", "C2", "C3"]) seed[`walls/${id}`] = {...seed[`walls/${id}`], category: "Space"};
  for (const id of ["D1", "D2", "D3"]) seed[`walls/${id}`] = {...seed[`walls/${id}`], category: "Abstract"};

  const store = installFakeDb(t, seed);
  await rebuildCreatorDirectory(NOW);

  const entries = ["a", "b", "c", "d"].map((uid) => ({
    uid,
    categories: (store.get(`creatorDirectory/${uid}`)?.categories as string[]) ?? [],
  }));
  const allEdges: FollowEdge[] = [
    {followerUid: "u1", targetUid: "a", createdMs: NOW - 30 * DAY},
    {followerUid: "u1", targetUid: "c", createdMs: NOW - 45 * DAY},
    {followerUid: "u2", targetUid: "a", createdMs: NOW - 20 * DAY},
    {followerUid: "u2", targetUid: "c", createdMs: NOW - 2 * DAY},
    {followerUid: "u3", targetUid: "a", createdMs: NOW - 15 * DAY},
    {followerUid: "u3", targetUid: "d", createdMs: NOW - 100 * DAY},
    {followerUid: "u1", targetUid: "unlisted", createdMs: NOW - DAY},
    {followerUid: "u2", targetUid: "unlisted", createdMs: NOW - DAY},
  ];
  const expected = similarCreators(entries, allEdges);
  for (const uid of ["a", "b", "c", "d"]) {
    assert.deepEqual(store.get(`creatorDirectory/${uid}`)?.similar, expected.get(uid), uid);
  }
  assert.deepEqual(store.get("creatorDirectory/a")?.similar, ["c", "d", "b"]);
});

test("rebuildCreatorDirectory caps each listed creator follower query at floor(20000 / listed)", async (t) => {
  stubSeams(t);
  const limits: Array<{uid: string; limit: number | undefined; order: string | undefined}> = [];
  installFakeDb(t, seedOf(
    walls("A", "a", [10, 11, 12]), creator("a"),
    walls("B", "b", [10, 11, 12]), creator("b"),
    walls("C", "c", [10, 11, 12]), creator("c"),
  ));
  const orig = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => {
    const col = orig(name);
    if (name !== "profiles") return col;
    const origDoc = col.doc.bind(col);
    return {
      ...col,
      doc: (id: string) => {
        const docRef = origDoc(id);
        const origSub = docRef.collection.bind(docRef);
        return {
          ...docRef,
          collection: (sub: string) => {
            const subCol = origSub(sub);
            if (sub !== "followers") return subCol;
            const rec = {uid: id, limit: undefined as number | undefined, order: undefined as string | undefined};
            limits.push(rec);
            const wrap = (q: admin.firestore.Query): admin.firestore.Query => ({
              ...q,
              orderBy: (field: string | admin.firestore.FieldPath, dir?: "asc" | "desc") => {
                rec.order = `${String(field)}:${dir ?? "asc"}`;
                return wrap(q.orderBy(field, dir));
              },
              select: (...fields: Array<string | admin.firestore.FieldPath>) => wrap(q.select(...fields)),
              limit: (n: number) => {
                rec.limit = n;
                return wrap(q.limit(n));
              },
            } as admin.firestore.Query);
            return wrap(subCol);
          },
        };
      },
    };
  });

  await rebuildCreatorDirectory(NOW);
  assert.deepEqual(
    limits.sort((x, y) => x.uid.localeCompare(y.uid)),
    ["a", "b", "c"].map((uid) => ({uid, limit: Math.floor(20_000 / 3), order: "createdAt:desc"})),
  );
});

test("rebuildCreatorDirectory warns once per run however many creators reach the follower cap", async (t) => {
  stubSeams(t);
  const cap = Math.floor(20_000 / 3);
  const followers: Seed = {};
  for (const uid of ["a", "b"]) {
    for (let i = 0; i < cap; i++) followers[`profiles/${uid}/followers/f${i}`] = {createdAt: ts(NOW - 30 * DAY - i)};
  }
  installFakeDb(t, seedOf(
    walls("A", "a", [10, 11, 12]), creator("a"),
    walls("B", "b", [10, 11, 12]), creator("b"),
    walls("C", "c", [10, 11, 12]), creator("c"),
    followers,
  ));
  const warn = t.mock.method(logger, "warn", () => undefined);

  await rebuildCreatorDirectory(NOW);
  assert.deepEqual(warn.mock.calls.map((call) => call.arguments),
    [["rebuildCreatorDirectory: follower edges hit the read cap.", {creators: 2, cap}]]);
});
