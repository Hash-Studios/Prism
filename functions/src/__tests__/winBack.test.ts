import assert from "node:assert/strict";
import test from "node:test";
import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import type {ScheduledEvent} from "firebase-functions/v2/scheduler";
import {offsetsAtEveningLocal, sendWinBackPushes, WIN_BACK_STEPS, winBackStepFor} from "../winBack";

process.env.R2_PREVIEW_BASE_URL = "https://img.prismwalls.com";

const NOW = 1_700_000_000_000;
const DAY = 24 * 60 * 60 * 1000;
const MIN = 60 * 1000;
const EVENING = offsetsAtEveningLocal(NOW)[0];
const idle = (ms: number) => winBackStepFor(NOW, NOW - ms, undefined);

test("each step fires at exactly N days and just under N+2 days", () => {
  for (const n of WIN_BACK_STEPS) {
    assert.equal(idle(n * DAY), n);
    assert.equal(idle((n + 1) * DAY), n);
    assert.equal(idle((n + 2) * DAY - MIN), n);
  }
});

test("days 4 to 7 are not a step", () => {
  assert.equal(idle(4 * DAY), null);
  assert.equal(idle(5.5 * DAY), null);
});

test("N days minus 1 minute is outside the window", () => {
  assert.equal(idle(2 * DAY - MIN), null);
  assert.equal(idle(7 * DAY - MIN), null);
  assert.equal(idle(14 * DAY - MIN), null);
  assert.equal(idle(30 * DAY - MIN), null);
  assert.equal(idle(60 * DAY - MIN), null);
});

test("N+2 days is outside the window", () => {
  assert.equal(idle(9 * DAY), null);
  assert.equal(idle(16 * DAY), null);
  assert.equal(idle(32 * DAY), null);
  assert.equal(idle(62 * DAY), null);
});

test("a day the job missed still gets the push on the next run, once", () => {
  const last = NOW - 8 * DAY;
  assert.equal(winBackStepFor(NOW, last, undefined), 7);
  assert.equal(winBackStepFor(NOW, last, {step: 7, openAtMs: last}), null);
});

test("under 2 days and over 62 days return null", () => {
  assert.equal(idle(0), null);
  assert.equal(idle(DAY), null);
  assert.equal(idle(62 * DAY), null);
  assert.equal(idle(90 * DAY), null);
});

test("same last open already sent is deduped", () => {
  const last = NOW - 7 * DAY;
  assert.equal(winBackStepFor(NOW, last, {step: 7, openAtMs: last}), null);
  assert.equal(winBackStepFor(NOW, last, {step: 14, openAtMs: last}), null);
  assert.equal(winBackStepFor(NOW, last, {step: 3, openAtMs: last}), 7);
});

test("the early step waits 7 days after any win-back push, and the later steps do not", () => {
  const last = NOW - 2.5 * DAY;
  const state = (sentDaysAgo: number) => ({step: 2, openAtMs: NOW - 9 * DAY, sentAtMs: NOW - sentDaysAgo * DAY});
  assert.equal(winBackStepFor(NOW, last, state(6.9)), null);
  assert.equal(winBackStepFor(NOW, last, state(7)), 2);
  const weekAgo = NOW - 7 * DAY;
  assert.equal(winBackStepFor(NOW, weekAgo, {step: 2, openAtMs: weekAgo, sentAtMs: NOW - 5 * DAY}), 7);
});

test("newer activity after an earlier send resets dedupe", () => {
  const last = NOW - 7 * DAY;
  assert.equal(winBackStepFor(NOW, last, {step: 60, openAtMs: NOW - 200 * DAY}), 7);
});

test("every 15 minute slot has an 18:00 offset inside the range", () => {
  for (let slot = 0; slot < 96; slot += 1) {
    const offsets = offsetsAtEveningLocal(Date.UTC(2026, 0, 1, 0, slot * 15));
    assert.ok(offsets.length >= 1, `slot ${slot}`);
    for (const offset of offsets) {
      const utcMinutes = Math.round((Date.UTC(2026, 0, 1, 0, slot * 15) / 60_000 % 1440) / 15) * 15;
      assert.equal((utcMinutes + offset + 1440 * 2) % 1440, 18 * 60);
      // A negative multiple of 15 leaves a remainder of -0, which strict equal rejects.
      assert.equal(((offset % 15) + 15) % 15, 0);
      assert.ok(offset >= -720 && offset <= 840);
    }
  }
});

type User = Record<string, unknown> & {
  id: string;
  uid?: string;
  email?: string;
  loggedIn?: boolean;
  deleted?: boolean;
  lastAppOpenAt?: unknown;
  appOpenTimezoneOffsetMinutes?: unknown;
  coinState: Record<string, unknown>;
  winBack?: Record<string, unknown>;
};
type Wall = {id: string; publishedDaysAgo: number} & Record<string, unknown>;
type MockDoc = {
  id: string;
  data: () => User;
  ref: {
    id: string;
    get: () => Promise<{data: () => User | undefined}>;
    update: (value: Record<string, unknown>) => Promise<void>;
  };
};
type MockQuery = {
  where: (field: string, op: string, value: unknown) => MockQuery;
  orderBy: (field: string) => MockQuery;
  startAfter: (cursor: MockDoc) => MockQuery;
  limit: (count: number) => MockQuery;
  get: () => Promise<{docs: MockDoc[]; size: number; empty: boolean}>;
};

const openMs = (user: User) =>
  user.lastAppOpenAt instanceof admin.firestore.Timestamp ? user.lastAppOpenAt.toMillis() : -1;

function matches(user: User, field: string, op: string, value: unknown): boolean {
  if (field === "appOpenTimezoneOffsetMinutes") return op === "==" && user.appOpenTimezoneOffsetMinutes === value;
  if (field !== "lastAppOpenAt") return false;
  if (!(user.lastAppOpenAt instanceof admin.firestore.Timestamp)) return false;
  const ms = user.lastAppOpenAt.toMillis();
  const bound = value instanceof admin.firestore.Timestamp ? value.toMillis() : Number.NaN;
  if (op === ">") return ms > bound;
  if (op === ">=") return ms >= bound;
  if (op === "<") return ms < bound;
  if (op === "<=") return ms <= bound;
  return false;
}

function makeUser(id: string, idleDays: number, extra: Partial<User> & Record<string, unknown> = {}): User {
  const base = {
    id,
    uid: id,
    email: `${id}@example.com`,
    loggedIn: true,
    deleted: false,
    lastAppOpenAt: admin.firestore.Timestamp.fromMillis(NOW - idleDays * DAY),
    appOpenTimezoneOffsetMinutes: EVENING,
    coinState: {},
  };
  return {...base, ...extra, id, coinState: extra.coinState ?? base.coinState};
}

function makeWall(id: string, publishedDaysAgo: number, extra: Record<string, unknown> = {}): Wall {
  return {id, publishedDaysAgo, review: true, originalProtected: true, collections: ["community"], category: "Nature",
    creatorUid: "creator", wallpaper_thumb: thumbOf(id), ...extra};
}

const thumbOf = (id: string) => `https://img.prismwalls.com/previews/${id}.img`;

function messageToken(message: admin.messaging.Message): string | undefined {
  return "token" in message ? message.token : undefined;
}

function expectedTokens(tokens: string[]): string[] {
  return [...tokens].sort();
}

async function runJob(users: User[], options: {
  failSend?: boolean;
  wall?: boolean;
  walls?: Wall[];
  blocked?: Record<string, string[]>;
  failWallReads?: number;
  failBlockedReads?: string[];
  token?: string;
  clock?: number;
  sessions?: Record<string, Record<string, unknown>>;
  activityChanges?: Record<string, number>;
  offsetChanges?: Record<string, number>;
  dedupeChanges?: Record<string, Record<string, unknown>>;
} = {}) {
  const firestore = admin.firestore();
  const messaging = admin.messaging();
  const remoteConfig = admin.remoteConfig();
  const getTemplate = remoteConfig.getTemplate.bind(remoteConfig);
  const loggerDescriptors = ["info", "warn", "error"].map((name) => [name,
    Object.getOwnPropertyDescriptor(logger, name)] as const);
  const firestoreCollection = firestore.collection.bind(firestore);
  const firestoreDoc = firestore.doc.bind(firestore);
  const messagingSend = messaging.send.bind(messaging);
  const dateNow = Date.now;
  const state = new Map(users.map((u) => [u.id, u]));
  const sent: admin.messaging.Message[] = [];
  const collections: string[] = [];
  let wallReads = 0;

  const refFor = (id: string): MockDoc["ref"] => ({
    id,
    get: async () => ({data: () => state.get(id)}),
    update: async (value) => {
      const current = state.get(id);
      if (!current) throw new Error(`Missing test document: ${id}`);
      state.set(id, {...current, ...value});
    },
  });
  const snapshot = (user: User): MockDoc => {
    const data = {...user, coinState: {...user.coinState}, winBack: user.winBack && {...user.winBack}};
    return {id: user.id, data: () => data, ref: refFor(user.id)};
  };

  const collection = (name: string): ReturnType<typeof firestore.collection> => {
    collections.push(name);
    if (name === "wall_of_the_day") {
      return {doc: () => ({get: async () => ({data: () => options.wall ? {wallId: "wall-1"} : {}})})} as
        unknown as ReturnType<typeof firestore.collection>;
    }
    if (name === "walls") {
      const filters: Array<[string, number]> = [];
      const query = {
        doc: () => ({get: async () => ({data: () => options.wall ? {title: "Wall title", wallpaper_thumb: "https://image"} : undefined})}),
        where(field: string, op: string, value: admin.firestore.Timestamp) {
          assert.equal(field, "publishedAt");
          filters.push([op, value.toMillis()]);
          return query;
        },
        orderBy(field: string, direction: string) {
          assert.deepEqual([field, direction], ["publishedAt", "desc"]);
          return query;
        },
        async get() {
          wallReads += 1;
          if (wallReads <= (options.failWallReads ?? 0)) throw new Error("walls unavailable");
          const docs = (options.walls ?? [makeWall("fresh", 0)])
            .map(({publishedDaysAgo, ...data}) => ({...data, id: data.id, publishedMs: NOW - publishedDaysAgo * DAY}))
            .filter(({publishedMs}) => filters.every(([op, bound]) => op === ">" ? publishedMs > bound : publishedMs <= bound))
            .sort((a, b) => b.publishedMs - a.publishedMs)
            .map(({publishedMs, ...data}) => ({id: data.id,
              data: () => ({...data, publishedAt: admin.firestore.Timestamp.fromMillis(publishedMs)})}));
          return {docs};
        },
      };
      return query as unknown as ReturnType<typeof firestore.collection>;
    }
    if (name.endsWith("/blockedUsers")) {
      const uid = name.split("/")[1];
      const ids = options.blocked?.[uid] ?? [];
      return {get: async () => {
        if (options.failBlockedReads?.includes(uid)) throw new Error("blocked list unavailable");
        return {docs: ids.map((id) => ({id}))};
      }} as unknown as ReturnType<typeof firestore.collection>;
    }
    assert.equal(name, "usersv2");
    const usersCollection = {
      where(field: string, op: string, value: unknown) {
        const filters: Array<[string, string, unknown]> = [[field, op, value]];
        let cursor: MockDoc | undefined;
        let pageSize = Number.POSITIVE_INFINITY;
        const query = {} as MockQuery;
        Object.assign(query, {
          where(nextField: string, nextOp: string, nextValue: unknown) {
            filters.push([nextField, nextOp, nextValue]);
            return query;
          },
          orderBy: () => query,
          startAfter: (after: MockDoc) => {
            cursor = after;
            return query;
          },
          limit: (count: number) => {
            pageSize = count;
            return query;
          },
          async get() {
            const eligible = users.filter((user) => filters.every(([f, operator, bound]) => matches(user, f, operator, bound)))
              .sort((a, b) => openMs(a) - openMs(b) || a.id.localeCompare(b.id))
              .filter((user) => {
                if (!cursor) return true;
                const cursorTime = openMs(cursor.data());
                const userTime = openMs(user);
                return userTime > cursorTime || (userTime === cursorTime && user.id.localeCompare(cursor.id) > 0);
              });
            const docs = eligible.slice(0, pageSize).map(snapshot);
            return {docs, size: docs.length, empty: docs.length === 0};
          },
        });
        return query;
      },
    };
    return usersCollection as unknown as ReturnType<typeof firestore.collection>;
  };

  Object.defineProperty(firestore, "collection", {configurable: true, value: collection});
  Object.defineProperty(firestore, "doc", {
    configurable: true,
    value: (path: string) => ({get: async () => {
      const uid = path.split("/")[1];
      const changedActivity = options.activityChanges?.[uid];
      const current = state.get(uid);
      if (changedActivity !== undefined && current) {
        state.set(uid, {...current, lastAppOpenAt: admin.firestore.Timestamp.fromMillis(NOW - changedActivity * DAY)});
      }
      const changedOffset = options.offsetChanges?.[uid];
      if (changedOffset !== undefined && current) {
        state.set(uid, {...(state.get(uid) ?? current), appOpenTimezoneOffsetMinutes: changedOffset});
      }
      const changedDedupe = options.dedupeChanges?.[uid];
      if (changedDedupe && current) state.set(uid, {...(state.get(uid) ?? current), winBack: changedDedupe});
      const session = options.sessions?.[uid] ?? {};
      const fcmToken = options.token ?? session.fcmToken ?? `session-${uid}`;
      return {data: () => ({
        fcmToken,
        fcmTokenBindingVersion: 1,
        fcmTokenBindingToken: fcmToken,
        ...session,
      })};
    }}),
  });
  Object.defineProperty(remoteConfig, "getTemplate", {configurable: true, value: async () => ({parameters: {}})});
  Object.defineProperty(messaging, "send", {
    configurable: true,
    value: async (message: admin.messaging.Message) => {
      sent.push(message);
      if (options.failSend) throw new Error("FCM unavailable");
      return `message-${sent.length}`;
    },
  });
  for (const name of ["info", "warn", "error"] as const) {
    Object.defineProperty(logger, name, {configurable: true, value: () => undefined});
  }
  Date.now = () => options.clock ?? NOW;
  try {
    const run = sendWinBackPushes.run;
    await run({jobName: "win-back-test", scheduleTime: new Date(NOW).toISOString()} satisfies ScheduledEvent);
    return {sent, users: state, collections, wallReads};
  } finally {
    Date.now = dateNow;
    Object.defineProperty(firestore, "collection", {configurable: true, value: firestoreCollection});
    Object.defineProperty(firestore, "doc", {configurable: true, value: firestoreDoc});
    Object.defineProperty(messaging, "send", {configurable: true, value: messagingSend});
    Object.defineProperty(remoteConfig, "getTemplate", {configurable: true, value: getTemplate});
    for (const [name, descriptor] of loggerDescriptors) {
      if (descriptor) Object.defineProperty(logger, name, descriptor);
    }
  }
}

test("job sends bound private-session tokens at each inactivity step and excludes its N+2 boundary", async () => {
  const users = WIN_BACK_STEPS.flatMap((step) => [
    makeUser(`exact-${step}`, step),
    makeUser(`missed-${step}`, step + 1.5),
    makeUser(`boundary-${step}`, step + 2),
  ]);
  const {sent} = await runJob(users);
  assert.equal(sent.length, WIN_BACK_STEPS.length * 2);
  const tokens = new Set(sent.map(messageToken));
  for (const step of WIN_BACK_STEPS) {
    assert.ok(tokens.has(`session-exact-${step}`));
    assert.ok(tokens.has(`session-missed-${step}`));
    assert.ok(!tokens.has(`session-boundary-${step}`));
  }
});

test("job sends the feed push on the recommendations channel", async () => {
  const {sent} = await runJob([makeUser("authoritative", 7.5, {uid: "wrong-uid"})]);
  assert.equal(sent.length, 1);
  assert.equal(messageToken(sent[0]), "session-authoritative");
  assert.equal(sent[0].data?.route, "home");
  assert.equal(sent[0].data?.push_kind, "win_back");
  assert.equal(sent[0].data?.step, "7");
  assert.equal(sent[0].data?.channel_id, "recommendations");
  assert.equal(sent[0].android?.notification?.channelId, "recommendations");
  assert.equal(sent[0].android?.notification?.tag, "win_back_7");
  assert.equal(sent[0].notification?.title, "Your feed has new walls");
});

test("each step opens the screen its copy names", async () => {
  const {sent} = await runJob([
    makeUser("week", 7.5),
    makeUser("fortnight", 14.5),
    makeUser("month", 30.5),
    makeUser("two-months", 60.5),
  ], {wall: true});
  const byToken = new Map(sent.map((message) => [messageToken(message), message]));
  assert.equal(byToken.get("session-week")?.data?.route, "home");
  assert.equal(byToken.get("session-fortnight")?.data?.route, "home");
  assert.equal(byToken.get("session-fortnight")?.notification?.title, "New walls are waiting");
  assert.equal(byToken.get("session-month")?.data?.route, "ai");
  assert.equal(byToken.get("session-month")?.data?.step, "30");
  assert.equal(byToken.get("session-month")?.notification?.title, "New AI styles to try");
  assert.equal(byToken.get("session-two-months")?.data?.route, "wall_of_the_day");
  assert.equal(byToken.get("session-two-months")?.data?.wall_id, "wall-1");
  assert.equal(byToken.get("session-two-months")?.data?.imageUrl, "https://image");
  assert.equal(byToken.get("session-two-months")?.notification?.title, "Prism misses you");
  assert.equal(byToken.get("session-week")?.data?.wall_id, undefined);
});

test("a user outside this slot's evening offset is not queried", async () => {
  const {sent} = await runJob([
    makeUser("here", 7.5),
    makeUser("elsewhere", 7.5, {appOpenTimezoneOffsetMinutes: EVENING === 0 ? 15 : 0}),
  ]);
  assert.deepEqual(sent.map(messageToken).sort(), expectedTokens(["session-here"]));
});

test("a late run still uses its scheduled slot", async () => {
  const {sent} = await runJob([makeUser("late", 7.5)], {clock: NOW + 30 * MIN});
  assert.equal(sent.length, 1);
  assert.deepEqual(sent.map(messageToken).sort(), expectedTokens(["session-late"]));
});

test("activity that changes after the query is rechecked before sending", async () => {
  const {sent, users} = await runJob([makeUser("returned", 7.5)], {activityChanges: {returned: 0}});
  assert.equal(sent.length, 0);
  assert.equal(users.get("returned")?.winBack, undefined);
});

test("a dedupe stamp that changes after the query is rechecked before sending", async () => {
  const openAt = admin.firestore.Timestamp.fromMillis(NOW - 7.5 * DAY);
  const {sent, users} = await runJob([makeUser("already-sent", 7.5)], {
    dedupeChanges: {"already-sent": {step: 7, openAt}},
  });
  assert.equal(sent.length, 0);
  assert.equal(users.get("already-sent")?.winBack?.step, 7);
});

test("a timezone offset that changes after the query is rechecked before sending", async () => {
  const changedOffset = EVENING === 0 ? 15 : 0;
  const {sent, users} = await runJob([makeUser("changed-zone", 7.5)], {
    offsetChanges: {"changed-zone": changedOffset},
  });
  assert.equal(sent.length, 0);
  assert.equal(users.get("changed-zone")?.appOpenTimezoneOffsetMinutes, changedOffset);
});

test("job also pushes to the stored token with the same collapse key", async () => {
  const {sent} = await runJob([makeUser("tokened", 7.5)], {token: "tok-1"});
  assert.equal(sent.length, 1);
  assert.equal(messageToken(sent[0]), "tok-1");
  assert.equal(sent[0].android?.notification?.tag, "win_back_7");
});

test("fresh activity, day 5, deleted users and logged-out users are skipped", async () => {
  const {sent} = await runJob([
    makeUser("today", 0.2),
    makeUser("yesterday", 1.9),
    makeUser("day5", 5),
    makeUser("deleted", 7.5, {deleted: true}),
    makeUser("logged-out", 7.5, {loggedIn: false}),
  ]);
  assert.equal(sent.length, 0);
});

test("completed sends dedupe reruns", async () => {
  const first = await runJob([makeUser("same", 7.5)]);
  assert.equal(first.sent.length, 1);
  const again = await runJob([...first.users.values()]);
  assert.equal(again.sent.length, 0);
});

test("failed FCM does not leave a completed stamp", async () => {
  const failed = await runJob([makeUser("retry", 7.5)], {failSend: true});
  assert.equal(failed.sent.length, 1);
  const user = failed.users.get("retry");
  assert.ok(user);
  assert.equal(user.winBack?.step, undefined);
  const retry = await runJob([...failed.users.values()]);
  assert.equal(retry.sent.length, 1);
});

test("varied timestamp pages with ties do not skip users after the 300-document boundary", async () => {
  const users = Array.from({length: 307}, (_, i) => makeUser(
    `page-${String(999 - i).padStart(3, "0")}`,
    7.2 + (i % 6) * 0.1,
  ));
  const {sent} = await runJob(users);
  assert.equal(sent.length, 307);
  assert.equal(new Set(sent.map(messageToken)).size, 307);
});

test("freshly missing or malformed last opens are skipped", async () => {
  const {sent} = await runJob([
    makeUser("missing-open", 7.5, {lastAppOpenAt: undefined}),
    makeUser("wrong-open", 7.5, {lastAppOpenAt: "not-a-timestamp"}),
  ]);
  assert.equal(sent.length, 0);
});

test("malformed completed dedupe timestamps do not crash or suppress an eligible user", async () => {
  const {sent} = await runJob([makeUser("bad-dedupe", 7.5, {
    winBack: {step: 60, openAt: {toMillis: "not-a-function"}},
  })]);
  assert.equal(sent.length, 1);
});

test("an old streak-claim stamp does not block a last-open sequence", async () => {
  const openAt = admin.firestore.Timestamp.fromMillis(NOW - 7.5 * DAY);
  const {sent} = await runJob([makeUser("legacy", 7.5, {
    lastAppOpenAt: openAt,
    winBack: {step: 60, claimAt: openAt},
  })]);
  assert.equal(sent.length, 1);
});

test("the recipient document id selects the private token, not an email prefix or profile uid", async () => {
  const {sent} = await runJob([
    makeUser("uid-only", 7.5, {email: "###@example.com"}),
    makeUser("doc-uid", 7.5, {uid: "wrong", email: "Alice@example.com"}),
  ]);
  assert.deepEqual(sent.map(messageToken).sort(), expectedTokens(["session-doc-uid", "session-uid-only"]));
});

test("day 60 carries the current wall and a shorter step writes no inbox doc", async () => {
  const withWall = await runJob([makeUser("wall", 60.5)], {wall: true});
  assert.equal(withWall.sent[0].data?.route, "wall_of_the_day");
  assert.equal(withWall.sent[0].data?.wall_id, "wall-1");
  assert.equal(withWall.sent[0].data?.channel_id, "recommendations");
  assert.equal(withWall.sent[0].data?.imageUrl, "https://image");

  const fallback = await runJob([makeUser("fallback", 7.5)]);
  assert.equal(fallback.sent[0].data?.route, "home");
  assert.equal(fallback.sent[0].data?.channel_id, "recommendations");
  assert.equal(fallback.sent[0].data?.wall_id, undefined);
  assert.equal(fallback.sent[0].data?.imageUrl, undefined);
  assert.ok(!fallback.collections.includes("notifications"));
  assert.ok(!fallback.collections.includes("wall_of_the_day"));
});

test("failed later-step delivery preserves the earlier completed stamp", async () => {
  const openAt = admin.firestore.Timestamp.fromMillis(NOW - 7.5 * DAY);
  const sentAt = admin.firestore.Timestamp.fromMillis(NOW - DAY);
  const failed = await runJob([makeUser("later-step", 7.5, {
    winBack: {step: 3, openAt, sentAt},
  })], {failSend: true});
  const winBack = failed.users.get("later-step")?.winBack;
  assert.equal(winBack?.step, 3);
  assert.equal(winBack?.openAt, openAt);
  assert.equal(winBack?.sentAt, sentAt);
});

test("a user who turned marketing pushes off gets no win-back push and no stamp", async () => {
  const {sent, users} = await runJob([
    makeUser("muted", 7.5),
    makeUser("on", 7.5),
    makeUser("unset", 7.5),
  ], {token: "tok-1", sessions: {muted: {marketingPushes: false}, on: {marketingPushes: true}}});
  assert.deepEqual(
    sent.map(messageToken).filter(Boolean).sort(),
    expectedTokens(["tok-1", "tok-1"]),
  );
  assert.equal(sent.length, 2);
  assert.equal(users.get("muted")?.winBack, undefined);
});

test("empty and unbound private tokens are skipped without a completion stamp", async () => {
  const {sent, users} = await runJob([
    makeUser("empty", 7.5),
    makeUser("unbound", 7.5),
  ], {sessions: {
    empty: {fcmToken: ""},
    unbound: {fcmToken: "unbound-token", fcmTokenBindingToken: undefined},
  }});
  assert.equal(sent.length, 0);
  assert.equal(users.get("empty")?.winBack, undefined);
  assert.equal(users.get("unbound")?.winBack, undefined);
});

test("new-walls steps carry feed latest; AI and wall-of-the-day steps carry no feed key", async () => {
  const {sent} = await runJob([
    makeUser("feed-week", 7.5),
    makeUser("feed-fortnight", 14.5),
    makeUser("feed-month", 30.5),
    makeUser("feed-two-months", 60.5),
  ]);
  const byToken = new Map(sent.map((message) => [messageToken(message), message]));
  assert.equal(byToken.get("session-feed-week")?.data?.feed, "latest");
  assert.equal(byToken.get("session-feed-fortnight")?.data?.feed, "latest");
  assert.equal(byToken.get("session-feed-month")?.data?.feed, undefined);
  assert.equal(byToken.get("session-feed-two-months")?.data?.feed, undefined);
  assert.ok(!("feed" in (byToken.get("session-feed-month")?.data ?? {})));
  assert.ok(!("feed" in (byToken.get("session-feed-two-months")?.data ?? {})));
});

const NATURE_AND_CARS = ["Nature", "Vehicles", "Fashion"];

test("day 2 names the picked interests with new walls and opens the busiest one", async () => {
  const {sent, users} = await runJob([makeUser("new", 2.5, {interestCategories: NATURE_AND_CARS})], {walls: [
    makeWall("anime", 0.1, {category: "Anime"}),
    makeWall("nature", 0.5),
    makeWall("car-new", 1, {category: "Cars"}),
    makeWall("car-old", 2, {category: "Cars"}),
  ]});
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].notification, {title: "New walls are waiting", body: "Cars · Nature"});
  assert.equal(sent[0].data?.url, "https://prismwalls.com/category/Cars");
  assert.equal(sent[0].data?.route, "home");
  assert.equal(sent[0].data?.feed, "latest");
  assert.equal(sent[0].data?.imageUrl, thumbOf("car-new"));
  assert.equal(sent[0].data?.step, "2");
  assert.equal(sent[0].data?.push_kind, "win_back");
  assert.equal(sent[0].data?.channel_id, "recommendations");
  assert.equal(users.get("new")?.winBack?.step, 2);
});

test("every built-in onboarding interest with a wall category reaches that category", async () => {
  const expected: Record<string, string> = {
    "Space": "Space", "Scenery": "Landscape", "Vehicles": "Cars", "Anime": "Anime", "Nature": "Nature",
    "Abstract": "Abstract", "Gradients": "Gradient", "Clouds": "Nature", "Flowers": "Flowers", "City": "Architecture",
    "Architecture": "Architecture", "Under the Sea": "Ocean", "Robots": "Cyberpunk", "3D Renders": "3D Render",
    "Tech": "Cyberpunk", "Gaming": "Gaming",
  };
  for (const [interest, category] of Object.entries(expected)) {
    const {sent} = await runJob([makeUser("picker", 2.5, {interestCategories: [interest]})],
      {walls: [makeWall("match", 1, {category}), makeWall("other", 0.5, {category: "General"})]});
    assert.equal(sent[0]?.notification?.body, category, interest);
    // Builds before 3.20.0 have no Gaming page and would show another category, so that push opens Latest.
    assert.equal(sent[0]?.data?.url,
      category === "Gaming" ? undefined : `https://prismwalls.com/category/${encodeURIComponent(category)}`, interest);
    assert.equal(sent[0]?.data?.feed, "latest", interest);
  }
});

test("day 2 names at most 3 interests", async () => {
  const picks = ["Nature", "Space", "Anime", "Flowers"];
  const {sent} = await runJob([makeUser("many", 2.5, {interestCategories: picks})],
    {walls: picks.map((category) => makeWall(category.toLowerCase(), 1, {category}))});
  assert.equal(sent[0]?.notification?.body, "Nature · Space · Anime");
});

test("a failed wall read is tried again for the next users, and a good one serves the whole run", async () => {
  const users = Array.from({length: 30}, (_, i) => makeUser(`u${String(i).padStart(2, "0")}`, 2.5));
  const failedOnce = await runJob(users, {failWallReads: 1});
  assert.equal(failedOnce.sent.length, 5);
  assert.equal(failedOnce.wallReads, 2);
  const healthy = await runJob(users);
  assert.equal(healthy.sent.length, 30);
  assert.equal(healthy.wallReads, 1);
});

test("a failed day 2 read stops neither the other users nor the later steps", async () => {
  const early = [makeUser("broken", 2.5), makeUser("fine", 2.5)];
  const one = await runJob(early, {failBlockedReads: ["broken"]});
  assert.deepEqual(one.sent.map(messageToken), ["session-fine"]);
  assert.equal(one.users.get("broken")?.winBack, undefined);
  const all = await runJob([...early, makeUser("week", 7.5)], {failWallReads: 99});
  assert.deepEqual(all.sent.map(messageToken), ["session-week"]);
});

test("day 2 without a matching interest says there are new walls and opens Latest", async () => {
  for (const interestCategories of [undefined, [], ["Fashion"], ["General"], "Nature", [7]]) {
    const {sent} = await runJob([makeUser("open", 2.5, {interestCategories})],
      {walls: [makeWall("general", 1, {category: "General"})]});
    assert.equal(sent.length, 1);
    assert.deepEqual(sent[0].notification,
      {title: "New walls are waiting", body: "Fresh wallpapers landed while you were away."});
    assert.equal(sent[0].data?.feed, "latest");
    assert.equal(sent[0].data?.url, undefined);
    assert.equal(sent[0].data?.imageUrl, thumbOf("general"));
  }
});

test("day 2 sends nothing and leaves no stamp when no new wall can be shown", async () => {
  const hidden: Record<string, Wall[]> = {
    "none": [],
    "published before the last open": [makeWall("old", 2.6)],
    "not public": [makeWall("held", 1, {review: false})],
    "premium collection": [makeWall("premium", 1, {collections: ["space"]})],
    "sold for coins": [makeWall("priced", 1, {creatorPrice: 50})],
    "reserved for a Drop": [makeWall("drop", 1, {dropReserved: true})],
    "hidden in the app until anime is turned on": [makeWall("anime", 1, {tags: ["Sky", " Anime "]})],
    "blocked creator": [makeWall("blocked", 1, {creatorUid: "blocked-creator"})],
  };
  for (const [reason, walls] of Object.entries(hidden)) {
    const {sent, users} = await runJob([makeUser("quiet", 2.5, {interestCategories: ["Nature"]})],
      {walls, blocked: {quiet: ["blocked-creator"]}});
    assert.equal(sent.length, 0, reason);
    assert.equal(users.get("quiet")?.winBack, undefined, reason);
  }
});

test("day 2 respects the Recommendations switch, a missing token and an open during the run", async () => {
  const {sent} = await runJob([makeUser("muted", 2.5), makeUser("no-token", 2.5), makeUser("returned", 2.5)], {
    sessions: {"muted": {marketingPushes: false}, "no-token": {fcmToken: ""}},
    activityChanges: {returned: 0},
  });
  assert.equal(sent.length, 0);
});

test("one absence gets day 2 once and then day 7", async () => {
  const first = await runJob([makeUser("away", 2.5)]);
  assert.equal(first.sent.length, 1);
  const again = await runJob([...first.users.values()]);
  assert.equal(again.sent.length, 0);
  const openAt = admin.firestore.Timestamp.fromMillis(NOW - 7.5 * DAY);
  const later = await runJob([makeUser("away", 7.5, {lastAppOpenAt: openAt,
    winBack: {step: 2, openAt, sentAt: admin.firestore.Timestamp.fromMillis(NOW - 5 * DAY)}})]);
  assert.deepEqual(later.sent.map((message) => message.data?.step), ["7"]);
});

test("a person who opens every few days gets the early push at most once in 7 days", async () => {
  const winBack = (sentDaysAgo: number) => ({step: 2, openAt: admin.firestore.Timestamp.fromMillis(NOW - 9 * DAY),
    sentAt: admin.firestore.Timestamp.fromMillis(NOW - sentDaysAgo * DAY)});
  const {sent} = await runJob([
    makeUser("recent", 2.5, {winBack: winBack(4)}),
    makeUser("due", 2.5, {winBack: winBack(8)}),
  ]);
  assert.deepEqual(sent.map(messageToken), ["session-due"]);
});

test("day 2 uses only copy keys that shipped builds have", async () => {
  const localized = {sessions: {picks: {notificationLocalizationVersion: 1, notificationLocalizationToken: "session-picks"},
    none: {notificationLocalizationVersion: 1, notificationLocalizationToken: "session-none"}}};
  const {sent} = await runJob([
    makeUser("picks", 2.5, {interestCategories: ["Nature"]}),
    makeUser("none", 2.5),
  ], localized);
  const alertOf = (token: string) => sent.find((message) => messageToken(message) === token)?.apns?.payload?.aps.alert;
  assert.deepEqual(alertOf("session-picks"), {titleLocKey: "notif_push_win_back14_title",
    locKey: "notif_push_wotd_for_audience_body", locArgs: ["Nature"]});
  assert.deepEqual(alertOf("session-none"), {titleLocKey: "notif_push_win_back14_title",
    locKey: "notif_push_win_back7_body"});
});

test("empty run starts all first-page bucket queries in parallel and propagates a failed query", async (t) => {
  const firestore = admin.firestore();
  const loggerDescriptors = ["info", "warn", "error"].map((name) => [name,
    Object.getOwnPropertyDescriptor(logger, name)] as const);
  for (const name of ["info", "warn", "error"] as const) {
    Object.defineProperty(logger, name, {configurable: true, value: () => undefined});
  }
  t.after(() => {
    for (const [name, descriptor] of loggerDescriptors) {
      if (descriptor) Object.defineProperty(logger, name, descriptor);
    }
  });
  let slotWithTwoOffsets = "";
  for (let slot = 0; slot < 96; slot++) {
    const ms = Date.UTC(2026, 11, 25, 0, slot * 15);
    if (offsetsAtEveningLocal(ms).length === 2) {
      slotWithTwoOffsets = new Date(ms).toISOString();
      break;
    }
  }
  assert.ok(slotWithTwoOffsets);
  let inFlight = 0;
  let peakInFlight = 0;
  let queries = 0;
  let failAt = 0;
  t.mock.method(firestore, "collection", (name: string) => {
    assert.equal(name, "usersv2");
    const q = {
      where: () => q,
      orderBy: () => q,
      startAfter: () => q,
      limit: () => q,
      get: async () => {
        const index = ++queries;
        inFlight++;
        peakInFlight = Math.max(peakInFlight, inFlight);
        await new Promise((resolve) => setTimeout(resolve, 15));
        inFlight--;
        if (failAt === index) throw new Error("query failed");
        return {docs: [], size: 0, empty: true};
      },
    };
    return q;
  });

  await sendWinBackPushes.run({jobName: "win-back-parallel", scheduleTime: slotWithTwoOffsets} satisfies ScheduledEvent);
  assert.equal(queries, 10);
  assert.equal(peakInFlight, 10, "all 10 first-page queries should run concurrently");

  queries = 0;
  failAt = 4;
  await assert.rejects(
    async () => sendWinBackPushes.run({jobName: "win-back-fail", scheduleTime: slotWithTwoOffsets} satisfies ScheduledEvent),
    /query failed/,
  );
});
