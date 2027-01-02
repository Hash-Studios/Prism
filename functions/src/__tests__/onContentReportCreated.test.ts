import assert from "node:assert/strict";
import test, {type TestContext} from "node:test";
import * as admin from "firebase-admin";
import {onContentReportCreated} from "../onContentReportCreated";
import {setCommentState} from "../comments";
import {type Doc, installFakeDb} from "./fakeDb";

const NOW = new Date("2026-01-10T12:00:00Z");
const DAY = 86_400_000;

const report = (reporterUid: string, extra: Doc = {}): Doc => ({
  contentType: "wall", targetFirestoreDocId: "w1", reason: "spam", reporterUid, status: "open", ...extra,
});

function setup(t: TestContext, reports: Record<string, Doc>, accountAgesDays: Record<string, number>, wall: Doc = {review: true}) {
  t.mock.timers.enable({apis: ["Date"], now: NOW});
  const store = installFakeDb(t, {
    "walls/w1": wall,
    "config/adminNotifications": {emails: ["admin@example.com"]},
    "usersv2/adm1": {email: "admin@example.com"},
    "usersv2/adm1/private/session": {
      fcmToken: "admin-session-token", fcmTokenBindingVersion: 1, fcmTokenBindingToken: "admin-session-token",
    },
    ...Object.fromEntries(Object.entries(reports).map(([id, data]) => [`contentReports/${id}`, data])),
  });
  t.mock.method(admin.auth(), "getUser", async (uid: string) => {
    if (!(uid in accountAgesDays)) throw new Error("auth/user-not-found");
    return {metadata: {creationTime: new Date(NOW.getTime() - accountAgesDays[uid] * DAY).toUTCString()}} as never;
  });
  const pushes: Array<{topic?: string; token?: string; notification?: {title?: string; body?: string}; data?: Record<string, string>}> = [];
  t.mock.method(admin.messaging(), "send", async (message: typeof pushes[number]) => {
    pushes.push(message);
    return "id";
  });
  return {store, pushes};
}

const fire = (reportId: string, data: Doc) => onContentReportCreated.run({
  params: {reportId}, data: {data: () => data},
} as unknown as Parameters<typeof onContentReportCreated.run>[0]);

test("3 different trusted reporters take an approved wall back to review", async (t) => {
  const reports = {r1: report("a"), r2: report("b"), r3: report("c")};
  const {store, pushes} = setup(t, reports, {a: 30, b: 30, c: 30});
  await fire("r3", reports.r3);
  const wall = store.get("walls/w1");
  assert.equal(wall?.review, false);
  assert.equal(wall?.heldForReview, true);
  assert.ok(wall?.heldAt instanceof admin.firestore.Timestamp);
  assert.deepEqual(pushes.map(({topic, token}) => topic ?? token), ["admin-session-token"]);
  assert.deepEqual(pushes[0].data, {
    route: "content_report",
    report_id: "r3",
    channel_id: "moderation",
    push_kind: "moderation",
  });
  assert.deepEqual(pushes[0].notification, {
    title: "Content report needs review",
    body: "A content report is waiting for review.",
  });
});

test("2 reporters do not hold the wall", async (t) => {
  const reports = {r1: report("a"), r2: report("b")};
  const {store} = setup(t, reports, {a: 30, b: 30});
  await fire("r2", reports.r2);
  assert.equal(store.get("walls/w1")?.review, true);
  assert.equal(store.get("walls/w1")?.heldForReview, undefined);
});

test("one reporter with 3 reports counts once", async (t) => {
  const reports = {r1: report("a"), r2: report("a"), r3: report("a")};
  const {store} = setup(t, reports, {a: 30});
  await fire("r3", reports.r3);
  assert.equal(store.get("walls/w1")?.review, true);
});

test("accounts younger than 7 days, or that cannot be read, do not count", async (t) => {
  const reports = {r1: report("a"), r2: report("b"), r3: report("young"), r4: report("ghost")};
  const {store} = setup(t, reports, {a: 30, b: 30, young: 2});
  await fire("r4", reports.r4);
  assert.equal(store.get("walls/w1")?.review, true);
});

test("reports of another wall do not count", async (t) => {
  const reports = {r1: report("a"), r2: report("b"), r3: report("c", {targetFirestoreDocId: "w2"})};
  const {store} = setup(t, reports, {a: 30, b: 30, c: 30});
  await fire("r3", reports.r3);
  assert.equal(store.get("walls/w1")?.review, true);
});

test("a wall that is already in review stays untouched and a later report does not hold it again", async (t) => {
  const reports = {r1: report("a"), r2: report("b"), r3: report("c"), r4: report("d")};
  const {store} = setup(t, reports, {a: 30, b: 30, c: 30, d: 30}, {review: false});
  await fire("r4", reports.r4);
  assert.deepEqual(store.get("walls/w1"), {review: false});
});

test("a blocked report sends no admin push", async (t) => {
  const blocked = {contentType: "user", targetFirestoreDocId: "u9", reason: "blocked", reporterUid: "a", status: "open"};
  const {pushes, store} = setup(t, {r1: blocked}, {a: 30});
  await fire("r1", blocked);
  assert.deepEqual(pushes, []);
  assert.equal(store.get("walls/w1")?.review, true);
});

test("a user report is pushed to the admins and holds nothing", async (t) => {
  const userReport = {contentType: "user", targetFirestoreDocId: "u9", reason: "harassment", reporterUid: "a"};
  const {pushes} = setup(t, {r1: userReport}, {a: 30});
  await fire("r1", userReport);
  assert.deepEqual(pushes.map(({topic, token}) => topic ?? token), ["admin-session-token"]);
  assert.deepEqual(pushes[0].data, {
    route: "content_report",
    report_id: "r1",
    channel_id: "moderation",
    push_kind: "moderation",
  });
});

test("a transient reporter lookup error fails the wall check so the trigger retries it", async (t) => {
  const reports = {r1: report("a"), r2: report("b"), r3: report("c")};
  const {store, pushes} = setup(t, reports, {a: 30, b: 30, c: 30});
  let fail = true;
  t.mock.method(admin.auth(), "getUser", async () => {
    if (fail) throw Object.assign(new Error("deadline exceeded"), {code: "auth/internal-error"});
    return {metadata: {creationTime: new Date(NOW.getTime() - 30 * DAY).toUTCString()}} as never;
  });
  await assert.rejects(fire("r3", reports.r3), /deadline exceeded/);
  assert.equal(store.get("walls/w1")?.review, true);
  assert.equal(pushes.length, 0);
  fail = false;
  await fire("r3", reports.r3);
  assert.equal(store.get("walls/w1")?.heldForReview, true);
  assert.equal(pushes.length, 1);
});

test("3 trusted reporters hide a wall request, with the reason recorded", async (t) => {
  const requestReport = (reporterUid: string) => report(reporterUid, {contentType: "wallRequest", targetFirestoreDocId: "q1"});
  const reports = {r1: requestReport("a"), r2: requestReport("b"), r3: requestReport("c")};
  const {store} = setup(t, reports, {a: 30, b: 30, c: 30});
  store.set("wallRequests/q1", {status: "open", hidden: false});
  await fire("r3", reports.r3);
  const request = store.get("wallRequests/q1");
  assert.equal(request?.hidden, true);
  assert.equal(request?.hiddenBy, "reports");
  assert.ok(request?.hiddenAt instanceof admin.firestore.Timestamp);
  assert.equal(store.get("walls/w1")?.review, true);
});

test("3 trusted reporters take a home setup back to review", async (t) => {
  const setupReport = (reporterUid: string) => report(reporterUid, {contentType: "homeSetup", targetFirestoreDocId: "s1"});
  const reports = {r1: setupReport("a"), r2: setupReport("b"), r3: setupReport("c")};
  const {store} = setup(t, reports, {a: 30, b: 30, c: 30});
  store.set("homeSetups/s1", {state: "approved"});
  await fire("r3", reports.r3);
  assert.equal(store.get("homeSetups/s1")?.state, "pending");
  assert.equal(store.get("homeSetups/s1")?.heldForReview, true);
});

test("2 trusted reporters do not hide a wall request", async (t) => {
  const requestReport = (reporterUid: string) => report(reporterUid, {contentType: "wallRequest", targetFirestoreDocId: "q1"});
  const reports = {r1: requestReport("a"), r2: requestReport("b")};
  const {store} = setup(t, reports, {a: 30, b: 30});
  store.set("wallRequests/q1", {status: "open", hidden: false});
  await fire("r2", reports.r2);
  assert.equal(store.get("wallRequests/q1")?.hidden, false);
  assert.equal(store.get("wallRequests/q1")?.hiddenBy, undefined);
});

test("3 trusted reporters hide a reported comment and take it off the wall count", async (t) => {
  const target = "w1:0123456789abcdef0123456789abcdef";
  const commentReport = (reporterUid: string) => report(reporterUid, {contentType: "comment", targetFirestoreDocId: target});
  const reports = {r1: commentReport("a"), r2: commentReport("b"), r3: commentReport("c")};
  const {store} = setup(t, reports, {a: 30, b: 30, c: 30}, {review: true, id: "NEON"});
  store.set("walls/w1/comments/0123456789abcdef0123456789abcdef", {wallId: "w1", state: "visible", text: "hi"});
  store.set("wallpaper_stats/NEON", {comments: 3});
  await fire("r3", reports.r3);
  assert.equal(store.get("walls/w1/comments/0123456789abcdef0123456789abcdef")?.state, "hidden");
  assert.equal(store.get("wallpaper_stats/NEON")?.comments, 2);
});

test("2 trusted reporters leave a reported comment visible and the count unchanged", async (t) => {
  const target = "w1:0123456789abcdef0123456789abcdef";
  const commentReport = (reporterUid: string) => report(reporterUid, {contentType: "comment", targetFirestoreDocId: target});
  const reports = {r1: commentReport("a"), r2: commentReport("b")};
  const {store} = setup(t, reports, {a: 30, b: 30}, {review: true, id: "NEON"});
  store.set("walls/w1/comments/0123456789abcdef0123456789abcdef", {wallId: "w1", state: "visible", text: "hi"});
  store.set("wallpaper_stats/NEON", {comments: 3});
  await fire("r2", reports.r2);
  assert.equal(store.get("walls/w1/comments/0123456789abcdef0123456789abcdef")?.state, "visible");
  assert.equal(store.get("wallpaper_stats/NEON")?.comments, 3);
});

test("retrying a handled comment report does not undo an admin keep decision", async (t) => {
  const commentId = "0123456789abcdef0123456789abcdef";
  const target = `w1:${commentId}`;
  const reports = Object.fromEntries(["a", "b", "c"].map((uid) => [uid,
    report(uid, {contentType: "comment", targetFirestoreDocId: target})]));
  const {store} = setup(t, reports, {a: 30, b: 30, c: 30}, {review: true, id: "NEON"});
  const path = `walls/w1/comments/${commentId}`;
  store.set(path, {wallId: "w1", state: "visible", text: "hi"});
  store.set("wallpaper_stats/NEON", {comments: 1});
  await fire("c", reports.c);
  assert.equal(store.get("wallpaper_stats/NEON")?.comments, 0);
  await setCommentState("w1", commentId, "visible", "admin");
  await fire("c", reports.c);
  assert.equal(store.get(path)?.state, "visible");
  assert.equal(store.get("wallpaper_stats/NEON")?.comments, 1);
});

test("reports consumed while hidden stay consumed but a new report can hide the comment again", async (t) => {
  const commentId = "0123456789abcdef0123456789abcdef";
  const target = `w1:${commentId}`;
  const reports = Object.fromEntries(["a", "b", "c"].map((uid) => [uid,
    report(uid, {contentType: "comment", targetFirestoreDocId: target})]));
  const {store} = setup(t, reports, {a: 30, b: 30, c: 30, d: 30}, {review: true, id: "NEON"});
  const path = `walls/w1/comments/${commentId}`;
  store.set(path, {wallId: "w1", state: "visible", text: "hi"});
  store.set("wallpaper_stats/NEON", {comments: 1});
  await fire("b", reports.b);
  await fire("c", reports.c);
  assert.equal(store.get("wallpaper_stats/NEON")?.comments, 0);
  await setCommentState("w1", commentId, "visible", "admin");
  await fire("c", reports.c);
  assert.equal(store.get(path)?.state, "visible");
  const next = report("d", {contentType: "comment", targetFirestoreDocId: target});
  store.set("contentReports/d", next);
  await fire("d", next);
  assert.equal(store.get(path)?.state, "hidden");
  assert.equal(store.get("wallpaper_stats/NEON")?.comments, 0);
});
