import assert from "node:assert/strict";
import test, {type TestContext} from "node:test";
import * as admin from "firebase-admin";
import {setCommentHidden, setCommentState} from "../comments";
import {db} from "../common";
import {queuedNotificationDocument} from "../notificationHelper";
import {onNotificationCreated} from "../onNotificationCreated";
import {sendReviewQueueSummary} from "../onWallSubmitted";
import {getWallResubmissionContext, rejectWallForReview, undoWallRejection} from "../wallResubmissions";
import {type Doc, installFakeDb} from "./fakeDb";

type Push = {token?: string; notification?: {title?: string; body?: string}; data?: Record<string, string>;
  android?: {notification?: {tag?: string}}};
type Notice = Doc & {notification: {title: string; body: string}; message: {kind: string; args: Doc};
  data: Record<string, string>; modifier: string; pushHandled: boolean};

const NOW = new Date("2026-12-24T04:30:00Z");
const auth = {uid: "moderator", token: {admin: true}};
const session = (token: string) => ({fcmToken: token, fcmTokenBindingVersion: 1, fcmTokenBindingToken: token});
const daysAgo = (days: number) => admin.firestore.Timestamp.fromMillis(NOW.getTime() - days * 86_400_000);

function setup(t: TestContext, seed: Record<string, Doc> = {}) {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  const store = installFakeDb(t, {
    "usersv2/moderator": {email: "admin@example.com"},
    "usersv2/moderator/private/session": session("admin-token"),
    "usersv2/maker": {email: "maker@example.com"},
    "usersv2/maker/private/session": session("maker-token"),
    "walls/w1": {creatorUid: "maker", email: "maker@example.com", id: "wall1", review: false, title: "Blue hour",
      wallpaper_thumb: "https://example.com/t.jpg"},
    ...seed,
  });
  const pushes: Push[] = [];
  t.mock.method(admin.messaging(), "send", async (message: Push) => {
    pushes.push(message);
    return "id";
  });
  const inbox = () => [...store].filter(([key]) => key.startsWith("notifications/")).map(([, doc]) => doc as Notice);
  const fired = new Set<string>();
  /** Runs the create trigger once for each new inbox entry. */
  const deliver = async () => {
    for (const key of [...store.keys()].filter((path) => path.startsWith("notifications/") && !fired.has(path))) {
      fired.add(key);
      const doc = store.get(key);
      await onNotificationCreated.run({params: {notificationId: key.split("/")[1]},
        data: {data: () => doc, ref: db.doc(key)}} as never);
    }
  };
  return {store, pushes, inbox, deliver};
}

const context = async () => (await getWallResubmissionContext.run({auth, data: {wallDocIds: ["w1"]}} as never)).contexts.w1;
async function reject(reason = "Low resolution", op = "reject-1", review = false) {
  const data = {wallDocId: "w1", expectedWallRevision: (await context()).wallRevision, expectedReview: review,
    rejectionOperationId: op, reason};
  await rejectWallForReview.run({auth, data} as never);
  return data;
}
const undo = async (op = "undo-1") => undoWallRejection.run({auth, data: {wallDocId: "w1",
  expectedRejectionRevision: (await context()).rejectionRevision, operationId: op}} as never);

test("a rejection writes one inbox entry and one push with the reason, and both open Your uploads", async (t) => {
  const {pushes, inbox, deliver} = setup(t);
  const data = await reject();
  await rejectWallForReview.run({auth, data} as never);
  await deliver();
  assert.equal(inbox().length, 1);
  const [notice] = inbox();
  assert.equal(notice.modifier, "maker@example.com");
  assert.deepEqual(notice.message, {kind: "wallRejected", args: {wallTitle: "Blue hour", reason: "Low resolution"}});
  assert.equal(notice.data.route, "/review");
  assert.equal(notice.pushHandled, true);
  assert.equal(pushes.length, 1);
  assert.equal(pushes[0].token, "maker-token");
  assert.deepEqual(pushes[0].notification, {title: "Wallpaper rejected",
    body: "\"Blue hour\" was not approved. Reason: Low resolution"});
  assert.equal(pushes[0].data?.route, "/review");
  assert.equal(pushes[0].data?.push_kind, "rejection");
  assert.equal(pushes[0].data?.notification_copy_kind, "wallRejected");
});

test("the entry an older admin app adds after a rejection is removed and not pushed", async (t) => {
  const {store, pushes, inbox, deliver} = setup(t);
  await reject();
  store.set("notifications/legacy", {modifier: "maker@example.com",
    notification: {title: "Wallpaper Rejected", body: "Low resolution"},
    data: {route: "announcement", push_kind: "rejection", imageUrl: "https://example.com/t.jpg", url: "", pageName: "",
      arguments: []}});
  await deliver();
  assert.deepEqual(inbox().map((doc) => doc.message?.kind), ["wallRejected"]);
  assert.equal(pushes.length, 1);
});

test("a rejection by an admin app that archives the wall itself still reaches the creator", async (t) => {
  const {pushes, inbox, deliver} = setup(t, {
    "rejectedWalls/w0": {email: "maker@example.com", wallpaper_thumb: "https://example.com/old.jpg",
      rejectionReason: "Low resolution"},
    "notifications/legacy": {modifier: "maker@example.com",
      notification: {title: "Wallpaper Rejected", body: "Low resolution"},
      data: {route: "announcement", push_kind: "rejection", imageUrl: "https://example.com/old.jpg"}},
  });
  await deliver();
  assert.equal(inbox().length, 1);
  assert.deepEqual(pushes.map((push) => push.notification), [{title: "Wallpaper Rejected", body: "Low resolution"}]);
});

test("an undo before the push goes out leaves no message at all", async (t) => {
  const {pushes, inbox, deliver} = setup(t);
  await reject();
  await undo();
  await deliver();
  assert.deepEqual(inbox(), []);
  assert.deepEqual(pushes, []);
});

for (const review of [false, true]) {
  test(`an undo after the push replaces it with a correction (wall was live: ${review})`, async (t) => {
    const {store, pushes, inbox, deliver} = setup(t);
    store.set("walls/w1", {...store.get("walls/w1"), review});
    await reject("Low resolution", "reject-1", review);
    await deliver();
    await undo();
    await deliver();
    assert.deepEqual(inbox().map((doc) => doc.message.kind), ["wallRestored"]);
    assert.equal(inbox()[0].data.route, review ? "wall" : "/review");
    assert.equal(pushes.length, 2);
    assert.equal(pushes[1].notification?.title, "Your wallpaper is back");
    assert.ok(pushes[0].android?.notification?.tag);
    assert.equal(pushes[1].android?.notification?.tag, pushes[0].android?.notification?.tag);
  });
}

test("a second rejection after an undo is a new message", async (t) => {
  const {pushes, inbox, deliver} = setup(t);
  await reject();
  await deliver();
  await undo();
  await deliver();
  await reject("Watermark", "reject-2");
  await deliver();
  assert.equal(inbox().filter((doc) => doc.message.kind === "wallRejected").length, 1);
  assert.equal(pushes.length, 3);
});

test("a long reason is cut, so the push stays under the 4 KB limit", async (t) => {
  const {store, pushes, deliver} = setup(t);
  await reject("यह ".repeat(600));
  await deliver();
  assert.ok(Buffer.byteLength(JSON.stringify(pushes[0])) < 3900, String(Buffer.byteLength(JSON.stringify(pushes[0]))));
  assert.ok(String(store.get("rejectedWalls/w1")?.rejectionReason).length > 1500);
});

for (const [label, email] of [["without an email", ""], ["from Prism Studio", "studio@prismwalls.com"]]) {
  test(`a rejected wall ${label} writes no notice`, async (t) => {
    const {store, inbox} = setup(t);
    store.set("walls/w1", {...store.get("walls/w1"), email});
    await reject();
    assert.deepEqual(inbox(), []);
  });
}

const COMMENT = "0123456789abcdef0123456789abcdef";
const comment = {[`walls/w1/comments/${COMMENT}`]: {wallId: "w1", authorUid: "maker", text: "secret words", state: "visible"}};

test("a hidden comment tells its author once and names no reporter", async (t) => {
  const {store, pushes, inbox, deliver} = setup(t, {...comment,
    "contentReports/r1": {status: "open", reporterUid: "reporter-uid"}});
  assert.equal(await setCommentState("w1", COMMENT, "hidden", "reports", "r1"), true);
  assert.equal(await setCommentState("w1", COMMENT, "hidden", "reports", "r1"), false);
  await deliver();
  assert.equal(inbox().length, 1);
  assert.equal(pushes.length, 1);
  assert.equal(pushes[0].token, "maker-token");
  assert.deepEqual(pushes[0].notification, {title: "Your comment was hidden",
    body: "Other people can no longer see your comment on \"Blue hour\"."});
  const sent = JSON.stringify([inbox(), pushes]);
  for (const secret of ["reporter-uid", "reports", "r1\"", "secret words"]) assert.equal(sent.includes(secret), false, secret);
  assert.equal(store.get(`walls/w1/comments/${COMMENT}`)?.state, "hidden");
});

test("showing the comment again removes the notice", async (t) => {
  const {inbox} = setup(t, comment);
  const set = (hidden: boolean) => setCommentHidden.run({auth, data: {wallId: "w1", commentId: COMMENT, hidden}} as never);
  await set(true);
  assert.equal(inbox().length, 1);
  await set(false);
  assert.deepEqual(inbox(), []);
});

for (const [label, seed] of [
  ["a deleted author", {"usersv2/maker": {email: "maker@example.com", deleted: true}}],
  ["an author who is deleting the account", {"creatorDeletionState/maker": {closed: true}}],
] as Array<[string, Record<string, Doc>]>) {
  test(`${label} gets no notice, and the comment is still hidden`, async (t) => {
    const {store, inbox} = setup(t, {...comment, ...seed});
    assert.equal(await setCommentState("w1", COMMENT, "hidden", "reports"), true);
    assert.deepEqual(inbox(), []);
    assert.equal(store.get(`walls/w1/comments/${COMMENT}`)?.state, "hidden");
  });
}

test("a queued entry keeps its collapse key and waits for the trigger", () => {
  const doc = queuedNotificationDocument({title: "t", body: "b", data: {route: "announcement"}, modifier: "a@example.com",
    channelId: "posts", collapseKey: "k"});
  assert.equal(doc.pushHandled, false);
  assert.equal(doc.collapseKey, "k");
});

const summary = () => sendReviewQueueSummary.run({jobName: "t", scheduleTime: NOW.toISOString()});
const admins = {"config/adminNotifications": {emails: ["admin@example.com", "maker@example.com"]}};

test("each admin gets one summary a day that counts only creator walls that wait", async (t) => {
  const {pushes, inbox} = setup(t, {...admins,
    "walls/w1": {email: "maker@example.com", review: false, createdAt: daysAgo(3.5)},
    "walls/w2": {email: "free@example.com", review: false, createdAt: daysAgo(1)},
    "walls/live": {email: "free@example.com", review: true, createdAt: daysAgo(9)},
    "walls/studio": {email: "studio@prismwalls.com", review: false, createdAt: daysAgo(9)},
    "walls/drop": {email: "free@example.com", review: false, dropWeek: "2026-W52", createdAt: daysAgo(9)},
    "walls/scheduled": {email: "free@example.com", review: false, createdAt: daysAgo(9),
      releaseAt: daysAgo(-2), releaseApprovedAt: daysAgo(1)},
  });
  await summary();
  await summary();
  assert.deepEqual(pushes.map((push) => push.token), ["admin-token", "maker-token"]);
  assert.deepEqual(pushes[0].notification, {title: "2 walls are waiting for review", body: "The oldest has waited 3 days."});
  assert.equal(pushes[0].data?.route, "/admin-review");
  assert.deepEqual(inbox().map((doc) => doc.modifier).sort(), ["admin@example.com", "maker@example.com"]);
});

test("a wall held after reports waits since the hold, not since its upload", async (t) => {
  const {pushes} = setup(t, {...admins, "walls/w1": {email: "maker@example.com", review: false, createdAt: daysAgo(200),
    heldForReview: true, heldAt: daysAgo(2)}});
  await summary();
  assert.deepEqual(pushes[0].notification, {title: "1 wall is waiting for review", body: "The oldest has waited 2 days."});
});

test("an empty review queue sends no summary", async (t) => {
  const {pushes, inbox} = setup(t, {...admins, "walls/w1": {email: "maker@example.com", review: true}});
  await summary();
  assert.deepEqual(pushes, []);
  assert.deepEqual(inbox(), []);
});
