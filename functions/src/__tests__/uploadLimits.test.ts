import assert from "node:assert/strict";
import test, {type TestContext} from "node:test";
import * as admin from "firebase-admin";
import {creatorWallIo} from "../creatorWalls";
import {getUploadLimits} from "../uploadLimits";
import {digest} from "../wallEditingCommon";
import {type Doc, installFakeDb} from "./fakeDb";

const DAY = 86_400_000;
// A Wednesday. The server week starts on Monday 2026-12-21, UTC.
const NOW = Date.UTC(2026, 11, 23, 12);

function setup(
  t: TestContext,
  docs: Record<string, Doc>,
  account = {createdMs: NOW - 8 * DAY, verified: true},
) {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  t.mock.method(creatorWallIo, "account", async () => account);
  return installFakeDb(t, {"usersv2/maker": {}, "usersv2/stranger": {}, ...docs});
}
const read = (data?: Doc, uid = "maker", token: Doc = {}) => getUploadLimits.run({auth: {uid, token}, data} as never);

test("the weekly count comes from the server week and an older week counts as zero", async (t) => {
  const store = setup(t, {"githubUploadStats/maker": {week: "2026-12-21", weekCount: 2}});
  assert.deepEqual(await read(), {weeklyUsed: 2, resubmissionsUsed: null, canSell: null});
  store.set("githubUploadStats/maker", {week: "2026-12-14", weekCount: 3});
  assert.equal((await read({})).weeklyUsed, 0);
});

test("resubmissions are counted per original, also from a rejected resubmission of it", async (t) => {
  setup(t, {
    "rejectedWalls/first": {creatorUid: "maker"},
    "rejectedWalls/second": {creatorUid: "maker"},
    "rejectedWalls/never": {creatorUid: "maker"},
    [`wallResubmissionRoots/${digest("first")}`]: {ownerUid: "maker", count: 2},
    "wallResubmissions/second": {ownerUid: "maker", rootKey: digest("first")},
  });
  assert.equal((await read({rejectedDocId: "first"})).resubmissionsUsed, 2);
  assert.equal((await read({rejectedDocId: "second"})).resubmissionsUsed, 2);
  assert.equal((await read({rejectedDocId: "never"})).resubmissionsUsed, 0);
  assert.equal((await read({rejectedDocId: "missing"})).resubmissionsUsed, null);
});

test("another account learns nothing about a wall's resubmissions, even when none happened yet", async (t) => {
  setup(t, {
    "rejectedWalls/first": {creatorUid: "maker"},
    "rejectedWalls/second": {creatorUid: "maker"},
    "rejectedWalls/never": {creatorUid: "maker"},
    [`wallResubmissionRoots/${digest("first")}`]: {ownerUid: "maker", count: 2},
    "wallResubmissions/second": {ownerUid: "maker", rootKey: digest("first")},
  });
  assert.equal((await read({rejectedDocId: "first"}, "stranger")).resubmissionsUsed, null);
  assert.equal((await read({rejectedDocId: "second"}, "stranger")).resubmissionsUsed, null);
  assert.equal((await read({rejectedDocId: "never"}, "stranger")).resubmissionsUsed, null);
});

test("a legacy wall belongs to its mapped owner, not to a later account with the same email", async (t) => {
  t.mock.method(admin.auth(), "getUserByEmail", async () => ({uid: "stranger", emailVerified: true} as admin.auth.UserRecord));
  const store = setup(t, {
    "rejectedWalls/legacy": {email: "maker@example.com"},
    "legacyCreatorUids/maker@example.com": {uid: "maker"},
  });
  const token = {email: "maker@example.com", email_verified: true};
  assert.equal((await read({rejectedDocId: "legacy"}, "maker", token)).resubmissionsUsed, 0);
  assert.equal((await read({rejectedDocId: "legacy"}, "stranger", token)).resubmissionsUsed, null);
  store.delete("legacyCreatorUids/maker@example.com");
  assert.equal((await read({rejectedDocId: "legacy"}, "stranger", token)).resubmissionsUsed, 0);
});

const APPROVED = {creatorUid: "maker", review: true, wallpaper_provider: "Prism"};
for (const [label, wall, account, expected] of [
  ["a verified, 8 day old account with an approved wall", APPROVED, undefined, true],
  ["no approved wall", {...APPROVED, review: false}, undefined, false],
  ["an unverified email", APPROVED, {createdMs: NOW - 8 * DAY, verified: false}, false],
  ["an account under 7 days old", APPROVED, {createdMs: NOW - 6 * DAY, verified: true}, false],
] as const) {
  test(`canSell is ${expected} for ${label}`, async (t) => {
    setup(t, {"walls/w1": wall}, account);
    assert.equal((await read({seller: true})).canSell, expected);
  });
}

test("a guest and a malformed wall id are refused", async (t) => {
  const observed = {reads: 0, writes: 0, outsideReads: 0};
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  installFakeDb(t, {}, observed);
  await assert.rejects(async () => getUploadLimits.run({data: {}} as never), {code: "unauthenticated"});
  await assert.rejects(async () => read({rejectedDocId: "a/b", seller: true}), {code: "invalid-argument"});
  assert.equal(observed.outsideReads, 0);
});
