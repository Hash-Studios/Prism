import assert from "node:assert/strict";
import * as admin from "firebase-admin";
import test, {type TestContext} from "node:test";
import sharp from "sharp";
import {
  holdSetup, MAX_WAITING_SETUPS, parseSubmitInput, partSlug, removeHomeSetupsForAccount, reviewHomeSetup, setHomeSetupSaved,
  setupFacets, setupObjects, SETUP_UPLOAD_LEASE_MS, submitHomeSetup, syncSetupAuthor, withdrawHomeSetup,
} from "../homeSetups";
import {R2Storage} from "../r2Storage";
import {type Doc, installFakeDb} from "./fakeDb";

type Row = Record<string, any>;
const maker = {uid: "maker", token: {email: "maker@example.com", email_verified: true}};
const fan = {uid: "fan", token: {email: "fan@example.com", email_verified: true}};
const moderator = {uid: "moderator", token: {admin: true}};
type Auth = typeof maker | typeof fan | typeof moderator;

const shot = async (width = 1179, height = 2556, background = "#663399") =>
  (await sharp({create: {width, height, channels: 3, background}}).png().toBuffer()).toString("base64");

const parts = {
  platform: "android", name: "Night Harvest", note: "One page only.", styles: ["dark", "widgets"],
  wallpaper: {kind: "prism", wallId: "WALL1"}, launcher: "Nova Launcher", icons: {name: "Arcticons", builtIn: false},
  widgets: [{name: "KWGT", builtIn: false}, {name: "Clock", builtIn: true}],
};

function setup(t: TestContext, docs: Record<string, Doc> = {}, failPutAt = 0) {
  const env = {...process.env};
  t.after(() => {
    process.env = env;
  });
  Object.assign(process.env, {R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access", R2_SECRET_ACCESS_KEY: "secret",
    R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview", R2_PREVIEW_BASE_URL: "https://images.example.com"});
  const store = installFakeDb(t, {
    "usersv2/maker": {email: "maker@example.com", name: "Mira"},
    "usersv2/fan": {email: "fan@example.com", name: "Fan"},
    "profiles/maker": {name: "Mira Sol", profilePhoto: "https://img.example.com/mira.jpg"},
    "walls/w1": {id: "WALL1", review: true, title: "Dunes", by: "Noor", wallpaper_thumb: "https://img.example.com/dunes.jpg"},
    "walls/w2": {id: "WALL2", review: false, title: "Hidden"},
    ...docs,
  }) as Map<string, Row>;
  const objects = new Set<string>();
  let puts = 0;
  t.mock.method(R2Storage.prototype, "put", async (_kind: string, object: string) => {
    if (++puts === failPutAt) throw new Error("R2 PUT failed (500)");
    objects.add(object);
    return true;
  });
  t.mock.method(R2Storage.prototype, "head", async () => null);
  t.mock.method(R2Storage.prototype, "delete", async (_kind: string, object: string) => {
    objects.delete(object);
  });
  t.mock.method(admin.messaging(), "send", async () => "message-id");
  return {store, objects};
}

const submit = async (data: Row = {}, auth: Auth = maker) => (await submitHomeSetup.run({auth,
  data: {...parts, ...("setupId" in data ? {} : {homeBase64: await shot()}), ...data}} as never)) as {setupId: string};
const review = (data: Row, auth: Auth = moderator) => reviewHomeSetup.run({auth, data} as never);
const save = (setupId: string, saved: boolean, auth: Auth = fan) =>
  setHomeSetupSaved.run({auth, data: {setupId, saved}} as never) as Promise<{saved: boolean; saveCount: number}>;
const withdraw = (setupId: string, auth: Auth = maker) => withdrawHomeSetup.run({auth, data: {setupId}} as never);
const refused = (code: string, message: string) => (error: unknown) => {
  assert.deepEqual([(error as {code?: string}).code, (error as Error).message], [code, message]);
  return true;
};
const inbox = (store: Map<string, Row>) => [...store.entries()].filter(([path]) => path.startsWith("notifications/"))
  .map(([, doc]) => doc);
const setupIds = (store: Map<string, Row>) => [...store.keys()].filter((path) => path.startsWith("homeSetups/"));

test("a submitted setup waits for review with the wall's own details and the caller's profile", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit({lockBase64: await shot(1179, 2556, "#0066cc")});
  const doc = store.get(`homeSetups/${setupId}`)!;
  assert.equal(doc.state, "pending");
  assert.deepEqual([doc.creatorUid, doc.creatorName, doc.creatorPhoto], ["maker", "Mira Sol", "https://img.example.com/mira.jpg"]);
  assert.deepEqual(doc.wallpaper, {kind: "prism", wallId: "WALL1", title: "Dunes", by: "Noor",
    thumb: "https://img.example.com/dunes.jpg"});
  assert.deepEqual([doc.home.full.width, doc.home.thumb.width], [1080, 540]);
  assert.deepEqual(doc.colors, ["purple"]);
  assert.equal(doc.pendingObjects, undefined);
  assert.equal(objects.size, 4);
  assert.deepEqual(setupObjects(doc).sort(), [...objects].sort());
  assert.ok(doc.home.full.url.startsWith("https://images.example.com/previews/setup-"));
});

test("facets answer a style, an app, a colour, a wall and a word, for all phones and for one", () => {
  const facets = setupFacets({platform: "ios", styles: ["dark"], launcher: "", icons: {name: "Tinted", builtIn: true},
    widgets: [{name: "Widgetsmith", builtIn: false}], colors: ["blue"], name: "Quiet Gate", creatorName: "Kenji R",
    wallpaper: {kind: "prism", wallId: "WALL1", title: "", by: "", thumb: ""}});
  for (const facet of ["platform:ios", "style:dark", "ios/style:dark", "icons:tinted", "app:widgetsmith", "color:blue",
    "wall:WALL1", "word:gate", "ios/word:kenji"]) assert.ok(facets.includes(facet), facet);
  assert.equal(facets.some((facet) => facet.startsWith("app:tinted") || facet === "ios/platform:ios"), false);
  assert.equal(partSlug("Nova  Launcher 8"), "nova-launcher-8");
});

test("bad input is refused before anything is stored", async (t) => {
  const {store, objects} = setup(t);
  const image = await shot();
  const cases: Array<[Row, string]> = [
    [{platform: "windows"}, "setup-platform-invalid"],
    [{name: "   "}, "setup-name-required"],
    [{name: "nude home"}, "text-rejected"],
    [{styles: []}, "setup-styles-invalid"],
    [{styles: ["dark", "soft", "minimal"]}, "setup-styles-invalid"],
    [{styles: ["dark", "dark"]}, "setup-styles-invalid"],
    [{platform: "ios"}, "setup-part-invalid"],
    [{widgets: Array(7).fill({name: "Clock", builtIn: true})}, "setup-part-invalid"],
    [{widgets: [{name: "Clock", builtIn: true, url: "https://evil.example"}]}, "Invalid fields."],
    [{wallpaper: {kind: "link", url: "https://evil.example"}}, "setup-wallpaper-invalid"],
    [{saveCount: 900}, "Invalid fields."],
    [{homeBase64: Buffer.from("not an image, just some words in a row").toString("base64")}, "setup-image-invalid"],
  ];
  for (const [data, message] of cases) {
    await assert.rejects(submit({homeBase64: image, ...data}), (error: Error) => {
      assert.equal(error.message, message, JSON.stringify(data).slice(0, 80));
      return true;
    });
  }
  assert.throws(() => parseSubmitInput(parts), refused("invalid-argument", "setup-image-required"));
  assert.deepEqual([setupIds(store).length, objects.size], [0, 0]);
});

test("only a phone screenshot in portrait passes", async (t) => {
  const {store} = setup(t);
  await assert.rejects(submit({homeBase64: await shot(2556, 1179)}), refused("invalid-argument", "setup-image-not-phone"));
  await assert.rejects(submit({homeBase64: await shot(1536, 2048)}), refused("invalid-argument", "setup-image-not-phone"));
  await assert.rejects(submit({homeBase64: await shot(360, 780)}), refused("invalid-argument", "setup-image-too-small"));
  assert.equal(setupIds(store).length, 0);
});

test("a wallpaper that is not public cannot be named", async (t) => {
  const {store} = setup(t);
  await assert.rejects(submit({wallpaper: {kind: "prism", wallId: "WALL2"}}), refused("not-found", "setup-wallpaper-missing"));
  await submit({wallpaper: {kind: "other", label: "My own photo"}});
  assert.equal(setupIds(store).length, 1);
});

test("a failed upload leaves no doc and no file", async (t) => {
  const {store, objects} = setup(t, {}, 2);
  await assert.rejects(submit(), refused("unavailable", "setup-store-failed"));
  assert.deepEqual([setupIds(store).length, objects.size], [0, 0]);
});

test("a creator has a limit of waiting setups, and a crashed upload does not count and is cleaned", async (t) => {
  const row = (state: string, extra: Row = {}) => ({creatorUid: "maker", state, ...extra});
  const object = `previews/setup-${"b".repeat(64)}.jpg`;
  const {store, objects} = setup(t, {
    ...Object.fromEntries(Array.from({length: MAX_WAITING_SETUPS - 1}, (_, i) => [`homeSetups/p${i}`, row("pending")])),
    "homeSetups/crashed": row("uploading", {pendingObjects: [object],
      leaseUntil: admin.firestore.Timestamp.fromMillis(Date.now() - SETUP_UPLOAD_LEASE_MS)}),
  });
  objects.add(object);
  await submit();
  assert.equal(store.has("homeSetups/crashed"), false);
  assert.equal(objects.has(object), false);
  await assert.rejects(submit(), refused("resource-exhausted", "setup-too-many-waiting"));
});

test("only an admin decides, and approval publishes once", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  await assert.rejects(review({setupId, decision: "approve"}, maker), refused("permission-denied", "Only admins can review setups."));
  await review({setupId, decision: "approve"});
  await review({setupId, decision: "approve"});
  const doc = store.get(`homeSetups/${setupId}`)!;
  assert.equal(doc.state, "approved");
  assert.ok(doc.approvedAt);
  assert.equal(inbox(store).length, 1);
  await assert.rejects(review({setupId: "gone", decision: "approve"}), refused("failed-precondition", "setup-not-pending"));
  await assert.rejects(review({setupId, decision: "reject", reason: ""}), refused("invalid-argument", "A reason is required."));
});

test("a rejected setup can be fixed without sending the screenshots again", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit({lockBase64: await shot(1179, 2556, "#0066cc")});
  await assert.rejects(submit({setupId}), refused("failed-precondition", "setup-not-editable"));
  await review({setupId, decision: "reject", reason: "Name your icon pack."});
  assert.equal(store.get(`homeSetups/${setupId}`)?.reason, "Name your icon pack.");
  await assert.rejects(submit({setupId}, fan), refused("not-found", "setup-missing"));
  const before = store.get(`homeSetups/${setupId}`)!.home;
  await submit({setupId, name: "Night Harvest 2"});
  const kept = store.get(`homeSetups/${setupId}`)!;
  assert.deepEqual([kept.state, kept.name, kept.reason, kept.colors], ["pending", "Night Harvest 2", undefined, ["purple"]]);
  assert.deepEqual(kept.home, before);
  assert.equal(objects.size, 4);

  await review({setupId, decision: "reject", reason: "Hide your messages."});
  await submit({setupId, homeBase64: await shot(1179, 2556, "#669900"), lockBase64: null});
  const replaced = store.get(`homeSetups/${setupId}`)!;
  assert.deepEqual([replaced.lock, replaced.colors, objects.size], [null, ["green"], 2]);
  assert.deepEqual(setupObjects(replaced).sort(), [...objects].sort());
});

test("a failed fix keeps the rejected setup and its old screenshots", async (t) => {
  const {store, objects} = setup(t, {}, 4);
  const {setupId} = await submit();
  await review({setupId, decision: "reject", reason: "Too blurry."});
  await assert.rejects(submit({setupId, homeBase64: await shot(1179, 2556, "#669900")}), refused("unavailable", "setup-store-failed"));
  const doc = store.get(`homeSetups/${setupId}`)!;
  assert.deepEqual([doc.state, doc.reason, doc.pendingObjects], ["rejected", "Too blurry.", undefined]);
  assert.deepEqual(setupObjects(doc).sort(), [...objects].sort());
});

test("saves count once for each person, and only on a public setup", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  await assert.rejects(save(setupId, true), refused("not-found", "setup-missing"));
  await review({setupId, decision: "approve"});
  assert.deepEqual(await save(setupId, true), {saved: true, saveCount: 1});
  assert.deepEqual(await save(setupId, true), {saved: true, saveCount: 1});
  assert.deepEqual(await save(setupId, true, maker), {saved: true, saveCount: 2});
  assert.deepEqual(await save(setupId, false), {saved: false, saveCount: 1});
  assert.equal(store.has(`usersv2/fan/savedSetups/${setupId}`), false);
  await withdraw(setupId);
  assert.deepEqual(await save(setupId, false, maker), {saved: false, saveCount: 0});
  assert.equal(store.has(`usersv2/maker/savedSetups/${setupId}`), false);
});

test("only the owner withdraws a setup, and its files go with it", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit();
  await assert.rejects(withdraw(setupId, fan), refused("permission-denied", "setup-not-owner"));
  await withdraw(setupId);
  await withdraw(setupId);
  assert.deepEqual([setupIds(store).length, objects.size], [0, 0]);
});

test("reports take an approved setup back to review once", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  assert.equal(await holdSetup(setupId), false);
  await review({setupId, decision: "approve"});
  assert.equal(await holdSetup(setupId), true);
  assert.equal(await holdSetup(setupId), false);
  assert.deepEqual([store.get(`homeSetups/${setupId}`)?.state, store.get(`homeSetups/${setupId}`)?.heldForReview], ["pending", true]);
  await review({setupId, decision: "approve"});
  assert.equal(store.get(`homeSetups/${setupId}`)?.heldForReview, undefined);
});

test("a new profile name reaches the setups and their search words", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  assert.equal(await syncSetupAuthor("maker", {by: "Mira Vale", userPhoto: ""}), 1);
  assert.equal(await syncSetupAuthor("maker", {by: "Mira Vale", userPhoto: ""}), 0);
  const doc = store.get(`homeSetups/${setupId}`)!;
  assert.deepEqual([doc.creatorName, doc.creatorPhoto], ["Mira Vale", "https://img.example.com/mira.jpg"]);
  assert.ok(doc.facets.includes("word:vale") && !doc.facets.includes("word:sol") && doc.facets.includes("app:kwgt"));
});

test("a deleted account keeps no setup, no screenshot and no save", async (t) => {
  const {store, objects} = setup(t, {"homeSetups/other": {creatorUid: "fan", state: "approved", saveCount: 1},
    "usersv2/maker/savedSetups/other": {setupId: "other"}});
  await submit();
  await removeHomeSetupsForAccount("maker");
  assert.deepEqual([setupIds(store), objects.size], [["homeSetups/other"], 0]);
  assert.equal(store.get("homeSetups/other")?.saveCount, 0);
  assert.equal(store.has("usersv2/maker/savedSetups/other"), false);
});

test("punctuation-only launcher is refused instead of creating an empty app facet", async (t) => {
  const {store} = setup(t);
  await assert.rejects(submit({launcher: "!!!"}), refused("invalid-argument", "setup-part-invalid"));
  assert.equal(setupIds(store).length, 0);
});

test("an approved setup does not expose the reviewing admin uid on public reads", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "approve"});
  const doc = store.get(`homeSetups/${setupId}`)!;
  assert.equal(doc.state, "approved");
  assert.equal("decidedBy" in doc, false);
});

test("fixing a taken-down setup keeps its saveCount in sync with existing saves", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "approve"});
  assert.deepEqual(await save(setupId, true), {saved: true, saveCount: 1});
  await review({setupId, decision: "reject", reason: "Blur your calendar."});
  await submit({setupId, name: "Night Harvest Fixed"});
  assert.equal(store.get(`homeSetups/${setupId}`)?.saveCount, 1);
  await review({setupId, decision: "approve"});
  assert.deepEqual(await save(setupId, false), {saved: false, saveCount: 0});
});

test("withdrawing a setup while screenshots are still uploading leaves no orphan R2 objects", async (t) => {
  const {store, objects} = setup(t);
  let releasePut!: () => void;
  let putEntered!: () => void;
  const entered = new Promise<void>((resolve) => {
    putEntered = resolve;
  });
  const gate = new Promise<void>((resolve) => {
    releasePut = resolve;
  });
  let putCount = 0;
  t.mock.method(R2Storage.prototype, "put", async (_kind: string, object: string) => {
    if (++putCount === 1) {
      putEntered();
      await gate;
    }
    objects.add(object);
    return true;
  });

  const pendingSubmit = submit();
  await entered;
  const [path] = setupIds(store);
  assert.ok(path);
  await withdraw(path.replace("homeSetups/", ""));
  releasePut();
  await assert.rejects(pendingSubmit, refused("aborted", "setup-withdrawn"));
  assert.deepEqual([setupIds(store).length, objects.size], [0, 0]);
});

test("concurrent fixes do not delete the winning fix's R2 objects when the older fix fails", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "reject", reason: "Blur your calendar."});

  let releaseFirstFail!: () => void;
  let releaseSecondPut!: () => void;
  let firstInPut!: () => void;
  let secondInPut!: () => void;
  const firstEntered = new Promise<void>((resolve) => {
    firstInPut = resolve;
  });
  const secondEntered = new Promise<void>((resolve) => {
    secondInPut = resolve;
  });
  const firstGate = new Promise<void>((resolve) => {
    releaseFirstFail = resolve;
  });
  const secondGate = new Promise<void>((resolve) => {
    releaseSecondPut = resolve;
  });
  const greenShot = await shot(1179, 2556, "#669900");
  const blueShot = await shot(1179, 2556, "#0066cc");

  let call = 0;
  t.mock.method(R2Storage.prototype, "put", async (_kind: string, object: string) => {
    const idx = ++call;
    if (idx <= 2) {
      if (idx === 1) firstInPut();
      await firstGate;
      throw new Error("R2 PUT failed (500)");
    }
    objects.add(object);
    if (idx === 3) {
      secondInPut();
      await secondGate;
    }
    return true;
  });

  const firstFix = submit({setupId, homeBase64: greenShot});
  await firstEntered;
  const secondFix = submit({setupId, homeBase64: blueShot});
  await secondEntered;
  releaseFirstFail();
  await assert.rejects(firstFix, refused("unavailable", "setup-store-failed"));
  releaseSecondPut();
  await secondFix;

  const doc = store.get(`homeSetups/${setupId}`)!;
  assert.equal(doc.state, "pending");
  assert.deepEqual(setupObjects(doc).sort(), [...objects].sort());
});

test("concurrent submits cannot bypass the waiting setups limit", async (t) => {
  const row = (state: string) => ({creatorUid: "maker", state});
  const {store} = setup(t, Object.fromEntries(
    Array.from({length: MAX_WAITING_SETUPS - 1}, (_, i) => [`homeSetups/p${i}`, row("pending")]),
  ));
  const results = await Promise.allSettled([submit(), submit()]);
  assert.equal(results.filter((r) => r.status === "fulfilled").length, 1);
  assert.equal(results.filter((r) => r.status === "rejected").length, 1);
  assert.equal(setupIds(store).length, MAX_WAITING_SETUPS);
});

test("a failed fix cleaning up does not delete live files of a retry with the same screenshot", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "reject", reason: "Blur your calendar."});
  const sameShot = await shot(1179, 2556, "#669900");

  let firstCleanDeleting!: () => void;
  let releaseFirstClean!: () => void;
  const cleanEntered = new Promise<void>((resolve) => {
    firstCleanDeleting = resolve;
  });
  const cleanGate = new Promise<void>((resolve) => {
    releaseFirstClean = resolve;
  });

  // First fix fails on the 2nd R2 put (thumb), then pauses right when cleanFailedUpload tries to delete.
  let puts = 0;
  t.mock.method(R2Storage.prototype, "put", async (_kind: string, object: string) => {
    puts++;
    if (puts === 2) throw new Error("R2 PUT failed (500)");
    objects.add(object);
    return true;
  });
  let deletes = 0;
  t.mock.method(R2Storage.prototype, "delete", async (_kind: string, object: string) => {
    if (++deletes === 1) {
      firstCleanDeleting();
      await cleanGate;
    }
    objects.delete(object);
  });

  const firstFix = submit({setupId, homeBase64: sameShot});
  await cleanEntered;

  // While firstFix's cleanFailedUpload is paused in deleteObjects, the user retries with the exact same screenshot.
  await submit({setupId, homeBase64: sameShot});
  releaseFirstClean();
  await assert.rejects(firstFix, refused("unavailable", "setup-store-failed"));

  const doc = store.get(`homeSetups/${setupId}`)!;
  assert.equal(doc.state, "pending");
  assert.deepEqual(setupObjects(doc).sort(), [...objects].sort());
});

test("withdrawing while a fix runs leaves no orphan R2 objects", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "reject", reason: "Blur your calendar."});
  const newShot = await shot(1179, 2556, "#669900");

  let withdrawDeleting!: () => void;
  let releaseWithdraw!: () => void;
  const entered = new Promise<void>((resolve) => {
    withdrawDeleting = resolve;
  });
  const gate = new Promise<void>((resolve) => {
    releaseWithdraw = resolve;
  });

  let deletes = 0;
  t.mock.method(R2Storage.prototype, "delete", async (_kind: string, object: string) => {
    if (++deletes === 1) {
      withdrawDeleting();
      await gate;
    }
    objects.delete(object);
  });

  const withdrawing = withdraw(setupId);
  await entered;
  // A fix runs and commits while withdraw is deleting the old screenshots.
  await submit({setupId, homeBase64: newShot});
  releaseWithdraw();
  await withdrawing;

  assert.deepEqual([setupIds(store).length, objects.size], [0, 0]);
});

test("stale cleanup does not delete an upload that finished before removal ran", async (t) => {
  const {store, objects} = setup(t);
  const oldObject = `previews/setup-${"c".repeat(64)}.jpg`;
  store.set("homeSetups/slow", {
    creatorUid: "maker",
    state: "uploading",
    pendingObjects: [oldObject],
    leaseUntil: admin.firestore.Timestamp.fromMillis(Date.now() - SETUP_UPLOAD_LEASE_MS),
  });
  objects.add(oldObject);

  // Intercept the delete that stale cleanup triggers, simulating that `homeSetups/slow` transitioned to pending
  // right after the pre-check query saw it as stale and before removeSetup executed.
  const origCollection = admin.firestore().collection.bind(admin.firestore());
  let flipped = false;
  t.mock.method(admin.firestore(), "collection", (name: string) => {
    const col = origCollection(name);
    if (name === "walls" && !flipped) {
      flipped = true;
      store.set("homeSetups/slow", {
        creatorUid: "maker",
        state: "pending",
        home: {full: {object: oldObject, url: "u", width: 1080, height: 2340},
          thumb: {object: oldObject, url: "u", width: 540, height: 1170}},
      });
    }
    return col;
  });

  await submit();
  assert.equal(store.get("homeSetups/slow")?.state, "pending");
  assert.equal(objects.has(oldObject), true);
});

test("an old screenshot that R2 did not delete stays named until it is gone", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit();
  const old = [...objects];
  await review({setupId, decision: "reject", reason: "Hide your messages."});
  let broken = true;
  t.mock.method(R2Storage.prototype, "delete", async (_kind: string, object: string) => {
    if (broken) throw new Error("R2 DELETE failed (500)");
    objects.delete(object);
  });
  await submit({setupId, homeBase64: await shot(1179, 2556, "#669900")});
  const waiting = store.get(`homeSetups/${setupId}`)!;
  assert.equal(waiting.state, "pending");
  assert.deepEqual([...waiting.pendingObjects].sort(), old.sort());

  await assert.rejects(review({setupId, decision: "approve"}));
  assert.equal(store.get(`homeSetups/${setupId}`)?.state, "pending", "a public setup never names the old screenshot");

  broken = false;
  await review({setupId, decision: "approve"});
  const live = store.get(`homeSetups/${setupId}`)!;
  assert.deepEqual([live.state, live.pendingObjects, objects.size], ["approved", undefined, 2]);
  assert.deepEqual(setupObjects(live).sort(), [...objects].sort());
});

test("withdrawing removes an old screenshot that an earlier fix could not delete", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "reject", reason: "Hide your messages."});
  let broken = true;
  t.mock.method(R2Storage.prototype, "delete", async (_kind: string, object: string) => {
    if (broken) throw new Error("R2 DELETE failed (500)");
    objects.delete(object);
  });
  await submit({setupId, homeBase64: await shot(1179, 2556, "#669900")});
  assert.equal(objects.size, 4);
  broken = false;
  await withdraw(setupId);
  assert.deepEqual([setupIds(store).length, objects.size], [0, 0]);
});

test("a slow upload next to a failed one leaves no file", async (t) => {
  const {store, objects} = setup(t);
  let puts = 0;
  t.mock.method(R2Storage.prototype, "put", async (_kind: string, object: string) => {
    if (++puts === 1) throw new Error("R2 PUT failed (500)");
    await new Promise((resolve) => setTimeout(resolve, 30));
    objects.add(object);
    return true;
  });
  await assert.rejects(submit(), refused("unavailable", "setup-store-failed"));
  await new Promise((resolve) => setTimeout(resolve, 60));
  assert.deepEqual([setupIds(store).length, objects.size], [0, 0]);
});

test("taking a save off a held setup lowers the count it returns with", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "approve"});
  await save(setupId, true);
  await save(setupId, true, maker);
  await holdSetup(setupId);
  assert.deepEqual(await save(setupId, false), {saved: false, saveCount: 1});
  assert.deepEqual(await save(setupId, false), {saved: false, saveCount: 0});
  await review({setupId, decision: "approve"});
  assert.equal(store.get(`homeSetups/${setupId}`)?.saveCount, 1);
});

test("a name change keeps the parts of a fix that lands at the same time", async (t) => {
  const {store} = setup(t);
  const {setupId} = await submit();
  const path = `homeSetups/${setupId}`;
  const run = admin.firestore().runTransaction.bind(admin.firestore());
  let fixed = false;
  t.mock.method(admin.firestore(), "runTransaction", (async (body: never) => {
    if (!fixed) {
      fixed = true;
      store.set(path, {...store.get(path)!, widgets: [{name: "Weather", builtIn: true}]});
    }
    return run(body);
  }) as never);
  assert.equal(await syncSetupAuthor("maker", {by: "Mira Vale", userPhoto: ""}), 1);
  const doc = store.get(path)!;
  assert.ok(doc.facets.includes("app:weather") && !doc.facets.includes("app:kwgt") && doc.facets.includes("word:vale"));
});

test("each callable that deletes screenshots can read the R2 keys", () => {
  for (const callable of [submitHomeSetup, withdrawHomeSetup, reviewHomeSetup]) {
    const {secretEnvironmentVariables} = (callable as unknown as {__endpoint: Row}).__endpoint;
    assert.deepEqual((secretEnvironmentVariables ?? []).map((secret: Row) => secret.key).sort(),
      ["R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY"]);
  }
});

test("a slow fix that lost leaves no file while the winning fix deletes the replaced ones", async (t) => {
  const {store, objects} = setup(t);
  const {setupId} = await submit();
  await review({setupId, decision: "reject", reason: "Blur your calendar."});
  const gate = () => {
    let open!: () => void;
    const opened = new Promise<void>((resolve) => {
      open = resolve;
    });
    return {open, opened};
  };
  const [slowEntered, slowPut, winnerDeleted, winnerClears] = [gate(), gate(), gate(), gate()];
  let puts = 0;
  t.mock.method(R2Storage.prototype, "put", async (_kind: string, object: string) => {
    if (++puts <= 2) {
      if (puts === 2) slowEntered.open();
      await slowPut.opened;
    }
    objects.add(object);
    return true;
  });
  // The winner deletes the two old files and the two that the slow fix named but did not store yet.
  let deletes = 0;
  t.mock.method(R2Storage.prototype, "delete", async (_kind: string, object: string) => {
    objects.delete(object);
    if (++deletes > 4) return;
    if (deletes === 4) winnerDeleted.open();
    await winnerClears.opened;
  });

  const slowFix = submit({setupId, homeBase64: await shot(1179, 2556, "#669900")});
  await slowEntered.opened;
  const winner = submit({setupId, homeBase64: await shot(1179, 2556, "#0066cc")});
  await winnerDeleted.opened;
  slowPut.open();
  await assert.rejects(slowFix, refused("aborted", "setup-withdrawn"));
  winnerClears.open();
  await winner;
  assert.deepEqual([...objects].sort(), setupObjects(store.get(`homeSetups/${setupId}`)).sort());
});
