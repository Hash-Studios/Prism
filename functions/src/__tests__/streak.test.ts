import assert from "node:assert/strict";
import test, {beforeEach, mock} from "node:test";
import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {db} from "../common";
import {DEFAULT_ECONOMY, ECONOMY_CONFIG_DOC, resetEconomyCache, weekKey} from "../economy";
import {installFakeDb} from "./fakeDb";

import {
  claimDailyStreak,
  dayGap,
  isStreakAlive,
  localDateKeyFromUtc,
  pickFcmToken,
  planStreakClaim,
  resolveTimezoneOffset,
  sendStreakReminders,
  shouldRelockTimezone,
  streakMilestone,
} from "../streak";

// No economy config doc: the claim runs on DEFAULT_ECONOMY.
const realDoc = db.doc.bind(db);
mock.method(db, "doc", (path: string) =>
  path === ECONOMY_CONFIG_DOC ? {get: async () => ({exists: false, data: (): undefined => undefined})} : realDoc(path));
beforeEach(() => resetEconomyCache());

test("streak reminders only use the private session token", () => {
  assert.equal(pickFcmToken("session-token", "legacy-token"), "session-token");
  assert.equal(pickFcmToken(undefined, "legacy-token"), "");
  assert.equal(pickFcmToken(undefined, undefined), "");
});

test("streak timezone is fixed after first use", () => {
  assert.equal(resolveTimezoneOffset(undefined, 330), 330);
  assert.equal(resolveTimezoneOffset(330, 330), 330);
  assert.equal(resolveTimezoneOffset(330, -720), 330);
});

const st = (o: Partial<Parameters<typeof planStreakClaim>[0]> = {}) => ({
  lastKey: "2026-01-01",
  streakDay: 3,
  streakCount: 3,
  streakBest: 3,
  freezes: 0,
  ...o,
});

test("dayGap crosses month, year and leap boundaries", () => {
  assert.equal(dayGap("2024-02-28", "2024-03-01"), 2);
  assert.equal(dayGap("2025-12-31", "2026-01-01"), 1);
});

test("impossible and unparseable legacy dates reset without using freezes", () => {
  for (const lastKey of ["garbage", "2026-02-30", "2026-00-01", "2026-01-00", "2026-13-01"]) {
    assert.equal(Number.isNaN(dayGap(lastKey, "2026-03-03")), true);
    assert.equal(isStreakAlive(lastKey, "2026-03-03", 2), false);
    const plan = planStreakClaim(st({lastKey, freezes: 2}), "2026-03-03", false);
    assert.equal(plan.count, 1);
    assert.equal(plan.streakBroken, true);
    assert.equal(plan.freezesUsed, 0);
    assert.equal(plan.freezesLeft, 2);
  }
});

test("a retried claim that another call already committed returns no reward", async (t) => {
  const today = localDateKeyFromUtc(new Date(), 330);
  const yesterday = localDateKeyFromUtc(new Date(Date.now() - 86_400_000), 330);
  const attempts = [
    {coins: 100, premium: true, coinState: {lastDailyClaimDate: yesterday, streakDay: 6, streakCount: 6}},
    {coins: 175, premium: true, xp: 1000, coinState: {lastDailyClaimDate: today, streakDay: 7, streakCount: 7}},
  ];
  const committedLedger: unknown[] = [];
  t.mock.method(db, "runTransaction", async (callback: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
    for (let attempt = 0; attempt < attempts.length; attempt++) {
      await callback({
        get: async () => ({exists: true, data: () => attempts[attempt]}),
        update: () => undefined,
        set: (_ref: unknown, data: unknown) => {
          if (attempt === attempts.length - 1) committedLedger.push(data);
        },
      } as unknown as admin.firestore.Transaction);
    }
  });
  const result = await claimDailyStreak.run({
    auth: {uid: "user-1"}, data: {timezoneOffsetMinutes: 330, reminderEnabled: false},
  } as Parameters<typeof claimDailyStreak.run>[0]);
  assert.equal(result.claimed, false);
  assert.equal(result.alreadyClaimedToday, true);
  assert.equal(result.totalReward, 0);
  assert.equal(result.dailyReward, 0);
  assert.equal(result.streakBonusReward, 0);
  assert.equal(result.proBonusReward, 0);
  assert.equal(result.milestone, null);
  assert.equal(result.newBalance, 175);
  assert.equal(result.xpAwarded, 0);
  assert.equal(result.xp, 1000);
  assert.deepEqual(committedLedger, []);
});

test("claim validates supplied inputs before reading the user", async (t) => {
  t.mock.method(db, "runTransaction", () => {
    throw new Error("must not read Firestore");
  });
  for (const data of [
    {timezoneOffsetMinutes: "330"}, {timezoneOffsetMinutes: 330.5},
    {timezoneOffsetMinutes: -721}, {timezoneOffsetMinutes: 841}, {timezoneOffsetMinutes: null},
    {reminderEnabled: "false"}, {reminderEnabled: 1}, {reminderEnabled: null},
  ]) {
    await assert.rejects(() => claimDailyStreak.run({
      auth: {uid: "user-1"}, data,
    } as unknown as Parameters<typeof claimDailyStreak.run>[0]), {code: "invalid-argument"});
  }
});

for (const migrating of [false, true]) {
  test(`client-written timezone cannot grant another reward${migrating ? " during legacy backfill" : ""}`, async (t) => {
    const now = new Date();
    const lastKey = localDateKeyFromUtc(now, -720);
    let storedState: Record<string, unknown> = {};
    t.mock.method(db, "runTransaction", async (callback: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
      await callback({
        get: async () => ({exists: true, data: () => ({coins: 100, coinState: {
          lastDailyClaimDate: lastKey,
          streakDay: 3,
          streakCount: 3,
          streakTimezoneOffsetMinutes: 840,
          ...(!migrating ? {streakClaimTimezoneOffsetMinutes: -720} : {}),
          streakLastClaimServerAt: admin.firestore.Timestamp.fromDate(now),
        }})}),
        update: (_ref: unknown, data: {coinState: Record<string, unknown>}) => {
          storedState = data.coinState;
        },
        set: () => {
          throw new Error("must not grant coins");
        },
      } as unknown as admin.firestore.Transaction);
    });
    const result = await claimDailyStreak.run({
      auth: {uid: "user-1"}, data: {timezoneOffsetMinutes: 840, reminderEnabled: false},
    } as Parameters<typeof claimDailyStreak.run>[0]);
    assert.equal(result.claimed, false);
    assert.equal(result.totalReward, 0);
    assert.equal(result.newBalance, 100);
    assert.equal(result.timezoneOffsetMinutes, migrating ? 840 : -720);
    assert.equal(storedState.streakClaimTimezoneOffsetMinutes, migrating ? 840 : -720);
    assert.equal(storedState.lastDailyClaimDate, result.todayLocalKey);
  });
}

test("reminders use the server-owned timezone after the client changes the legacy field", async (t) => {
  const today = localDateKeyFromUtc(new Date(), -720);
  const updates: Record<string, unknown>[] = [];
  const userDoc = {
    data: () => ({email: "", coinState: {
      streakDay: 3,
      streakCount: 3,
      streakFreezes: 0,
      lastDailyClaimDate: today,
      streakTimezoneOffsetMinutes: 840,
      streakClaimTimezoneOffsetMinutes: -720,
    }}),
    ref: {update: async (data: Record<string, unknown>) => updates.push(data)},
  };
  const query = {
    where: () => query,
    orderBy: () => query,
    limit: () => query,
    get: async () => ({empty: false, size: 1, docs: [userDoc]}),
  };
  t.mock.method(db, "collection", () => query);
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(updates.length, 1);
  const next = updates[0]["coinState.streakReminderNextAtUtc"] as admin.firestore.Timestamp;
  const localNext = new Date(next.toMillis() - 720 * 60_000);
  assert.equal(localNext.getUTCHours(), 20);
  assert.equal(dayGap(today, localDateKeyFromUtc(next.toDate(), -720)), 1);
});

test("local day key flips at the offset boundary", () => {
  assert.notEqual(
    localDateKeyFromUtc(new Date("2026-01-01T18:29:59Z"), 330),
    localDateKeyFromUtc(new Date("2026-01-01T18:30:00Z"), 330),
  );
  assert.notEqual(
    localDateKeyFromUtc(new Date("2026-01-01T11:59:59Z"), -720),
    localDateKeyFromUtc(new Date("2026-01-01T12:00:00Z"), -720),
  );
});

test("gap 1 continues; count 7 to 8 wraps to cycle day 1 with the base reward", () => {
  const p = planStreakClaim(st({streakCount: 7, streakDay: 7, lastKey: "2026-01-01"}), "2026-01-02", false);
  assert.equal(p.count, 8);
  assert.equal(p.cycleDay, 1);
  assert.equal(p.dailyReward, 3);
  assert.equal(p.streakBonusReward, 0);
  assert.equal(p.freezesUsed, 0);
});

test("days 1 to 6 pay the config table, no chest; Pro gets ceil(x 1.5)", () => {
  const expected = [3, 3, 5, 5, 8, 8];
  for (let day = 1; day <= 6; day++) {
    const s = st({streakCount: day - 1 || 0, streakDay: day - 1, lastKey: day === 1 ? "" : "2026-01-01"});
    const p = planStreakClaim(s, "2026-01-02", false);
    assert.equal(p.cycleDay, day);
    assert.equal(p.dailyReward, expected[day - 1]);
    assert.equal(p.streakBonusReward, 0);
    assert.equal(p.proBonusReward, 0);
    const pro = planStreakClaim(s, "2026-01-02", true);
    assert.equal(pro.dailyReward + pro.proBonusReward, Math.ceil(expected[day - 1] * 1.5));
  }
});

test("count 14 pays day 7: 10 plus a chest in [15, 40]; Pro gets ceil((daily + chest) x 1.5)", () => {
  const s = st({streakCount: 13, streakDay: 6});
  const low = planStreakClaim(s, "2026-01-02", false, DEFAULT_ECONOMY.award, () => 0);
  assert.equal(low.cycleDay, 7);
  assert.equal(low.dailyReward, 10);
  assert.equal(low.streakBonusReward, 15);
  assert.equal(low.proBonusReward, 0);
  const high = planStreakClaim(s, "2026-01-02", false, DEFAULT_ECONOMY.award, () => 0.9999);
  assert.equal(high.streakBonusReward, 40);
  for (let i = 0; i < 200; i++) {
    const chest = planStreakClaim(s, "2026-01-02", false).streakBonusReward;
    assert.ok(chest >= 15 && chest <= 40, String(chest));
  }
  const pro = planStreakClaim(s, "2026-01-02", true, DEFAULT_ECONOMY.award, () => 0);
  assert.equal(pro.streakBonusReward, 15);
  assert.equal(pro.dailyReward + pro.streakBonusReward + pro.proBonusReward, Math.ceil(25 * 1.5));
  assert.equal(pro.proBonusReward, 13);
});

test("planStreakClaim reads the table, chest range and multiplier it is given", () => {
  const award = {...DEFAULT_ECONOMY.award, streakDaily: [1, 2, 3, 4, 5, 6, 7], streakChestMin: 2, streakChestMax: 2,
    proStreakMultiplier: 2};
  const p = planStreakClaim(st({streakCount: 6, streakDay: 6}), "2026-01-02", true, award);
  assert.equal(p.dailyReward, 7);
  assert.equal(p.streakBonusReward, 2);
  assert.equal(p.proBonusReward, 9);
});

test("gap 2 with 1 freeze saves the streak and pays nothing for the missed day", () => {
  const p = planStreakClaim(st({freezes: 1}), "2026-01-03", false);
  assert.equal(p.count, 4);
  assert.equal(p.freezesUsed, 1);
  assert.equal(p.freezesLeft, 0);
  assert.equal(p.streakBroken, false);
  assert.equal(p.dailyReward, 5);
  assert.equal(p.cycleDay, 4);
});

test("gap 3 with 1 freeze resets to 1 and keeps the freeze", () => {
  const p = planStreakClaim(st({freezes: 1}), "2026-01-04", false);
  assert.equal(p.count, 1);
  assert.equal(p.freezesUsed, 0);
  assert.equal(p.freezesLeft, 1);
  assert.equal(p.streakBroken, true);
});

test("gap 3 with 2 freezes saves and uses 2", () => {
  const p = planStreakClaim(st({freezes: 2}), "2026-01-04", false);
  assert.equal(p.count, 4);
  assert.equal(p.freezesUsed, 2);
  assert.equal(p.freezesLeft, 0);
});

test("gap <= 0 is already claimed with no reward", () => {
  for (const today of ["2026-01-01", "2025-12-31"]) {
    const p = planStreakClaim(st({freezes: 1}), today, true);
    assert.equal(p.alreadyClaimed, true);
    assert.equal(p.dailyReward + p.streakBonusReward + p.proBonusReward, 0);
    assert.equal(p.streakBroken, false);
    assert.equal(p.freezesLeft, 1);
  }
});

test("legacy state derives streakCount from streakDay and streakBest is the max", () => {
  const p = planStreakClaim({lastKey: "2026-01-01", streakDay: 5, freezes: 0}, "2026-01-02", false);
  assert.equal(p.previousCount, 5);
  assert.equal(p.count, 6);
  assert.equal(p.best, 6);
  const q = planStreakClaim(st({streakBest: 40, streakCount: 3}), "2026-01-02", false);
  assert.equal(q.best, 40);
});

test("first claim with no last key starts at 1", () => {
  const p = planStreakClaim(st({lastKey: "", streakCount: 0, streakDay: 0}), "2026-01-02", false);
  assert.equal(p.count, 1);
  assert.equal(p.streakBroken, false);
});

test("isStreakAlive honours freezes", () => {
  assert.equal(isStreakAlive("2026-01-01", "2026-01-02", 0), true);
  assert.equal(isStreakAlive("2026-01-01", "2026-01-03", 0), false);
  assert.equal(isStreakAlive("2026-01-01", "2026-01-03", 1), true);
  assert.equal(isStreakAlive("", "2026-01-03", 2), false);
});

test("milestone only at 7, 30, 100, 365; week completes on cycle day 7", () => {
  for (const n of [7, 30, 100, 365]) assert.equal(streakMilestone(n), n);
  for (const n of [1, 6, 8, 29, 31, 364]) assert.equal(streakMilestone(n), null);
  const p = planStreakClaim(st({streakCount: 6, streakDay: 6}), "2026-01-02", false);
  assert.equal(p.cycleDay === 7, true);
  assert.equal(planStreakClaim(st(), "2026-01-02", false).cycleDay === 7, false);
});

test("planStreakClaim: a doc with no streak to protect never burns freezes", () => {
  const plan = planStreakClaim(
    st({lastKey: "2026-01-01", streakDay: 0, streakCount: 0, freezes: 2}),
    "2026-01-03",
    false,
  );
  assert.equal(plan.count, 1);
  assert.equal(plan.freezesUsed, 0);
  assert.equal(plan.freezesLeft, 2);
});

test("a signed-out user gets no streak reminder and the stored token is not read", async (t) => {
  const yesterday = localDateKeyFromUtc(new Date(Date.now() - 86_400_000), 0);
  const updates: Record<string, unknown>[] = [];
  let tokenReads = 0;
  const userDoc = {
    data: () => ({email: "sam@example.com", loggedIn: false, coinState: {
      streakDay: 3,
      streakCount: 3,
      streakFreezes: 0,
      lastDailyClaimDate: yesterday,
      streakTimezoneOffsetMinutes: 0,
      streakClaimTimezoneOffsetMinutes: 0,
    }}),
    ref: {
      id: "u1",
      update: async (data: Record<string, unknown>) => updates.push(data),
    },
  };
  t.mock.method(db, "doc", (path: string) => {
    if (String(path).endsWith("/private/session")) tokenReads += 1;
    return {get: async () => ({data: () => ({fcmToken: "stale-token"})})};
  });
  const query = {
    where: () => query,
    orderBy: () => query,
    limit: () => query,
    get: async () => ({empty: false, size: 1, docs: [userDoc]}),
  };
  t.mock.method(db, "collection", () => query);
  const send = t.mock.method(admin.messaging(), "send", async () => "id");
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 0);
  assert.equal(tokenReads, 0);
  assert.equal(updates.length, 1);
  assert.ok(!("coinState.streakReminderLastSentDate" in updates[0]));
  assert.ok(updates[0]["coinState.streakReminderNextAtUtc"] instanceof admin.firestore.Timestamp);
});

test("a signed-out reminder retries after 15 minutes and sends after sign-in", async (t) => {
  const start = new Date("2026-01-02T20:00:00Z");
  t.mock.timers.enable({apis: ["Date"], now: start});
  let loggedIn = false;
  let tokenReads = 0;
  let nextAt = admin.firestore.Timestamp.fromDate(start);
  let lastSentDate = "";
  const state = {
    streakDay: 3,
    streakCount: 3,
    streakFreezes: 0,
    streakReminderEnabled: true,
    lastDailyClaimDate: "2026-01-01",
    streakTimezoneOffsetMinutes: 0,
    streakClaimTimezoneOffsetMinutes: 0,
  };
  const userDoc = {
    data: () => ({email: "sam@example.com", loggedIn, coinState: {
      ...state,
      streakReminderLastSentDate: lastSentDate,
      streakReminderNextAtUtc: nextAt,
    }}),
    ref: {
      id: "u1",
      update: async (updates: Record<string, unknown>) => {
        const updatedNextAt = updates["coinState.streakReminderNextAtUtc"];
        if (updatedNextAt instanceof admin.firestore.Timestamp) nextAt = updatedNextAt;
        const updatedLastSentDate = updates["coinState.streakReminderLastSentDate"];
        if (typeof updatedLastSentDate === "string") lastSentDate = updatedLastSentDate;
      },
    },
  };
  t.mock.method(db, "doc", (path: string) => {
    if (String(path).endsWith("/private/session")) tokenReads += 1;
    return {get: async () => ({data: () => ({
      fcmToken: "session-token",
      fcmTokenBindingVersion: 1,
      fcmTokenBindingToken: "session-token",
    })})};
  });
  const query = {
    where: () => query,
    orderBy: () => query,
    limit: () => query,
    get: async () => {
      const due = nextAt.toMillis() <= Date.now();
      return {empty: !due, size: due ? 1 : 0, docs: due ? [userDoc] : []};
    },
  };
  t.mock.method(db, "collection", (name: string) => name === "usersv2" ? query : {add: async () => undefined});
  mockTransactions(t, [userDoc]);
  const sentMessages: admin.messaging.Message[] = [];
  const send = t.mock.method(admin.messaging(), "send", async (message: admin.messaging.Message) => {
    sentMessages.push(message);
    return "id";
  });

  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 0);
  assert.equal(tokenReads, 0);
  assert.equal(nextAt.toMillis(), start.getTime() + 15 * 60_000);

  t.mock.timers.setTime(start.getTime() + 15 * 60_000);
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 0);
  assert.equal(tokenReads, 0);
  assert.equal(nextAt.toMillis(), start.getTime() + 30 * 60_000);

  loggedIn = true;
  t.mock.timers.setTime(start.getTime() + 30 * 60_000);
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 1);
  assert.equal("token" in sentMessages[0] ? sentMessages[0].token : undefined, "session-token");
  assert.equal(tokenReads, 1);
  assert.equal(lastSentDate, "2026-01-02");
  assert.equal(nextAt.toDate().toISOString(), "2026-01-03T20:00:00.000Z");
});

test("a legacy streak profile without loggedIn gets a bound private-session reminder", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: new Date("2026-01-02T20:00:00Z")});
  const yesterday = "2026-01-01";
  const now = admin.firestore.Timestamp.now();
  const userDoc = {
    data: () => ({email: "legacy@example.com", coinState: {
      streakDay: 3,
      streakCount: 3,
      streakFreezes: 0,
      streakReminderEnabled: true,
      lastDailyClaimDate: yesterday,
      streakTimezoneOffsetMinutes: 0,
      streakClaimTimezoneOffsetMinutes: 0,
      streakReminderNextAtUtc: now,
    }}),
    ref: {
      id: "legacy-user",
      update: async () => undefined,
    },
  };
  t.mock.method(db, "doc", () => ({get: async () => ({data: () => ({
    fcmToken: "session-token",
    fcmTokenBindingVersion: 1,
    fcmTokenBindingToken: "session-token",
  })})}));
  const query = {
    where: () => query,
    orderBy: () => query,
    limit: () => query,
    get: async () => ({empty: false, size: 1, docs: [userDoc]}),
  };
  t.mock.method(db, "collection", (name: string) => name === "usersv2" ? query : {add: async () => undefined});
  mockTransactions(t, [userDoc]);
  const sentMessages: admin.messaging.Message[] = [];
  const send = t.mock.method(admin.messaging(), "send", async (message: admin.messaging.Message) => {
    sentMessages.push(message);
    return "id";
  });

  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 1);
  assert.equal("token" in sentMessages[0] ? sentMessages[0].token : undefined, "session-token");
});

const DAY_MS = 86_400_000;

test("the timezone lock moves only for a different device offset after 24 hours", () => {
  const nowMs = Date.parse("2026-01-10T00:00:00Z");
  const base = {locked: -720, requested: 330, lastClaimAtMs: nowMs - DAY_MS, nowMs};
  assert.equal(shouldRelockTimezone(base), true);
  assert.equal(shouldRelockTimezone({...base, lastClaimAtMs: nowMs - DAY_MS + 1}), false);
  assert.equal(shouldRelockTimezone({...base, requested: -720}), false);
  assert.equal(shouldRelockTimezone({...base, requested: undefined}), false);
  assert.equal(shouldRelockTimezone({...base, locked: undefined}), false);
  assert.equal(shouldRelockTimezone({...base, lastClaimAtMs: undefined}), false);
});

test("a claim re-locks to the new device offset after 24 hours and keeps the streak", async (t) => {
  t.mock.timers.enable({apis: ["Date"], now: new Date("2026-01-03T12:00:00Z")});
  const now = new Date();
  const lastClaimAt = new Date(now.getTime() - 25 * 60 * 60 * 1000);
  let storedState: Record<string, unknown> = {};
  t.mock.method(db, "runTransaction", async (callback: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
    await callback({
      get: async () => ({exists: true, data: () => ({coins: 100, coinState: {
        lastDailyClaimDate: localDateKeyFromUtc(lastClaimAt, -720),
        streakDay: 3,
        streakCount: 3,
        streakTimezoneOffsetMinutes: -720,
        streakClaimTimezoneOffsetMinutes: -720,
        streakLastClaimServerAt: admin.firestore.Timestamp.fromDate(lastClaimAt),
      }})}),
      update: (_ref: unknown, data: {coinState: Record<string, unknown>}) => {
        storedState = data.coinState;
      },
      set: () => undefined,
    } as unknown as admin.firestore.Transaction);
  });
  const result = await claimDailyStreak.run({
    auth: {uid: "user-1"}, data: {timezoneOffsetMinutes: 330, reminderEnabled: false},
  } as Parameters<typeof claimDailyStreak.run>[0]);
  assert.equal(result.timezoneOffsetMinutes, 330);
  assert.equal(storedState.streakClaimTimezoneOffsetMinutes, 330);
  assert.equal(result.claimed, true);
  assert.equal(result.streakCount, 4);
});

async function claimWithStreak(t: test.TestContext, count: number, daysAgo: number): Promise<{
  result: Awaited<ReturnType<typeof claimDailyStreak.run>>;
  state: Record<string, unknown>;
  nowMs: number;
}> {
  const nowMs = Date.now();
  const lastClaimAt = new Date(nowMs - daysAgo * 24 * 60 * 60 * 1000);
  let state: Record<string, unknown> = {};
  t.mock.method(db, "runTransaction", async (callback: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
    await callback({
      get: async () => ({exists: true, data: () => ({coins: 100, coinState: {
        lastDailyClaimDate: localDateKeyFromUtc(lastClaimAt, 330),
        streakDay: ((count - 1) % 7) + 1,
        streakCount: count,
        streakTimezoneOffsetMinutes: 330,
        streakClaimTimezoneOffsetMinutes: 330,
        streakLastClaimServerAt: admin.firestore.Timestamp.fromDate(lastClaimAt),
      }})}),
      update: (_ref: unknown, data: {coinState: Record<string, unknown>}) => {
        state = data.coinState;
      },
      set: () => undefined,
    } as unknown as admin.firestore.Transaction);
  });
  const result = await claimDailyStreak.run({
    auth: {uid: "user-1"}, data: {timezoneOffsetMinutes: 330, reminderEnabled: false},
  } as Parameters<typeof claimDailyStreak.run>[0]);
  return {result, state, nowMs};
}

test("a broken streak of 7 days or more opens a 48 hour rescue offer", async (t) => {
  const {result, state, nowMs} = await claimWithStreak(t, 12, 5);
  assert.equal(result.streakBroken, true);
  assert.equal(result.streakCount, 1);
  const rescue = state.rescue as {count: number; expiresAtMs: number};
  assert.equal(rescue.count, 12);
  assert.ok(Math.abs(rescue.expiresAtMs - (nowMs + 48 * 60 * 60 * 1000)) < 5_000);
});

test("a broken streak under 7 days, and a streak that continues, open no rescue offer", async (t) => {
  const short = await claimWithStreak(t, 6, 5);
  assert.equal(short.result.streakBroken, true);
  assert.equal(short.state.rescue, undefined);
  t.mock.reset();
  const kept = await claimWithStreak(t, 12, 1);
  assert.equal(kept.result.streakBroken, false);
  assert.equal(kept.state.rescue, undefined);
});

type TransactionDoc = {data: () => Record<string, unknown>; ref: {update: (data: Record<string, unknown>) => unknown}};

/** Runs transactions one at a time, like Firestore retrying a contended document. */
function mockTransactions(t: test.TestContext, docs: TransactionDoc[]) {
  let queue: Promise<unknown> = Promise.resolve();
  t.mock.method(db, "runTransaction", (callback: (tx: unknown) => Promise<unknown>) => {
    const run = queue.then(async () => {
      const pending: unknown[] = [];
      const result = await callback({
        get: async (ref: unknown) => ({data: () => docs.find((d) => d.ref === ref)?.data()}),
        update: (ref: TransactionDoc["ref"], data: Record<string, unknown>) => {
          pending.push(ref.update(data));
        },
      });
      await Promise.all(pending);
      return result;
    });
    queue = run.catch(() => undefined);
    return run;
  });
}

type ReminderDoc = {
  data: () => Record<string, unknown>;
  ref: {id: string; update: (data: Record<string, unknown>) => Promise<void>};
};

function reminderDoc(id: string, updates: Record<string, unknown>[], failUpdate = false): ReminderDoc {
  return {
    data: () => ({email: `${id}@Example.com`, fcmToken: `token-${id}`, coinState: {
      streakDay: 3,
      streakCount: 3,
      streakFreezes: 0,
      streakReminderEnabled: true,
      lastDailyClaimDate: "2026-01-01",
      streakTimezoneOffsetMinutes: 0,
      streakClaimTimezoneOffsetMinutes: 0,
      streakReminderNextAtUtc: admin.firestore.Timestamp.fromDate(new Date("2026-01-02T19:45:00Z")),
    }}),
    ref: {
      id,
      update: async (data) => {
        if (failUpdate) throw new Error("write failed");
        updates.push(data);
      },
    },
  };
}

function mockReminderRun(t: test.TestContext, docs: ReminderDoc[], inbox: Array<{id?: string; data: unknown}> = []) {
  t.mock.timers.enable({apis: ["Date"], now: new Date("2026-01-02T20:00:00Z")});
  const query = {
    where: () => query,
    orderBy: () => query,
    limit: () => query,
    get: async () => ({empty: docs.length === 0, size: docs.length, docs}),
  };
  t.mock.method(db, "collection", (name: string) => name === "usersv2" ? query : {
    add: async (data: unknown) => inbox.push({data}),
    doc: (id: string) => ({set: async (data: unknown) => inbox.push({id, data})}),
  });
  t.mock.method(db, "doc", (path: string) => ({get: async () => ({data: () => ({
    fcmToken: `token-${path.split("/")[1]}`,
    fcmTokenBindingVersion: 1,
    fcmTokenBindingToken: `token-${path.split("/")[1]}`,
  })})}));
  mockTransactions(t, docs);
}

test("the reminder marker is written before the push and the inbox doc uses the stored email casing", async (t) => {
  const updates: Record<string, unknown>[] = [];
  const inbox: Array<{id?: string; data: unknown}> = [];
  const order: string[] = [];
  const doc = reminderDoc("u1", updates);
  const update = doc.ref.update;
  doc.ref.update = async (data) => {
    order.push("update");
    await update(data);
  };
  mockReminderRun(t, [doc], inbox);
  t.mock.method(admin.messaging(), "send", async () => {
    order.push("send");
    return "id";
  });
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.deepEqual(order, ["update", "send"]);
  assert.equal(updates[0]["coinState.streakReminderLastSentDate"], "2026-01-02");
  assert.equal(inbox[0].id, "streak_u1_2026-01-02");
  assert.equal((inbox[0].data as {modifier: string}).modifier, "u1@Example.com");
});

test("an unregistered reminder token keeps the claim, token and inbox doc and does not retry", async (t) => {
  const {coinState, store} = fakeReminder(t);
  const info = t.mock.method(logger, "info", () => undefined);
  const error = t.mock.method(logger, "error", () => undefined);
  let userTransactions = 0;
  const origTx = db.runTransaction.bind(db);
  t.mock.method(db, "runTransaction", async (callback: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
    let touchedUser = false;
    const res = await origTx(async (tx: admin.firestore.Transaction) => {
      const origGet = tx.get.bind(tx);
      const wrapped = Object.create(tx) as admin.firestore.Transaction;
      (wrapped as {get: (ref: unknown) => Promise<unknown>}).get = (ref: unknown) => {
        if ((ref as {path?: string})?.path === "usersv2/u1") touchedUser = true;
        return origGet(ref as admin.firestore.DocumentReference);
      };
      return callback(wrapped);
    });
    if (touchedUser) userTransactions += 1;
    return res;
  });
  const send = t.mock.method(admin.messaging(), "send", async () => {
    throw Object.assign(new Error("Requested entity was not found."), {
      code: "messaging/registration-token-not-registered",
    });
  });

  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);

  assert.equal(send.mock.callCount(), 1);
  assert.equal(userTransactions, 1);
  assert.equal(coinState().streakReminderLastSentDate, "2026-01-02");
  const nextAt = coinState().streakReminderNextAtUtc as admin.firestore.Timestamp;
  assert.equal(nextAt.toDate().toISOString(), "2026-01-03T20:00:00.000Z");
  assert.equal(store.get("usersv2/u1/private/session")?.fcmToken, "token-u1");
  assert.equal(store.has("notifications/streak_u1_2026-01-02"), true);
  assert.equal(error.mock.callCount(), 0);
  assert.ok(info.mock.calls.some((call) => call.arguments[0] === "FCM push skipped: token is not registered."));
  for (const call of info.mock.calls) {
    assert.ok(!JSON.stringify(call.arguments).includes("token-u1"));
  }
  const completed = info.mock.calls.find((call) => call.arguments[0] === "sendStreakReminders: completed");
  assert.equal((completed?.arguments[1] as {skipped: number})?.skipped, 1);
  assert.equal((completed?.arguments[1] as {failed: number})?.failed, 0);
  assert.equal((completed?.arguments[1] as {sent: number})?.sent, 0);

  t.mock.timers.setTime(Date.parse("2026-01-02T20:15:00Z"));
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 1);
});

for (const {name, err} of [
  {name: "generic failure", err: new Error("fcm down")},
  {name: "messaging/unavailable", err: Object.assign(new Error("unavailable"), {code: "messaging/unavailable"})},
]) {
  test(`a streak reminder ${name} still rolls back and retries in 15 minutes`, async (t) => {
    const {coinState} = statefulReminder(t);
    t.mock.method(admin.messaging(), "send", async () => {
      throw err;
    });
    await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
    assert.equal(coinState.streakReminderLastSentDate, "");
    const retryAt = coinState.streakReminderNextAtUtc as admin.firestore.Timestamp;
    assert.equal(retryAt.toMillis(), Date.parse("2026-01-02T20:15:00Z"));
    assert.ok(!("streakReminderClaimId" in coinState));
  });
}

function fakeReminder(t: test.TestContext) {
  t.mock.timers.enable({apis: ["Date"], now: new Date("2026-01-02T20:00:00Z")});
  const store = installFakeDb(t, {
    "usersv2/u1": {
      email: "u1@example.com",
      fcmToken: "token-u1",
      coinState: {
        streakDay: 3,
        streakCount: 3,
        streakFreezes: 0,
        streakReminderEnabled: true,
        lastDailyClaimDate: "2026-01-01",
        streakTimezoneOffsetMinutes: 0,
        streakClaimTimezoneOffsetMinutes: 0,
        streakReminderNextAtUtc: admin.firestore.Timestamp.fromDate(new Date("2026-01-02T19:45:00Z")),
      },
    },
    "usersv2/u1/private/session": {
      fcmToken: "token-u1",
      fcmTokenBindingVersion: 1,
      fcmTokenBindingToken: "token-u1",
    },
  });
  const coinState = () => (store.get("usersv2/u1")?.coinState as Record<string, unknown>);
  return {store, coinState};
}

test("a failed reminder push rolls the sent marker back and retries in 15 minutes", async (t) => {
  const {coinState} = statefulReminder(t);
  t.mock.method(admin.messaging(), "send", async () => {
    throw new Error("fcm down");
  });
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(coinState.streakReminderLastSentDate, "");
  const retryAt = coinState.streakReminderNextAtUtc as admin.firestore.Timestamp;
  assert.equal(retryAt.toMillis(), Date.parse("2026-01-02T20:15:00Z"));
});

test("one failing user does not stop the rest of a 60 user batch", async (t) => {
  const updates: Record<string, unknown>[] = [];
  const docs = Array.from({length: 60}, (_, i) => reminderDoc(`u${i}`, updates, i === 7));
  mockReminderRun(t, docs);
  const send = t.mock.method(admin.messaging(), "send", async () => "id");
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 59);
});

test("a page that comes back unchanged ends the run instead of looping", async (t) => {
  const updates: Record<string, unknown>[] = [];
  const docs = Array.from({length: 200}, (_, i) => reminderDoc(`u${i}`, updates));
  mockReminderRun(t, docs);
  const send = t.mock.method(admin.messaging(), "send", async () => "id");
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(send.mock.callCount(), 200);
});

function statefulReminder(t: test.TestContext) {
  const source = reminderDoc("u1", []);
  const coinState = {...(source.data().coinState as Record<string, unknown>)};
  const doc: ReminderDoc = {
    data: () => ({...source.data(), coinState: {...coinState}}),
    ref: {
      id: "u1",
      update: async (data) => {
        for (const [key, value] of Object.entries(data)) {
          const field = key.replace("coinState.", "");
          if (value instanceof admin.firestore.FieldValue) delete coinState[field];
          else coinState[field] = value;
        }
      },
    },
  };
  mockReminderRun(t, [doc]);
  return {doc, coinState};
}

test("two overlapping runs send one reminder", async (t) => {
  statefulReminder(t);
  const send = t.mock.method(admin.messaging(), "send", async () => {
    await new Promise((resolve) => setImmediate(resolve));
    return "id";
  });
  await Promise.all([
    sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]),
    sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]),
  ]);
  assert.equal(send.mock.callCount(), 1);
});

test("a failed push rolls back its own claim and clears the claim id", async (t) => {
  const {coinState} = statefulReminder(t);
  t.mock.method(admin.messaging(), "send", async () => {
    throw new Error("fcm down");
  });
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(coinState.streakReminderLastSentDate, "");
  assert.ok(!("streakReminderClaimId" in coinState));
});

test("a failed push does not roll back a marker that another run claimed", async (t) => {
  const {coinState} = statefulReminder(t);
  t.mock.method(admin.messaging(), "send", async () => {
    coinState.streakReminderClaimId = "other-run";
    coinState.streakReminderLastSentDate = "2026-01-02";
    throw new Error("fcm down");
  });
  await sendStreakReminders.run({} as Parameters<typeof sendStreakReminders.run>[0]);
  assert.equal(coinState.streakReminderClaimId, "other-run");
  assert.equal(coinState.streakReminderLastSentDate, "2026-01-02");
});

test("claimDailyStreak: day 7 credits the chest and XP in one update and reports isChest", async (t) => {
  const now = Date.now();
  const yesterday = localDateKeyFromUtc(new Date(now - 86_400_000), 330);
  let update: Record<string, unknown> = {};
  const ledger: Array<Record<string, unknown>> = [];
  t.mock.method(Math, "random", () => 0);
  t.mock.method(db, "runTransaction", async (callback: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
    await callback({
      get: async () => ({exists: true, data: () => ({coins: 100, premium: true, xp: 40, coinState: {
        lastDailyClaimDate: yesterday, streakDay: 6, streakCount: 6,
        streakTimezoneOffsetMinutes: 330, streakClaimTimezoneOffsetMinutes: 330,
      }})}),
      update: (_ref: unknown, data: Record<string, unknown>) => {
        update = data;
      },
      set: (_ref: unknown, data: Record<string, unknown>) => {
        ledger.push(data);
      },
    } as unknown as admin.firestore.Transaction);
  });
  const result = await claimDailyStreak.run({
    auth: {uid: "user-1"}, data: {timezoneOffsetMinutes: 330, reminderEnabled: false},
  } as Parameters<typeof claimDailyStreak.run>[0]);
  assert.equal(result.claimed, true);
  assert.equal(result.isChest, true);
  assert.equal(result.dailyReward, 10);
  assert.equal(result.streakBonusReward, 15);
  assert.equal(result.proBonusReward, 13);
  assert.equal(result.totalReward, 38);
  assert.equal(result.newBalance, 138);
  assert.equal(update.coins, 138);
  assert.equal(update.xp, 70);
  assert.deepEqual(update.xpWeek, {weekKey: weekKey(now), xp: 30});
  assert.equal(result.xpAwarded, 30);
  assert.deepEqual(ledger.map((entry) => [entry.action, entry.delta]),
    [["dailyLogin", 10], ["streakChest", 15], ["proStreakBonus", 13]]);
});

test("claimDailyStreak: a mid-cycle day is not a chest", async (t) => {
  const yesterday = localDateKeyFromUtc(new Date(Date.now() - 86_400_000), 330);
  t.mock.method(db, "runTransaction", async (callback: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
    await callback({
      get: async () => ({exists: true, data: () => ({coins: 0, coinState: {
        lastDailyClaimDate: yesterday, streakDay: 2, streakCount: 2,
        streakTimezoneOffsetMinutes: 330, streakClaimTimezoneOffsetMinutes: 330,
      }})}),
      update: () => undefined,
      set: () => undefined,
    } as unknown as admin.firestore.Transaction);
  });
  const result = await claimDailyStreak.run({
    auth: {uid: "user-1"}, data: {timezoneOffsetMinutes: 330, reminderEnabled: false},
  } as Parameters<typeof claimDailyStreak.run>[0]);
  assert.equal(result.isChest, false);
  assert.equal(result.totalReward, 5);
});

test("claimDailyStreak: fixed XP is equal across Pro, random chests and coin config; replays use current XP", async (t) => {
  const now = Date.parse("2026-10-18T12:00:00Z");
  for (const premium of [false, true]) {
    for (const random of [0, 0.999]) {
      for (const cycleDay of [1, 7]) {
        await t.test(`${premium}/${random}/${cycleDay}`, async (sub) => {
          resetEconomyCache();
          sub.mock.timers.enable({apis: ["Date"], now});
          sub.mock.method(Math, "random", () => random);
          const userPath = "usersv2/user-1";
          const privatePath = `${userPath}/private/economy`;
          const store = installFakeDb(sub, {
            [ECONOMY_CONFIG_DOC]: {xp: {perCoinEarned: 10}, award: {
              streakDaily: [10, 20, 30, 40, 50, 60, 70], streakChestMin: 3, streakChestMax: 30, proStreakMultiplier: 3,
            }},
            [userPath]: {coins: 100, premium, xp: 499, xpWeek: {weekKey: weekKey(now), xp: 20}, coinState: {
              lastDailyClaimDate: cycleDay === 1 ? "" : "2026-10-17", streakCount: cycleDay - 1,
              streakDay: cycleDay - 1, streakTimezoneOffsetMinutes: 0, streakClaimTimezoneOffsetMinutes: 0,
            }},
            [privatePath]: {rev: 2, inventory: {owned: {theme_rose: 123}}},
          });
          const req = {auth: {uid: "user-1"}, data: {timezoneOffsetMinutes: 0, reminderEnabled: false}};
          const first = await claimDailyStreak.run(req as Parameters<typeof claimDailyStreak.run>[0]);
          const expectedXp = cycleDay === 7 ? 30 : 5;
          const chest = cycleDay === 7 ? (random === 0 ? 3 : 30) : 0;
          const coins = ((cycleDay === 7 ? 70 : 10) + chest) * (premium ? 3 : 1);
          assert.equal(first.totalReward, coins);
          assert.equal(first.newBalance, 100 + coins);
          assert.equal(first.xpPolicyVersion, 1);
          assert.equal(first.xpAwarded, expectedXp);
          assert.equal(first.xp, 499 + expectedXp);
          assert.deepEqual(first.xpWeek, {weekKey: weekKey(now), xp: 20 + expectedXp});
          const inventory = store.get(privatePath)?.inventory as {owned: Record<string, number>};
          assert.equal(inventory.owned.theme_rose, 123);
          assert.ok(Object.keys(inventory.owned).length > 1);
          store.set(userPath, {...store.get(userPath), xp: 900, xpWeek: {weekKey: weekKey(now), xp: 300}});
          const replay = await claimDailyStreak.run(req as Parameters<typeof claimDailyStreak.run>[0]);
          assert.equal(replay.alreadyClaimedToday, true);
          assert.equal(replay.xpAwarded, 0);
          assert.equal(replay.xp, 900);
          assert.deepEqual(replay.xpWeek, {weekKey: weekKey(now), xp: 300});
        });
      }
    }
  }
});
