import assert from "node:assert/strict";
import test from "node:test";
import * as admin from "firebase-admin";
import {classification, resetClassificationCache, resolveOriginalAccess, originalAccessDelivery} from "../originalAccess";
import {refundableDelta} from "../coinsCallables";
import {dayKey, resetEconomyCache, DEFAULT_ECONOMY} from "../economy";
import {installFakeDb} from "./fakeDb";
import {r2ObjectId} from "../r2Storage";
const OBJECT_ID = r2ObjectId({uid: "owner", repo: "walls", path: "original/path", sha: "c".repeat(40),
  sourceKind: "owned"}, "b".repeat(64));

test("original access is available in both app callable regions", () => {
  assert.deepEqual(resolveOriginalAccess.__endpoint.region, ["asia-south1", "us-central1"]);
});

function setup(t: Parameters<typeof installFakeDb>[0], wall = {}, user = {}, privateData = {}) {
  const previousEnv = {...process.env};
  t.after(() => {
    process.env = previousEnv;
  });
  Object.assign(process.env, {R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access",
    R2_SECRET_ACCESS_KEY: "secret", R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview",
    R2_PREVIEW_BASE_URL: "https://images.example.com", GH_REPO_WALLS: "walls"});
  resetEconomyCache();
  resetClassificationCache();
  t.mock.method(admin.remoteConfig(), "getTemplate", async () => ({parameters: {
    premiumCollections: {defaultValue: {value: "[\"premium\"]"}},
  }}));
  const uid = "owner";
  const sha = "c".repeat(40);
  const originalDigest = "b".repeat(64);
  const thumbDigest = "d".repeat(64);
  const originalId = OBJECT_ID;
  const thumbId = r2ObjectId({uid, repo: "walls", path: "thumb_path", sha, sourceKind: "owned"}, thumbDigest);
  const original = {bucket: "private", object: `private-originals/${originalId}`, objectId: originalId,
    sha256: originalDigest, uid, repo: "walls", path: "original/path", sha, sourceKind: "owned" as const};
  const thumb = {bucket: "private", object: `private-originals/${thumbId}`, objectId: thumbId,
    sha256: thumbDigest, uid, repo: "walls", path: "thumb_path", sha, sourceKind: "owned" as const, previewObjectId: thumbId};
  t.mock.method(originalAccessDelivery, "sign", async () => ({url: "https://private.test/signed",
    objectId: originalId, expiresAt: Date.now() + 60_000}));
  return installFakeDb(t, {
    "walls/document-not-asset": {id: "asset", review: true, originalProtected: true,
      originalObjectId: originalId, collections: ["premium"], wallpaper_url: "",
      wallpaper_thumb: `https://images.example.com/previews/${thumbId}.img`, wallpaper_path: "",
      wallpaper_sha: "", thumb_path: "", thumb_sha: "", ...wall},
    "ownedAssets/asset": {status: "ready", canonicalPath: "walls/document-not-asset", incarnation: 1,
      incarnationNanos: 1_000_000, original, thumb},
    [`r2ObjectRegistry/${originalId}`]: {status: "active", ...original, uploadId: "imported"},
    [`r2ObjectRegistry/${thumbId}`]: {status: "active", ...thumb, uploadId: "imported"},
    "usersv2/user": {coins: 100, ...user},
    "usersv2/user/private/economy": {graceDownloadsUsed: 100, dailyFreeSaveDay: dayKey(Date.now()), ...privateData},
  });
}
const request = (data = {}, auth: unknown = {uid: "user", token: {}}) => ({
  auth, data: {assetId: "asset", action: "download", requestId: "request_123", ...data},
  rawRequest: {},
} as Parameters<typeof resolveOriginalAccess.run>[0]);

function setupPair(t: Parameters<typeof installFakeDb>[0], user = {}, privateData = {}) {
  const store = setup(t, {collections: ["nature"]}, user, privateData);
  store.set("walls/second", {...store.get("walls/document-not-asset"), id: "second"});
  store.set("ownedAssets/second", {...store.get("ownedAssets/asset"), canonicalPath: "walls/second"});
  return store;
}
const pairRequest = (data = {}) => request({assetId: undefined, action: undefined,
  assets: [{assetId: "asset", action: "set"}, {assetId: "second", action: "set"}], ...data});

test("pair quote shares remaining grace and acquire atomically charges once with replay", async (t) => {
  const store = setupPair(t, {}, {graceDownloadsUsed: DEFAULT_ECONOMY.award.graceDownloads - 1});
  const before = structuredClone([...store.entries()]);
  const quote = await resolveOriginalAccess.run(pairRequest({mode: "quote"}));
  assert.equal(quote.status, "quoted");
  assert.equal("requiredCoins" in quote && quote.requiredCoins, DEFAULT_ECONOMY.spend.wallpaperDownload);
  assert.deepEqual([...store.entries()], before);
  const result = await resolveOriginalAccess.run(pairRequest({maxCoins: DEFAULT_ECONOMY.spend.wallpaperDownload}));
  assert(result.status === "granted");
  assert.equal("grants" in result && result.grants.length, 2);
  assert.equal(result.chargedCoins, DEFAULT_ECONOMY.spend.wallpaperDownload);
  assert.equal(store.get("usersv2/user/private/economy")?.graceDownloadsUsed, DEFAULT_ECONOMY.award.graceDownloads);
  const after = structuredClone([...store.entries()]);
  const continuation = await resolveOriginalAccess.run(pairRequest({mode: "quote"}));
  assert.equal("requiredCoins" in continuation && continuation.requiredCoins, 0);
  const replay = await resolveOriginalAccess.run(pairRequest({maxCoins: 0}));
  assert.equal(replay.status, "granted");
  assert.deepEqual(structuredClone([...store.entries()]), after);
  await assert.rejects(() => resolveOriginalAccess.run(pairRequest({assets: [
    {assetId: "second", action: "set"}, {assetId: "asset", action: "set"},
  ]})), {code: "failed-precondition"});
});

test("one standard set or download a day is free after the welcome saves, and a replay stays free", async (t) => {
  const store = setup(t, {collections: ["nature"]}, {coins: 25}, {dailyFreeSaveDay: "2020-01-01", rev: 7});
  const quote = await resolveOriginalAccess.run(request({mode: "quote"}));
  assert.equal("requiredCoins" in quote && quote.requiredCoins, 0);
  assert.equal(store.get("usersv2/user/private/economy")?.dailyFreeSaveDay, "2020-01-01");
  for (let i = 0; i < 2; i++) {
    const free = await resolveOriginalAccess.run(request());
    assert(free.status === "granted");
    assert.equal(free.basis, "daily");
    assert.equal(free.chargedCoins, 0);
  }
  assert.equal(store.get("usersv2/user/private/economy")?.dailyFreeSaveDay, dayKey(Date.now()));
  assert.equal(store.get("usersv2/user/private/economy")?.graceDownloadsUsed, 100);
  assert.equal(store.get("usersv2/user/private/economy")?.rev, 8, "one bump for the grant, none for its replay");
  const paid = await resolveOriginalAccess.run(request({requestId: "request_456", action: "set"}));
  assert(paid.status === "granted");
  assert.equal(paid.chargedCoins, DEFAULT_ECONOMY.spend.wallpaperDownload);
  assert.equal(store.get("usersv2/user")?.coins, 15);
});

test("the daily free save never pays for a premium wall, Edit or Make it live, and the flag turns it off", async (t) => {
  const store = setup(t, {}, {}, {dailyFreeSaveDay: "2020-01-01"});
  const required = async (data = {}) => {
    const quote = await resolveOriginalAccess.run(request({mode: "quote", ...data}));
    return "requiredCoins" in quote ? quote.requiredCoins : -1;
  };
  assert.equal(await required(), DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
  store.set("walls/document-not-asset", {...store.get("walls/document-not-asset"), collections: ["nature"]});
  assert.equal(await required({action: "edit"}), DEFAULT_ECONOMY.spend.wallpaperDownload);
  assert.equal(await required({action: "live"}), DEFAULT_ECONOMY.spend.wallpaperDownload);
  assert.equal(await required(), 0);
  store.set("economyConfig/current", {flags: {dailyFreeSave: false}});
  resetEconomyCache();
  assert.equal(await required(), DEFAULT_ECONOMY.spend.wallpaperDownload);
});

test("a pair uses the last welcome save and today's save, then the next pair charges for both", async (t) => {
  const store = setupPair(t, {}, {graceDownloadsUsed: DEFAULT_ECONOMY.award.graceDownloads - 1, dailyFreeSaveDay: ""});
  const free = await resolveOriginalAccess.run(pairRequest({maxCoins: 0}));
  assert(free.status === "granted");
  assert.equal(free.basis, "mixed");
  assert.deepEqual(store.get("usersv2/user/private/economy"),
    {graceDownloadsUsed: DEFAULT_ECONOMY.award.graceDownloads, dailyFreeSaveDay: dayKey(Date.now()), rev: 1});
  const paid = await resolveOriginalAccess.run(pairRequest({requestId: "request_456"}));
  assert(paid.status === "granted");
  assert.equal(paid.chargedCoins, 2 * DEFAULT_ECONOMY.spend.wallpaperDownload);
});

test("a pair straddling UTC midnight uses one transaction clock and consumes only one daily free save", async (t) => {
  const beforeMidnight = Date.parse("2026-12-28T23:59:59.999Z");
  const afterMidnight = Date.parse("2026-12-29T00:00:00.001Z");
  let now = beforeMidnight;
  const store = setupPair(t, {coins: 50}, {graceDownloadsUsed: 100, dailyFreeSaveDay: "2026-12-27"});
  t.mock.method(Date, "now", () => now);
  t.mock.method(originalAccessDelivery, "sign", async () => {
    const originalId = (store.get("ownedAssets/asset")?.original as Record<string, unknown>).objectId as string;
    return {url: "https://private.test/signed", objectId: originalId, expiresAt: afterMidnight + 60_000};
  });
  // Advance the clock past UTC midnight after the first wall lookup inside the transaction.
  const dbRef = admin.firestore();
  const realRunTx = dbRef.runTransaction.bind(dbRef);
  t.mock.method(dbRef, "runTransaction", async (fn: (tx: admin.firestore.Transaction) => Promise<unknown>) =>
    realRunTx(async (tx) => {
      let wallReads = 0;
      const realGet = tx.get.bind(tx);
      t.mock.method(tx, "get", async (target: unknown) => {
        const res = await realGet(target as admin.firestore.DocumentReference);
        if (++wallReads === 2) now = afterMidnight;
        return res;
      });
      return fn(tx);
    }),
  );
  const result = await resolveOriginalAccess.run(pairRequest());
  assert(result.status === "granted");
  assert.equal(result.basis, "mixed");
  assert.equal(result.chargedCoins, DEFAULT_ECONOMY.spend.wallpaperDownload);
  assert.equal(store.get("usersv2/user/private/economy")?.dailyFreeSaveDay, "2026-12-28");
  assert.equal(store.get("usersv2/user")?.coins, 50 - DEFAULT_ECONOMY.spend.wallpaperDownload);
});

test("pair price_changed and insufficient_balance never consume the daily free save", async (t) => {
  const store = setupPair(t, {coins: 5}, {graceDownloadsUsed: 100, dailyFreeSaveDay: "2020-01-01"});
  const before = structuredClone([...store.entries()]);
  assert.equal((await resolveOriginalAccess.run(pairRequest({maxCoins: 0}))).status, "price_changed");
  assert.equal((await resolveOriginalAccess.run(pairRequest())).status, "insufficient_balance");
  assert.deepEqual([...store.entries()], before);
});

test("replaying a daily grant after UTC midnight returns the receipt without burning the new day's free save", async (t) => {
  const beforeMidnight = Date.parse("2026-12-28T23:59:00Z");
  const afterMidnight = Date.parse("2026-12-29T00:01:00Z");
  let now = beforeMidnight;
  const store = setup(t, {collections: ["nature"]}, {coins: 25}, {dailyFreeSaveDay: "2026-12-27"});
  const originalId = (store.get("ownedAssets/asset")?.original as Record<string, unknown>).objectId as string;
  t.mock.method(Date, "now", () => now);
  t.mock.method(originalAccessDelivery, "sign", async () =>
    ({url: "https://private.test/signed", objectId: originalId, expiresAt: now + 60_000}));
  const first = await resolveOriginalAccess.run(request());
  assert(first.status === "granted");
  assert.equal(first.basis, "daily");
  assert.equal(store.get("usersv2/user/private/economy")?.dailyFreeSaveDay, "2026-12-28");
  now = afterMidnight;
  const replay = await resolveOriginalAccess.run(request());
  assert(replay.status === "granted");
  assert.equal(replay.basis, "daily");
  assert.equal(replay.chargedCoins, 0);
  assert.equal(store.get("usersv2/user/private/economy")?.dailyFreeSaveDay, "2026-12-28");
  const nextDayFree = await resolveOriginalAccess.run(request({requestId: "request_next_day"}));
  assert(nextDayFree.status === "granted");
  assert.equal(nextDayFree.basis, "daily");
  assert.equal(store.get("usersv2/user/private/economy")?.dailyFreeSaveDay, "2026-12-29");
});

test("a creator-priced wall never uses the daily free save", async (t) => {
  const store = setup(t, {collections: ["nature"], creatorPrice: 20, creatorUid: "creator-1"}, {coins: 50},
    {dailyFreeSaveDay: "2020-01-01"});
  const locked = await resolveOriginalAccess.run(request());
  assert.equal(locked.status, "creator_locked");
  assert.equal(store.get("usersv2/user/private/economy")?.dailyFreeSaveDay, "2020-01-01");
});

test("pair insufficient balance, changed price, missing asset and second signer failure never mutate", async (t) => {
  const store = setupPair(t, {coins: DEFAULT_ECONOMY.spend.wallpaperDownload});
  const originalId = (store.get("ownedAssets/asset")?.original as Record<string, unknown>).objectId as string;
  const before = structuredClone([...store.entries()]);
  assert.equal((await resolveOriginalAccess.run(pairRequest())).status, "insufficient_balance");
  assert.equal((await resolveOriginalAccess.run(pairRequest({maxCoins: 0}))).status, "price_changed");
  assert.deepEqual([...store.entries()], before);
  t.mock.method(originalAccessDelivery, "sign", async (id: string) => {
    if (id === "second") throw new Error("sign failed");
    return {url: "https://private.test/signed", objectId: originalId, expiresAt: Date.now() + 60_000};
  });
  await assert.rejects(() => resolveOriginalAccess.run(pairRequest()));
  assert.deepEqual([...store.entries()], before);
  store.delete("ownedAssets/second");
  await assert.rejects(() => resolveOriginalAccess.run(pairRequest({mode: "quote"})), {code: "failed-precondition"});
});

test("pair validates shape and actions strictly", async (t) => {
  setupPair(t);
  for (const assets of [[], null, [{assetId: "asset", action: "download"}],
    [{assetId: "asset", action: "set"}, {assetId: "asset", action: "set"}],
    [{assetId: "asset", action: "set", price: 0}], [{assetId: "bad.id", action: "set"}]]) {
    await assert.rejects(() => resolveOriginalAccess.run(pairRequest({assets})), {code: "invalid-argument"});
  }
});

test("pair replay rechecks second object identity, classification, receipt expiry and entitlement", async (t) => {
  const store = setupPair(t, {premium: true});
  const result = await resolveOriginalAccess.run(pairRequest());
  assert(result.status === "granted");
  const path = `coinTransactions/${result.transactionId}`;
  const receipt = store.get(path)!;
  store.set(path, {...receipt, retryUntil: 1});
  await assert.rejects(() => resolveOriginalAccess.run(pairRequest()), {code: "failed-precondition"});
  store.set(path, receipt);
  store.set("usersv2/user", {coins: 100, premium: false});
  await assert.rejects(() => resolveOriginalAccess.run(pairRequest()), {code: "failed-precondition"});
  store.set("usersv2/user", {coins: 100, premium: true});
  const wall = store.get("walls/second")!;
  store.set("walls/second", {...wall, collections: ["premium"]});
  await assert.rejects(() => resolveOriginalAccess.run(pairRequest()), {code: "failed-precondition"});
  store.set("walls/second", {...wall, originalObjectId: "b".repeat(64)});
  await assert.rejects(() => resolveOriginalAccess.run(pairRequest()), {code: "failed-precondition"});
  assert.equal(store.get("usersv2/user")?.coins, 100);
});

test("original access charges server premium price once and binds request to asset, action and object identity", async (t) => {
  const store = setup(t);
  const first = await resolveOriginalAccess.run(request());
  assert(first.status === "granted");
  assert.equal(first.chargedCoins, DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
  const continuation = await resolveOriginalAccess.run(request({mode: "quote"}));
  assert.equal("requiredCoins" in continuation && continuation.requiredCoins, 0);
  const retry = await resolveOriginalAccess.run(request());
  assert(retry.status === "granted");
  assert.equal(retry.transactionId, first.transactionId);
  assert.equal(store.get("usersv2/user")?.coins, 100 - DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
  await assert.rejects(() => resolveOriginalAccess.run(request({action: "edit"})), {code: "failed-precondition"});
  store.set("walls/document-not-asset", {...store.get("walls/document-not-asset"), originalObjectId: "b".repeat(64)});
  await assert.rejects(() => resolveOriginalAccess.run(request()), {code: "failed-precondition"});
});

test("Remote Config reclassification invalidates earlier receipt retries", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: 1_000});
  const store = setup(t);
  let premiumCollections = "[\"premium\"]";
  t.mock.method(admin.remoteConfig(), "getTemplate", async () => ({parameters: {
    premiumCollections: {defaultValue: {value: premiumCollections}},
  }}));
  const first = await resolveOriginalAccess.run(request());
  assert(first.status === "granted");
  premiumCollections = "[]";
  t.mock.timers.setTime(61_000);
  await assert.rejects(() => resolveOriginalAccess.run(request()), {code: "failed-precondition"});
  assert.equal(store.get("usersv2/user")?.coins, 100 - DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
});

test("a nameless account gets a standard wall with its free saves, then with its own coins", async (t) => {
  const store = setup(t, {collections: ["nature"]}, {nameless: true, coins: 10}, {graceDownloadsUsed: 2});
  const phone = {uid: "user", token: {firebase: {sign_in_provider: "anonymous", identities: {}}}};
  const basis = async (requestId: string) => {
    const result = await resolveOriginalAccess.run(request({requestId}, phone));
    return result.status === "granted" ? [result.basis, result.chargedCoins] : result.status;
  };
  assert.deepEqual(await basis("request_001"), ["grace", 0]);
  assert.deepEqual(await basis("request_002"), ["coins", DEFAULT_ECONOMY.spend.wallpaperDownload]);
  assert.equal(store.get("usersv2/user")?.coins, 0);
});

test("original access refuses callers with no session and invalid inputs", async (t) => {
  setup(t);
  await assert.rejects(() => resolveOriginalAccess.run(request({}, null)), {code: "unauthenticated"});
  await assert.rejects(() => resolveOriginalAccess.run(request({action: "share"})), {code: "invalid-argument"});
});

for (const [name, user, privateData, basis] of [
  ["Pro", {premium: true}, {}, "pro"],
  ["active pass", {}, {passes: {premiumPassUntil: Date.now() + 600_000}}, "pass"],
  ["expired pass", {}, {passes: {premiumPassUntil: 1}}, "coins"],
] as const) {
  test(`original access uses ${name} server entitlement`, async (t) => {
    setup(t, {}, user, privateData);
    const result = await resolveOriginalAccess.run(request());
    assert(result.status === "granted");
    assert.equal(result.basis, basis);
    assert.equal(result.chargedCoins, basis === "coins" ? DEFAULT_ECONOMY.spend.premiumWallpaperDownload : 0);
  });
}

test("current collection membership and free-wall grace come from server", async (t) => {
  const store = setup(t, {collections: ["nature"]}, {}, {graceDownloadsUsed: 0});
  const result = await resolveOriginalAccess.run(request({price: 999, isPremium: true}));
  assert(result.status === "granted");
  assert.equal(result.basis, "grace");
  assert.equal(store.get("usersv2/user/private/economy")?.graceDownloadsUsed, 1);
});

test("edit and live cannot acquire a premium original at the cheaper filter price", async (t) => {
  setup(t);
  for (const action of ["edit", "live"]) {
    const result = await resolveOriginalAccess.run(request({action, requestId: `request_${action}`}));
    assert(result.status === "granted");
    assert.equal(result.chargedCoins, DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
  }
});

test("reclassification and pass expiry invalidate earlier receipt retries", async (t) => {
  const store = setup(t, {collections: ["nature"]});
  await resolveOriginalAccess.run(request());
  store.set("walls/document-not-asset", {...store.get("walls/document-not-asset"), collections: ["premium"]});
  await assert.rejects(() => resolveOriginalAccess.run(request()), {code: "failed-precondition"});
  store.set("usersv2/user/private/economy", {passes: {premiumPassUntil: Date.now() + 600_000}});
  await resolveOriginalAccess.run(request({requestId: "request_pass"}));
  store.set("usersv2/user/private/economy", {passes: {premiumPassUntil: 1}});
  await assert.rejects(() => resolveOriginalAccess.run(request({requestId: "request_pass"})), {code: "failed-precondition"});
});

test("Remote Config reclassification between quote and acquire uses current premium pricing", async (t) => {
  const store = setup(t, {collections: ["nature"]});
  const quote = await resolveOriginalAccess.run(request({mode: "quote"}));
  assert(quote.status === "quoted");
  assert.equal(quote.requiredCoins, DEFAULT_ECONOMY.spend.wallpaperDownload);
  const before = structuredClone([...store.entries()]);
  t.mock.method(admin.remoteConfig(), "getTemplate", async () => ({parameters: {
    premiumCollections: {defaultValue: {value: "[\"premium\",\"nature\"]"}},
  }}));
  resetClassificationCache(); // Past the one-minute cache.
  const result = await resolveOriginalAccess.run(request({maxCoins: quote.requiredCoins}));
  assert.equal(result.status, "price_changed");
  assert.equal("requiredCoins" in result && result.requiredCoins, DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
  assert.deepEqual([...store.entries()], before);
});

test("the callable uses cached pricing before the TTL and refreshes at the actual expiry boundary", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: 1_000});
  const store = setup(t, {collections: ["nature"]});
  let premiumCollections = "[\"premium\"]";
  t.mock.method(admin.remoteConfig(), "getTemplate", async () => ({parameters: {
    premiumCollections: {defaultValue: {value: premiumCollections}},
  }}));
  const first = await resolveOriginalAccess.run(request({mode: "quote"}));
  assert(first.status === "quoted");
  assert.equal(first.requiredCoins, DEFAULT_ECONOMY.spend.wallpaperDownload);
  premiumCollections = "[\"premium\",\"nature\"]";
  t.mock.timers.setTime(60_999);
  const beforeExpiry = await resolveOriginalAccess.run(request({mode: "quote"}));
  assert(beforeExpiry.status === "quoted");
  assert.equal(beforeExpiry.requiredCoins, DEFAULT_ECONOMY.spend.wallpaperDownload);
  t.mock.timers.setTime(61_000);
  const afterExpiry = await resolveOriginalAccess.run(request({mode: "quote"}));
  assert(afterExpiry.status === "quoted");
  assert.equal(afterExpiry.requiredCoins, DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
  const beforeAcquire = structuredClone([...store.entries()]);
  const acquire = await resolveOriginalAccess.run(request({maxCoins: DEFAULT_ECONOMY.spend.wallpaperDownload}));
  assert.equal(acquire.status, "price_changed");
  assert.deepEqual([...store.entries()], beforeAcquire);
});

test("Remote Config failure after a successful quote still fails acquisition closed", async (t) => {
  const store = setup(t);
  await resolveOriginalAccess.run(request({mode: "quote"}));
  const before = structuredClone([...store.entries()]);
  t.mock.method(admin.remoteConfig(), "getTemplate", async () => {
    throw new Error("offline after quote");
  });
  resetClassificationCache(); // Past the one-minute cache.
  await assert.rejects(() => resolveOriginalAccess.run(request()), {code: "unavailable"});
  assert.deepEqual([...store.entries()], before);
});

test("insufficient balance leaves no receipt or charge", async (t) => {
  const store = setup(t, {}, {coins: 0});
  const result = await resolveOriginalAccess.run(request());
  assert.equal(result.status, "insufficient_balance");
  assert.equal([...store.keys()].some((key) => key.startsWith("coinTransactions/")), false);
});

test("signer failure is safe to retry without a second debit", async (t) => {
  const store = setup(t);
  const signer = t.mock.method(originalAccessDelivery, "sign", async () => {
    throw new Error("missing signer");
  });
  await assert.rejects(() => resolveOriginalAccess.run(request()));
  assert.equal(store.get("usersv2/user")?.coins, 100);
  signer.mock.restore();
  const result = await resolveOriginalAccess.run(request());
  assert.equal(result.status, "granted");
});

for (const wall of [{is_streak_exclusive: true}, {dropWeek: "2026-W40"}, {review: false},
  {originalProtected: false}]) {
  test(`original access fails closed for ${JSON.stringify(wall)}`, async (t) => {
    const store = setup(t, wall, {premium: true});
    await assert.rejects(() => resolveOriginalAccess.run(request()));
    assert.equal(store.get("usersv2/user")?.coins, 100);
  });
}

test("revoked/refunded receipts cannot authorize and issued originals cannot be refunded", async (t) => {
  const store = setup(t);
  const first = await resolveOriginalAccess.run(request());
  assert(first.status === "granted");
  const path = `coinTransactions/${first.transactionId}`;
  const receipt = store.get(path)!;
  assert.throws(() => refundableDelta({...receipt, action: "wallpaperDownload"}, "user", Date.now()),
    {code: "failed-precondition"});
  for (const status of ["refunded", "revoked"]) {
    store.set(path, {...receipt, status});
    await assert.rejects(() => resolveOriginalAccess.run(request()), {code: "failed-precondition"});
  }
});

test("classification failure and duplicate canonical IDs fail closed", async (t) => {
  const store = setup(t);
  store.set("walls/duplicate", {...store.get("walls/document-not-asset")});
  await assert.rejects(() => resolveOriginalAccess.run(request()), {code: "failed-precondition"});
  t.mock.method(admin.remoteConfig(), "getTemplate", async () => {
    throw new Error("offline");
  });
  resetClassificationCache(); // Past the one-minute cache.
  await assert.rejects(() => resolveOriginalAccess.run(request()), {code: "unavailable"});
});

test("the premium list is fetched once a minute and a failed fetch is not cached", async (t) => {
  resetClassificationCache();
  let offline = true;
  const getTemplate = t.mock.method(admin.remoteConfig(), "getTemplate", async () => {
    if (offline) throw new Error("offline");
    return {parameters: {premiumCollections: {defaultValue: {value: "[\"premium\"]"}}}};
  });
  await assert.rejects(() => classification(1_000), {code: "unavailable"});
  offline = false;
  assert.deepEqual(await Promise.all([classification(2_000), classification(2_000)]), [["premium"], ["premium"]]);
  assert.deepEqual(await classification(61_999), ["premium"]);
  assert.equal(getTemplate.mock.callCount(), 2);
  assert.deepEqual(await classification(62_000), ["premium"]);
  assert.equal(getTemplate.mock.callCount(), 3);
});

test("a malformed classification is not cached and the next call retries", async (t) => {
  resetClassificationCache();
  let fetches = 0;
  const getTemplate = t.mock.method(admin.remoteConfig(), "getTemplate", async () => ({parameters: {
    premiumCollections: {defaultValue: {value: ++fetches === 1 ? "[\"premium\"" : "[\"premium\"]"}},
  }}));
  await assert.rejects(() => classification(1_000), {code: "unavailable"});
  assert.deepEqual(await classification(1_001), ["premium"]);
  assert.equal(getTemplate.mock.callCount(), 2);
});

test("an empty premium list is cached as an explicit no-premium classification", async (t) => {
  resetClassificationCache();
  const getTemplate = t.mock.method(admin.remoteConfig(), "getTemplate", async () => ({parameters: {
    premiumCollections: {defaultValue: {value: "[]"}},
  }}));
  assert.deepEqual(await classification(1_000), []);
  assert.deepEqual(await classification(2_000), []);
  assert.equal(getTemplate.mock.callCount(), 1);
});

test("an expired pending fetch cannot evict a newer classification", async (t) => {
  resetClassificationCache();
  let rejectOld!: (reason: Error) => void;
  let resolveNew!: (value: {parameters: {premiumCollections: {defaultValue: {value: string}}}}) => void;
  const oldFetch = new Promise<never>((_, reject) => rejectOld = reject);
  const newFetch = new Promise<{parameters: {premiumCollections: {defaultValue: {value: string}}}}>((resolve) =>
    resolveNew = resolve);
  let calls = 0;
  const getTemplate = t.mock.method(admin.remoteConfig(), "getTemplate", () => ++calls === 1 ? oldFetch : newFetch);
  const old = classification(1_000);
  const fresh = classification(61_000);
  resolveNew({parameters: {premiumCollections: {defaultValue: {value: "[\"new\"]"}}}});
  assert.deepEqual(await fresh, ["new"]);
  rejectOld(new Error("older request failed"));
  await assert.rejects(old, {code: "unavailable"});
  assert.deepEqual(await classification(61_001), ["new"]);
  assert.equal(getTemplate.mock.callCount(), 2);
});

test("a failed refresh after cached success is not reused and the next call retries", async (t) => {
  resetClassificationCache();
  let fetches = 0;
  const getTemplate = t.mock.method(admin.remoteConfig(), "getTemplate", async () => {
    fetches++;
    if (fetches === 2) throw new Error("offline during refresh");
    return {parameters: {premiumCollections: {defaultValue: {value: fetches === 1 ? "[\"old\"]" : "[\"new\"]"}}}};
  });
  assert.deepEqual(await classification(1_000), ["old"]);
  await assert.rejects(() => classification(61_000), {code: "unavailable"});
  assert.deepEqual(await classification(61_001), ["new"]);
  assert.equal(getTemplate.mock.callCount(), 3);
});

test("quotes expose only current server price and never sign or mutate state", async (t) => {
  const store = setup(t);
  const before = structuredClone([...store.entries()]);
  const signer = t.mock.method(originalAccessDelivery, "sign", async () => {
    throw new Error("must not sign");
  });
  const result = await resolveOriginalAccess.run(request({mode: "quote", price: 0, isPremium: false}));
  assert.deepEqual(result, {status: "quoted", assetId: "asset", action: "download", objectId: OBJECT_ID,
    requiredCoins: DEFAULT_ECONOMY.spend.premiumWallpaperDownload, currentBalance: 100, basis: "coins"});
  assert.equal(signer.mock.callCount(), 0);
  assert.deepEqual([...store.entries()], before);
});

for (const [name, wall, user, privateData, basis, cost] of [
  ["Pro", {}, {premium: true}, {}, "pro", 0],
  ["pass", {}, {}, {passes: {premiumPassUntil: Date.now() + 600_000}}, "pass", 0],
  ["grace", {collections: ["nature"]}, {}, {graceDownloadsUsed: 0}, "grace", 0],
  ["free collection", {collections: ["nature"]}, {}, {}, "coins", DEFAULT_ECONOMY.spend.wallpaperDownload],
] as const) {
  test(`quote uses current ${name} server price`, async (t) => {
    setup(t, wall, user, privateData);
    const result = await resolveOriginalAccess.run(request({mode: "quote"}));
    assert.equal(result.status, "quoted");
    assert.equal("requiredCoins" in result && result.requiredCoins, cost);
    assert.equal("basis" in result && result.basis, basis);
  });
}

test("acquire enforces consent ceiling without allowing client pricing or changing receipt replay", async (t) => {
  const store = setup(t);
  const before = structuredClone([...store.entries()]);
  const denied = await resolveOriginalAccess.run(request({mode: "acquire", maxCoins: 0, price: 0}));
  assert.deepEqual(denied, {status: "price_changed",
    requiredCoins: DEFAULT_ECONOMY.spend.premiumWallpaperDownload, currentBalance: 100});
  assert.deepEqual([...store.entries()], before);
  const first = await resolveOriginalAccess.run(request({maxCoins: 100, price: 0}));
  assert(first.status === "granted");
  assert.equal(first.chargedCoins, DEFAULT_ECONOMY.spend.premiumWallpaperDownload);
  const replay = await resolveOriginalAccess.run(request({maxCoins: 0}));
  assert(replay.status === "granted");
  assert.equal(replay.transactionId, first.transactionId);
  assert.equal(store.get("usersv2/user")?.coins, 100 - first.chargedCoins);
});

test("quote/acquire inputs reject invalid mode and consent ceilings", async (t) => {
  setup(t);
  for (const data of [{mode: "peek"}, {mode: null}, {maxCoins: -1}, {maxCoins: 1.5},
    {maxCoins: "0"}, {maxCoins: null}, {maxCoins: Number.MAX_SAFE_INTEGER + 1}, {assetId: "bad.id"},
    {assetId: "a".repeat(201)}]) {
    await assert.rejects(() => resolveOriginalAccess.run(request(data)), {code: "invalid-argument"});
  }
});

test("quotes and acquire reject stale or substituted manifest bindings", async (t) => {
  const store = setup(t);
  const manifest = store.get("ownedAssets/asset")!;
  for (const patch of [{status: "deleted"}, {canonicalPath: "walls/other"}, {incarnation: 2}, {incarnationNanos: 2},
    {original: {objectId: OBJECT_ID, path: "", sha: "original-sha"}},
    {original: {objectId: OBJECT_ID, path: "original/path", sha: ""}},
    {thumb: {path: "", sha: "thumb-sha"}}, {thumb: {path: "thumb/path", sha: ""}}]) {
    store.set("ownedAssets/asset", {...manifest, ...patch});
    for (const mode of ["quote", "acquire"]) {
      await assert.rejects(() => resolveOriginalAccess.run(request({mode})), {code: "failed-precondition"});
    }
  }
  assert.equal(store.get("usersv2/user")?.coins, 100);
});

for (const field of ["wallpaper_path", "wallpaper_sha", "thumb_path", "thumb_sha"] as const) {
  test(`quotes and acquire reject unredacted or missing public ${field}`, async (t) => {
    const store = setup(t);
    const wall = store.get("walls/document-not-asset")!;
    const privateValue = {
      wallpaper_path: "original/path", wallpaper_sha: "original-sha", thumb_path: "thumb/path", thumb_sha: "thumb-sha",
    }[field];
    for (const value of [privateValue, undefined]) {
      const updated = {...wall, [field]: value};
      if (value === undefined) delete updated[field];
      store.set("walls/document-not-asset", updated);
      const before = structuredClone([...store.entries()]);
      for (const mode of ["quote", "acquire"]) {
        await assert.rejects(() => resolveOriginalAccess.run(request({mode})), {code: "failed-precondition"});
      }
      assert.deepEqual([...store.entries()], before);
    }
  });
}

test("quote is not an entitlement and acquisition rechecks changed price and grace", async (t) => {
  const store = setup(t, {collections: ["nature"]}, {}, {graceDownloadsUsed: 0});
  const quote = await resolveOriginalAccess.run(request({mode: "quote"}));
  assert(quote.status === "quoted");
  assert.equal(quote.requiredCoins, 0);
  store.set("walls/document-not-asset", {...store.get("walls/document-not-asset"), collections: ["premium"]});
  const denied = await resolveOriginalAccess.run(request({maxCoins: quote.requiredCoins}));
  assert.equal(denied.status, "price_changed");
  assert.equal(store.get("usersv2/user")?.coins, 100);
  assert.equal(store.get("usersv2/user/private/economy")?.graceDownloadsUsed, 0);
  assert.equal([...store.keys()].some((key) => key.startsWith("coinTransactions/")), false);
});

test("classification, economy and signing start together and classification failure charges nothing", async (t) => {
  for (const signOutcome of ["slow", "reject"] as const) {
    await t.test(signOutcome, async (subtest) => {
      const store = setup(subtest);
      const events: string[] = [];
      let releaseClassification!: () => void;
      let releaseSign!: () => void;
      const classificationGate = new Promise<void>((resolve) => {
        releaseClassification = resolve;
      });
      const signGate = new Promise<void>((resolve) => {
        releaseSign = resolve;
      });
      subtest.mock.method(admin.remoteConfig(), "getTemplate", async () => {
        events.push("classification_start");
        await classificationGate;
        throw new Error("classification offline");
      });
      subtest.mock.method(originalAccessDelivery, "sign", async () => {
        events.push("sign_start");
        releaseClassification();
        await signGate;
        if (signOutcome === "reject") throw new Error("sign offline");
        return {url: "https://private.test/signed", objectId: OBJECT_ID, expiresAt: Date.now() + 60_000};
      });
      const pending = resolveOriginalAccess.run(request());
      await new Promise((resolve) => setImmediate(resolve));
      assert.deepEqual(events.sort(), ["classification_start", "sign_start"]);
      releaseSign();
      await assert.rejects(() => pending, {
        code: "unavailable",
        message: "Original access classification is unavailable.",
      });
      assert.equal(store.get("usersv2/user")?.coins, 100);
      assert.equal(store.get("usersv2/user/private/economy")?.graceDownloadsUsed, 100);
      assert.equal([...store.keys()].some((key) => key.startsWith("coinTransactions/")), false);
    });
  }
});
