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
  installFakeDb(t, {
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
  assert.deepEqual(writes, ["live"]);
});
