import assert from "node:assert/strict";
import test from "node:test";

import {db} from "../common";
import {backfillUsernameLower} from "../scripts/backfillUsernameLower";
import {usernameLowerOf} from "../usernameLower";
import {installFakeDb} from "./fakeDb";

test("usernameLower is the trimmed, lowercased username", () => {
  assert.equal(usernameLowerOf(" KevinDoran "), "kevindoran");
  assert.equal(usernameLowerOf(undefined), "");
  assert.equal(usernameLowerOf(42), "");
});

test("the usernameLower backfill skips deleted account tombstones", async (t) => {
  const store = installFakeDb(t, {
    "usersv2/live": {username: "KevinDoran"},
    "usersv2/done": {username: "amy", usernameLower: "amy"},
    // deleteAccount overwrites the doc without a username.
    "usersv2/gone": {name: "Deleted Account", deleted: true},
  });
  const writes: string[] = [];
  t.mock.method(db, "bulkWriter", () => ({
    update: (ref: {id: string}) => writes.push(ref.id),
    close: async () => undefined,
  }));

  const counts = await backfillUsernameLower(db, true, () => undefined);

  assert.deepEqual(counts, {scanned: 3, changed: 1});
  assert.equal(store.get("usersv2/live")?.usernameLower, "kevindoran");
  assert.equal(store.get("usersv2/gone")?.usernameLower, undefined);
  assert.equal((await backfillUsernameLower(db, true, () => undefined)).changed, 0);
});

test("a rename or tombstone written after the scan wins; a failed write is retryable", async (t) => {
  const store = installFakeDb(t, {
    "usersv2/a": {username: "First"}, "usersv2/b": {username: "Second"}, "usersv2/c": {username: "Third"},
  });
  const race = () => {
    store.set("usersv2/a", {deleted: true});
    store.set("usersv2/b", {username: "New", usernameLower: "new"});
  };
  t.mock.method(db, "bulkWriter", () => ({
    update: (ref: {path: string}, data: object) => {
      race();
      store.set(ref.path, {...store.get(ref.path), ...data});
    },
    close: async () => undefined,
  }));
  const transaction = db.runTransaction.bind(db);
  let attempt = 0;
  t.mock.method(db, "runTransaction", (callback: Parameters<typeof db.runTransaction>[0]) => {
    if (++attempt === 1) race();
    if (attempt === 3) throw new Error("injected failure");
    return transaction(callback);
  });
  await assert.rejects(backfillUsernameLower(db, true, () => undefined));
  assert.deepEqual(store.get("usersv2/a"), {deleted: true});
  assert.deepEqual(store.get("usersv2/b"), {username: "New", usernameLower: "new"});
  assert.equal((await backfillUsernameLower(db, true, () => undefined)).changed, 1);
  assert.equal(store.get("usersv2/c")?.usernameLower, "third");
});
