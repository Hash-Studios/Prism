import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import test, {beforeEach} from "node:test";
import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {db, utcDateString} from "../common";
import {installFakeDb} from "./fakeDb";
import {
  nativeNotificationLocalization,
  notificationCopyPayload,
  renderNotificationCopy,
  type NotificationCopy,
} from "../notificationCatalog";
import type {PushGallery} from "../pushGallery";
import {TOPICS, topicDigestPayload, type Topic} from "../topicDigest";

import {
  emailToTopic,
  fcmMessage,
  isLoggedOut,
  pickFcmToken,
  sendNotification,
  sendNotificationWithOutcome,
  sendToUser,
  sendToUserByEmail,
  userIdToTopic,
  userPushTokens,
} from "../notificationHelper";

beforeEach((t) => {
  assert.ok("mock" in t);
  installFakeDb(t);
});

test("notification topics match the names the app subscribes to", () => {
  assert.equal(emailToTopic("sam+one@example.com"), "samone");
  assert.equal(emailToTopic("john+alerts.test@example.com"), "johnalerts.test");
  assert.equal(emailToTopic("Az-_.~%09@example.com"), "Az-_.~%09");
  assert.equal(userIdToTopic("abc/123"), "u_abc123");
  assert.notEqual(userIdToTopic("a/b"), userIdToTopic("a-b"));
});

test("fcmMessage puts a condition target on the message and no topic or token", () => {
  const message = fcmMessage({
    title: "t",
    body: "b",
    data: {route: "r"},
    modifier: "m",
    channelId: "c",
    fcmTarget: {condition: "'a' in topics || 'b' in topics"},
  });
  assert.equal(
    "condition" in message && message.condition,
    "'a' in topics || 'b' in topics",
  );
  assert.ok(!("topic" in message));
  assert.ok(!("token" in message));
});

test("typed notifications use native device-locale keys and retain English fallbacks", () => {
  const payload = {
    ...notificationCopyPayload({
      kind: "wallLiveForFollowers",
      artistName: "Asha",
      wallTitle: "Blue hour",
    }),
    data: {route: "wall"},
    modifier: "all",
    channelId: "posts",
    fcmTarget: {topic: "posts"},
  };
  const message = fcmMessage(payload);
  const android = message.android?.notification;
  const apns = message.apns?.payload?.aps.alert;

  assert.deepEqual(message.notification, {
    title: "New wall by Asha",
    body: "\"Blue hour\" is now live on Prism.",
  });
  assert.equal(android?.titleLocKey, undefined, "legacy message uses its English title");
  assert.equal(apns, undefined, "legacy iOS message uses its English fallback");
});

test("localization-capable topic payloads omit common strings so device resources win", () => {
  const payload = {
    ...notificationCopyPayload({
      kind: "wallLiveForFollowers",
      artistName: "Asha",
      wallTitle: "Blue hour",
    }),
    data: {route: "wall"},
    modifier: "all",
    channelId: "posts",
    fcmTarget: {topic: "posts_loc_v1"},
  };
  const message = fcmMessage(payload);
  assert.equal(message.notification, undefined);
  assert.equal(message.android?.notification?.titleLocKey, "notif_push_wall_live_for_followers_title");
  const alert = message.apns?.payload?.aps.alert;
  assert.ok(alert && typeof alert !== "string");
  assert.equal(alert.locKey, "notif_push_wall_live_for_followers_body");
});

test("native localization uses count-neutral resource keys for drop counts", () => {
  const oneWall = notificationCopyPayload({kind: "dropLive", wallCount: 1});
  const manyWalls = notificationCopyPayload({kind: "dropLive", wallCount: 4});
  const oneHour = notificationCopyPayload({
    kind: "dropLastCall",
    dropTitle: "Blue hour",
    hoursLeft: 1,
  });
  const manyHours = notificationCopyPayload({
    kind: "dropLastCall",
    dropTitle: "Blue hour",
    hoursLeft: 3,
  });

  assert.equal(
    nativeNotificationLocalization(oneWall.message)?.bodyKey,
    "notif_push_drop_live_body",
  );
  assert.deepEqual(nativeNotificationLocalization(oneWall.message)?.bodyArgs, ["1"]);
  assert.equal(
    nativeNotificationLocalization(manyWalls.message)?.bodyKey,
    "notif_push_drop_live_body",
  );
  assert.deepEqual(nativeNotificationLocalization(manyWalls.message)?.bodyArgs, ["4"]);
  assert.equal(
    nativeNotificationLocalization(oneHour.message)?.bodyKey,
    "notif_push_drop_last_call_body",
  );
  assert.deepEqual(nativeNotificationLocalization(oneHour.message)?.bodyArgs, ["Blue hour", "1"]);
  assert.equal(
    nativeNotificationLocalization(manyHours.message)?.bodyKey,
    "notif_push_drop_last_call_body",
  );
  assert.deepEqual(nativeNotificationLocalization(manyHours.message)?.bodyArgs, ["Blue hour", "3"]);
});

test("native resources contain every typed notification key on Android and iOS", () => {
  const copies: NotificationCopy[] = [
    {kind: "wallApprovedForArtist", wallTitle: "Blue hour"},
    {kind: "wallApprovedForArtist", wallTitle: ""},
    {
      kind: "wallLiveForFollowers",
      artistName: "Asha",
      wallTitle: "Blue hour",
    },
    {
      kind: "wallApprovedForAdmin",
      wallTitle: "Blue hour",
      artistName: "Asha",
    },
    {kind: "newFollower", followerName: "Asha"},
    {kind: "streakReminder"},
    {kind: "wotdForCreator"},
    {kind: "wotdForAudience", wallTitle: "Blue hour"},
    {kind: "wotdForAudience", wallTitle: ""},
    {kind: "winBack2", interests: "Nature · Cars"},
    {kind: "winBack2", interests: ""},
    {kind: "winBack7"},
    {kind: "winBack14"},
    {kind: "winBack30"},
    {kind: "winBack60"},
    {kind: "wrappedReady", year: 2026},
    {kind: "dropLive", wallCount: 1},
    {kind: "dropLive", wallCount: 3},
    {kind: "dropLastCall", dropTitle: "Blue hour", hoursLeft: 1},
    {kind: "dropLastCall", dropTitle: "Blue hour", hoursLeft: 3},
    {kind: "drawWinner"},
    {kind: "giftReceived", senderName: "Asha"},
    {kind: "tipReceived", senderName: "Asha", amount: 25, wallTitle: "Neon rain"},
    {kind: "tipReceived", senderName: "Asha", amount: 25, wallTitle: ""},
    {kind: "reportNeedsReview", contentType: "wall", reason: "spam"},
    {
      kind: "newContentReport",
      contentType: "wall",
      reason: "spam",
      targetId: "w1",
    },
    {
      kind: "wallSubmittedForReview",
      artistName: "Asha",
      artistEmail: "asha@example.com",
    },
    {kind: "galleryDrop", wallCount: 7, tags: "Dreamy · Neon"},
    {kind: "followDigest", artistName: "Asha", secondArtistName: "Ben", creatorCount: 1, wallCount: 1, tags: "Night"},
    {kind: "followDigest", artistName: "Asha", secondArtistName: "Ben", creatorCount: 1, wallCount: 3, tags: "Night"},
    {kind: "followDigest", artistName: "Asha", secondArtistName: "Ben", creatorCount: 2, wallCount: 5, tags: "Night"},
    {kind: "followDigest", artistName: "Asha", secondArtistName: "Ben", creatorCount: 4, wallCount: 9, tags: "Night"},
    {kind: "followDigest", artistName: "Asha", secondArtistName: "Ben", creatorCount: 4, wallCount: 9, tags: ""},
  ];
  const argumentsByKey = new Map<string, number>();
  const expectedByKey = new Map<string, { args: string[]; fallback: string; resourceText?: string }>();
  for (const copy of copies) {
    const {message, title, body} = notificationCopyPayload(copy);
    const native = nativeNotificationLocalization(message);
    assert.ok(native, `expected ${copy.kind} to have native localization`);
    argumentsByKey.set(native.titleKey, native.titleArgs.length);
    argumentsByKey.set(native.bodyKey, native.bodyArgs.length);
    expectedByKey.set(native.titleKey, {
      args: native.titleArgs,
      fallback: title,
    });
    expectedByKey.set(native.bodyKey, {
      args: native.bodyArgs,
      fallback: body,
      resourceText:
        native.bodyKey === "notif_push_drop_live_body" ?
          "Wallpapers in this week's Drop: %1$s. Preview the Drop before it closes." :
          native.bodyKey === "notif_push_drop_last_call_body" ?
            "%1$s ends in %2$s h. Wallpapers are unavailable for a month afterward." :
            undefined,
    });
  }

  const android = readFileSync(
    "../android/app/src/main/res/values/strings.xml",
    "utf8",
  );
  const apple = JSON.parse(
    readFileSync("../ios/Runner/Localizable.xcstrings", "utf8"),
  ) as {
    strings: Record<
      string,
      { localizations?: { en?: { stringUnit?: { value?: string } } } }
    >;
  };
  for (const [key, argumentCount] of argumentsByKey) {
    const encodedAndroidValue = new RegExp(
      `<string name="${key}">([^<]+)</string>`,
    ).exec(android)?.[1];
    const androidValue = encodedAndroidValue
      ?.replace(/&amp;/g, "&")
      .replace(/\\'/g, "'")
      .replace(/\\"/g, "\"");
    assert.ok(androidValue, `missing Android resource ${key}`);
    const iosValue = apple.strings[key]?.localizations?.en?.stringUnit?.value;
    assert.ok(iosValue, `missing iOS resource ${key}`);
    assert.equal(
      (androidValue.match(/%\d+\$s/g) ?? []).length,
      argumentCount,
      `Android placeholders do not match args for ${key}`,
    );
    assert.equal(
      (iosValue.match(/%\d+\$@/g) ?? []).length,
      argumentCount,
      `iOS placeholders do not match args for ${key}`,
    );
    const expected = expectedByKey.get(key)!;
    const expectedResource = (expected.resourceText ?? expected.fallback).replace(
      /%(\d+)\$s/g,
      (_match: string, index: string) => expected.args[Number(index) - 1],
    );
    assert.equal(
      androidValue.replace(
        /%(\d+)\$s/g,
        (_match: string, index: string) => expected.args[Number(index) - 1],
      ),
      expectedResource,
      `Android English resource does not match native copy for ${key}`,
    );
    assert.equal(
      iosValue.replace(
        /%(\d+)\$@/g,
        (_match: string, index: string) => expected.args[Number(index) - 1],
      ),
      expectedResource.replace(/%1\$s/g, "%1$@").replace(/%2\$s/g, "%2$@"),
      `iOS English resource does not match native copy for ${key}`,
    );
  }
});

test("custom campaign copy remains literal and is not assigned a native template", () => {
  const payload = {
    ...notificationCopyPayload({
      kind: "custom",
      title: "Community update",
      body: "A custom message from the Prism team.",
    }),
    data: {route: "announcement"},
    modifier: "all",
    channelId: "recommendations",
    fcmTarget: {topic: "recommendations"},
  };
  const message = fcmMessage(payload);
  assert.deepEqual(message.notification, {
    title: "Community update",
    body: "A custom message from the Prism team.",
  });
  assert.equal(message.android?.notification?.titleLocKey, undefined);
  assert.equal(message.android?.notification?.bodyLocKey, undefined);
  assert.equal(message.apns?.payload?.aps.alert, undefined);
});

test("custom topic copy reaches both topic generations with literal text", async (t) => {
  const {sent} = personalSetup(t);
  const payload = {
    ...notificationCopyPayload({
      kind: "custom",
      title: "Community update",
      body: "A custom message from the Prism team.",
    }),
    data: {route: "announcement"},
    modifier: "all",
    channelId: "recommendations",
    fcmTarget: {topic: "announcements"},
    pushOnly: true,
  };

  await sendNotification(payload);

  assert.deepEqual(sent.map((message) => message.topic).sort(), [
    "announcements",
    "announcements_loc_v1",
  ]);
  assert.deepEqual(sent.map((message) => message.notification), [
    {title: "Community update", body: "A custom message from the Prism team."},
    {title: "Community update", body: "A custom message from the Prism team."},
  ]);
  assert.ok(sent.every((message) => message.android?.notification?.titleLocKey === undefined));
});

test("only an explicit loggedIn false counts as signed out", () => {
  assert.equal(isLoggedOut({loggedIn: false}), true);
  assert.equal(isLoggedOut({loggedIn: true}), false);
  assert.equal(isLoggedOut({}), false);
  assert.equal(isLoggedOut(undefined), false);
});

test("signed-out personal pushOnly email fallbacks are skipped", async (t) => {
  const query = {
    where: () => query,
    limit: () => query,
    get: async () => ({
      empty: false,
      docs: [{data: () => ({loggedIn: false})}],
    }),
  };
  t.mock.method(db, "collection", (name: string) =>
    name === "usersv2" ? query : {add: async () => undefined},
  );
  const send = t.mock.method(admin.messaging(), "send", async () => "id");

  await sendNotification({
    title: "t",
    body: "b",
    data: {route: "r"},
    modifier: "sam@example.com",
    channelId: "c",
    fcmTarget: {topic: emailToTopic("sam@example.com")},
    pushOnly: true,
  });

  assert.equal(send.mock.callCount(), 0);
});

test("a personal payload is never sent to an email-prefix topic, even for a signed-in user", async (t) => {
  const query = {
    where: () => query,
    limit: () => query,
    get: async () => ({
      empty: false,
      docs: [{data: () => ({loggedIn: true})}],
    }),
  };
  t.mock.method(db, "collection", (name: string) =>
    name === "usersv2" ? query : {add: async () => undefined},
  );
  const send = t.mock.method(admin.messaging(), "send", async () => "id");

  await sendNotification({
    title: "t",
    body: "b",
    data: {route: "r"},
    modifier: "sam@example.com",
    channelId: "c",
    fcmTarget: {topic: emailToTopic("sam@example.com")},
    pushOnly: true,
  });
  await sendNotification({
    title: "t",
    body: "b",
    data: {route: "r"},
    modifier: "sam@example.com",
    channelId: "c",
    fcmTarget: {topic: emailToTopic("sam@example.com")},
  });

  assert.equal(send.mock.callCount(), 0);
});

test("personal topic lookup failure prevents FCM delivery", async (t) => {
  const inbox: Record<string, unknown>[] = [];
  t.mock.method(db, "collection", (name: string) =>
    name === "usersv2" ?
      {
        where: () => ({
          limit: () => ({
            get: async () => {
              throw new Error("lookup failed");
            },
          }),
        }),
      } :
      {add: async (data: Record<string, unknown>) => inbox.push(data)},
  );
  const send = t.mock.method(admin.messaging(), "send", async () => "id");

  await sendNotification({
    title: "t",
    body: "b",
    data: {route: "r"},
    modifier: "sam@example.com",
    channelId: "c",
    fcmTarget: {topic: emailToTopic("sam@example.com")},
  });

  assert.equal(send.mock.callCount(), 0);
  assert.equal(inbox.length, 1);
  assert.equal(inbox[0].modifier, "sam@example.com");
});

type Sent = {
  topic?: string;
  token?: string;
  condition?: string;
  imageUrl?: string;
  notification?: { title?: string; body?: string };
  data?: Record<string, string>;
  android?: {
    collapseKey?: string;
    notification?: {
      tag?: string;
      titleLocKey?: string;
      bodyLocKey?: string;
      imageUrl?: string;
    };
  };
  apns?: {
    headers?: Record<string, string>;
    payload?: { aps?: { alert?: string | {titleLocKey?: string; locKey?: string} } };
  };
};

function personalSetup(
  t: test.TestContext,
  sessionToken?: unknown,
  nativeLocalization = false,
  localizationToken = sessionToken,
  binding: {version?: number; token?: unknown} = {version: 1, token: sessionToken},
  profileLoggedIn = true,
  postAlerts: {enabled: boolean; token?: unknown} = {enabled: false, token: sessionToken},
  localizationVersion: 1 | 2 = 1,
  readErrors: {session?: Error; profile?: Error} = {},
) {
  const inbox: Array<{ id?: string; data: Record<string, unknown> }> = [];
  const document = db.doc.bind(db);
  t.mock.method(db, "collection", () => ({
    add: async (data: Record<string, unknown>) => inbox.push({data}),
    doc: (id: string) => ({
      set: async (data: Record<string, unknown>) => inbox.push({id, data}),
    }),
  }));
  t.mock.method(db, "doc", (path: string) => path.endsWith("/private/session") ? ({
    get: async () => {
      if (readErrors.session) throw readErrors.session;
      return {
        data: () => (sessionToken ?
          {
            fcmToken: sessionToken,
            ...(binding.version !== undefined ? {fcmTokenBindingVersion: binding.version} : {}),
            ...(binding.token !== undefined ? {fcmTokenBindingToken: binding.token} : {}),
            postAlerts: postAlerts.enabled,
            ...(postAlerts.token !== undefined ? {postAlertsToken: postAlerts.token} : {}),
            ...(nativeLocalization ?
              {
                notificationLocalizationVersion: localizationVersion,
                notificationLocalizationToken: localizationToken,
              } :
              {}),
          } :
          {}),
      };
    },
  }) : path.startsWith("usersv2/") ? ({get: async () => {
    if (readErrors.profile) throw readErrors.profile;
    return {data: () => ({loggedIn: profileLoggedIn})};
  }}) : document(path));
  const sent: Sent[] = [];
  t.mock.method(admin.messaging(), "send", async (message: Sent) => {
    sent.push(message);
    return "id";
  });
  return {inbox, sent};
}

const personal = {
  title: "t",
  body: "b",
  data: {route: "r"},
  modifier: "sam@example.com",
  channelId: "c",
};

function scoreboardSetup(
  t: test.TestContext,
  options: { failWrites?: boolean } = {},
) {
  const day = `metrics/notificationScoreboard/days/${utcDateString()}`;
  const documents = new Map<string, Record<string, unknown>>();
  const attempts: string[] = [];
  const inboxWrites: string[] = [];
  let transactionQueue = Promise.resolve();
  t.mock.method(db, "doc", (path: string) =>
    path.endsWith("/private/session") ?
      {
        get: async () => ({data: () => ({
          fcmToken: "session-token",
          fcmTokenBindingVersion: 1,
          fcmTokenBindingToken: "session-token",
        })}),
      } :
      path.startsWith("usersv2/") ?
        {get: async () => ({data: () => ({loggedIn: true})})} :
        {path, firestore: db},
  );
  t.mock.method(
    db,
    "runTransaction",
    async (
      callback: (tx: {
        get: (ref: { path: string }) => Promise<{
          exists: boolean;
          data: () => Record<string, unknown> | undefined;
        }>;
        set: (
          ref: { path: string },
          data: Record<string, unknown>,
          options?: { merge?: boolean },
        ) => void;
      }) => Promise<unknown>,
    ) => {
      attempts.push("transaction");
      if (options.failWrites) throw new Error("scoreboard unavailable");
      const priorTransaction = transactionQueue;
      let releaseTransaction: () => void = () => undefined;
      transactionQueue = new Promise<void>((resolve) => {
        releaseTransaction = resolve;
      });
      await priorTransaction;
      try {
        const writes: Array<{
          path: string;
          data: Record<string, unknown>;
          merge: boolean;
        }> = [];
        const result = await callback({
          get: async (ref) => {
            const data = documents.get(ref.path);
            return {exists: data !== undefined, data: () => data};
          },
          set: (ref, data, setOptions) =>
            writes.push({
              path: ref.path,
              data,
              merge: setOptions?.merge ?? false,
            }),
        });
        for (const write of writes) {
          const prior = write.merge ? (documents.get(write.path) ?? {}) : {};
          documents.set(write.path, {...prior, ...write.data});
        }
        return result;
      } finally {
        releaseTransaction();
      }
    },
  );
  const sent: Sent[] = [];
  t.mock.method(admin.messaging(), "send", async (message: Sent) => {
    sent.push(message);
    return "id";
  });
  t.mock.method(db, "collection", (name: string) =>
    name === "notifications" ?
      {
        add: async () => inboxWrites.push("add"),
        doc: () => ({set: async () => inboxWrites.push("set")}),
      } :
      {add: async () => undefined},
  );
  return {day, documents, attempts, inboxWrites, sent};
}

test("a personal push goes only to the private session token under one collapse key", async (t) => {
  const {inbox, sent} = personalSetup(t, "session-token");
  const ok = await sendToUser(personal, {
    uid: "u1",
    email: "sam@example.com",
    legacyToken: "legacy-token",
  });
  assert.equal(ok, true);
  assert.equal(inbox.length, 1);
  assert.deepEqual(
    sent.map((m) => m.topic ?? m.token),
    ["session-token"],
  );
  assert.ok(sent[0].android?.notification?.tag?.startsWith("p_"));
});

test("a personal session-token push counts as one FCM attempt", async (t) => {
  const {day, documents, sent} = scoreboardSetup(t);
  await sendToUser(
    {...personal, data: {route: "wall"}, scoreKind: "post"},
    {
      uid: "u1",
      email: "sam@example.com",
      legacyToken: "legacy-token",
    },
  );
  assert.deepEqual(
    sent.map((message) => message.topic ?? message.token),
    ["session-token"],
  );
  const totals = {
    sends: {} as Record<string, number>,
    accepts: {} as Record<string, number>,
  };
  for (const [path, data] of documents) {
    assert.equal(path.startsWith(`${day}_`), true, path);
    for (const outcome of ["sends", "accepts"] as const) {
      const bucket = data[outcome] as Record<string, number> | undefined;
      for (const [kind, count] of Object.entries(bucket ?? {})) {
        totals[outcome][kind] = (totals[outcome][kind] ?? 0) + count;
      }
    }
  }
  assert.equal(documents.has(day), false);
  assert.deepEqual(totals, {sends: {post: 1}, accepts: {post: 1}});
});

test("sendNotification refuses UID topics even when called directly", async (t) => {
  const sent = t.mock.method(admin.messaging(), "send", async () => "id");
  const ok = await sendNotification({
    ...personal,
    fcmTarget: {topic: userIdToTopic("u1")},
    pushOnly: true,
  });
  assert.equal(ok, false);
  assert.equal(sent.mock.callCount(), 0);
});

test("sendNotification refuses condition targets that could include private UID topics", async (t) => {
  const sent = t.mock.method(admin.messaging(), "send", async () => "id");
  const ok = await sendNotification({
    ...personal,
    modifier: "all",
    fcmTarget: {condition: "'u_private-user' in topics || 'recommendations' in topics"},
    pushOnly: true,
  });
  assert.equal(ok, false);
  assert.equal(sent.mock.callCount(), 0);
});

test("broadcast condition targets remain available when they do not include UID topics", async (t) => {
  const sent = t.mock.method(admin.messaging(), "send", async () => "id");
  const ok = await sendNotification({
    ...personal,
    modifier: "all",
    fcmTarget: {condition: "'recommendations' in topics || 'premium' in topics"},
    pushOnly: true,
  });
  assert.equal(ok, true);
  assert.equal(sent.mock.callCount(), 1);
  const message = sent.mock.calls[0]?.arguments[0];
  assert.ok(message && "condition" in message);
  assert.equal(message.condition, "'recommendations' in topics || 'premium' in topics");
});

test("sendToUser strips a runtime delivery target from an untyped payload", async (t) => {
  const {inbox, sent} = personalSetup(t);
  const injected = {...personal, fcmTarget: {topic: "recommendations"}};
  await sendToUser(injected as unknown as typeof personal, {uid: "u1", email: "sam@example.com"});
  assert.equal(inbox.length, 1);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].topic, undefined);
  assert.equal(sent[0].condition, "'u_u1' in topics || 'u_u1_loc_v1' in topics");
});

test("moderation pushes expose only the report route and ID with generic copy", async (t) => {
  const {sent} = personalSetup(t, "admin-session-token");
  await sendToUser({
    ...notificationCopyPayload({kind: "newContentReport", contentType: "wall", reason: "private reason", targetId: "secret-target"}),
    data: {route: "wall", wall_id: "secret-target", report_id: "r1", reporter_uid: "secret-user", reason: "private reason"},
    imageUrl: "https://example.com/private-thumbnail.jpg",
    modifier: "admin@example.com",
    channelId: "moderation",
    scoreKind: "moderation",
  }, {uid: "u1", email: "admin@example.com"});
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].data, {
    route: "content_report",
    report_id: "r1",
    channel_id: "moderation",
    push_kind: "moderation",
  });
  assert.deepEqual(sent[0].notification, {
    title: "Content report needs review",
    body: "A content report is waiting for review.",
  });
  assert.equal(sent[0].android?.notification?.imageUrl, undefined);
});

test("moderation without a report ID uses generic review copy and no content identifiers", async (t) => {
  const {inbox, sent} = personalSetup(t, "admin-session-token");
  await sendToUser({
    ...personal,
    data: {route: "wall", wall_id: "wall-secret"},
    modifier: "admin@example.com",
    scoreKind: "moderation",
  }, {uid: "u1", email: "admin@example.com"});
  assert.equal(inbox.length, 1);
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].data, {
    route: "content_report",
    channel_id: "c",
    push_kind: "moderation",
  });
  assert.deepEqual(sent[0].notification, {
    title: "Moderation update",
    body: "Open Prism to review.",
  });
});

test("an inbox-only notification with a known kind does not count as a push", async (t) => {
  const {documents, attempts, inboxWrites} = scoreboardSetup(t);
  await sendNotification({
    ...personal,
    data: {route: "wall"},
    scoreKind: "post",
  });
  assert.deepEqual(inboxWrites, ["add"]);
  assert.equal(attempts.length, 0);
  assert.equal(documents.size, 0);
});

test("an unknown route with an FCM target sends but does not count", async (t) => {
  const {documents, attempts, sent} = scoreboardSetup(t);
  await sendNotification({
    ...personal,
    data: {route: "unrecognized"},
    fcmTarget: {token: "device-token"},
    pushOnly: true,
  });
  assert.equal(sent.length, 1);
  assert.equal(attempts.length, 0);
  assert.equal(documents.size, 0);
});

test("an email-prefix topic with a known kind does not send or count", async (t) => {
  const {documents, attempts, sent} = scoreboardSetup(t);
  await sendNotification({
    ...personal,
    data: {route: "wall"},
    scoreKind: "post",
    fcmTarget: {topic: emailToTopic("sam@example.com")},
    pushOnly: true,
  });
  assert.equal(sent.length, 0);
  assert.equal(attempts.length, 0);
  assert.equal(documents.size, 0);
});

test("a recipient lookup failure does not count as an FCM failure", async (t) => {
  const {documents, attempts, sent} = scoreboardSetup(t);
  const failing = {
    where: () => failing,
    limit: () => failing,
    get: async () => {
      throw new Error("lookup failed");
    },
  };
  t.mock.method(db, "collection", (name: string) =>
    name === "usersv2" ? failing : {add: async () => undefined},
  );
  const error = Object.getOwnPropertyDescriptor(logger, "error");
  Object.defineProperty(logger, "error", {
    configurable: true,
    value: () => undefined,
  });
  try {
    const ok = await sendNotification({
      ...personal,
      data: {route: "wall"},
      scoreKind: "post",
      fcmTarget: {topic: "u_u1"},
    });
    assert.equal(ok, false);
    assert.equal(sent.length, 0);
    assert.equal(attempts.length, 0);
    assert.equal(documents.size, 0);
  } finally {
    if (error) Object.defineProperty(logger, "error", error);
  }
});

test("scoreboard write failures do not fail an accepted push", async (t) => {
  const {attempts, sent} = scoreboardSetup(t, {failWrites: true});
  const warn = Object.getOwnPropertyDescriptor(logger, "warn");
  Object.defineProperty(logger, "warn", {
    configurable: true,
    value: () => undefined,
  });
  try {
    const ok = await sendNotification({
      ...personal,
      data: {route: "wall"},
      scoreKind: "post",
      fcmTarget: {token: "device-token"},
      pushOnly: true,
    });
    assert.equal(ok, true);
    assert.equal(sent.length, 1);
    assert.equal(attempts.length, 2);
  } finally {
    if (warn) Object.defineProperty(logger, "warn", warn);
  }
});

test("an account without a private session token keeps its inbox and gets only the nudge", async (t) => {
  const {inbox, sent} = personalSetup(t);
  const ok = await sendToUser(personal, {
    uid: "u1",
    email: "sam@example.com",
    legacyToken: "legacy-token",
  });
  assert.equal(ok, true);
  assert.equal(inbox.length, 1);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].condition, "'u_u1' in topics || 'u_u1_loc_v1' in topics");
});

test("an unbound legacy session token gets one content-free nudge", async (t) => {
  const {sent} = personalSetup(t, "old-token", false, "old-token", {});
  const ok = await sendToUser(
    {...personal, title: "Secret title", body: "Secret body", data: {route: "wall", wall_id: "w9", email: "a@b.c"}},
    {uid: "u1", email: "sam@example.com"},
  );
  assert.equal(ok, true);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].condition, "'u_u1' in topics || 'u_u1_loc_v1' in topics");
  assert.equal(sent[0].token, undefined);
  assert.equal(sent[0].topic, undefined);
  assert.deepEqual(sent[0].notification, {title: "Prism", body: "You have a new notification."});
  assert.deepEqual(sent[0].data, {route: "announcement"});
  assert.equal(sent[0].android?.collapseKey, "prism_inbox_nudge");
  assert.equal(sent[0].android?.notification?.tag, "prism_inbox_nudge");
  assert.equal(sent[0].apns?.headers?.["apns-collapse-id"], "prism_inbox_nudge");
});

test("a bound token gets the token push and no nudge", async (t) => {
  const {sent} = personalSetup(t, "session-token");
  await sendToUser(personal, {uid: "u1", email: "sam@example.com"});
  assert.equal(sent.length, 1);
  assert.equal(sent[0].token, "session-token");
  assert.equal(sent[0].condition, undefined);
});

test("a digest does not switch to a rotated token or send a nudge", async (t) => {
  const {inbox, sent} = personalSetup(t, "rotated-token", false, "rotated-token", undefined, true, {
    enabled: true,
    token: "rotated-token",
  });
  const ok = await sendToUser(personal, {
    uid: "u1",
    email: "sam@example.com",
    postAlertsToken: "expected-token",
  });

  assert.equal(ok, true);
  assert.equal(inbox.length, 1);
  assert.equal(sent.length, 0);
});

test("a digest does not send after post alerts are turned off", async (t) => {
  const {sent} = personalSetup(t, "session-token", false, "session-token", undefined, true, {
    enabled: false,
    token: "session-token",
  });
  await sendToUser(personal, {
    uid: "u1",
    email: "sam@example.com",
    postAlertsToken: "session-token",
  });

  assert.equal(sent.length, 0);
});

test("a same-token v1 session does not receive a digest or an inbox nudge", async (t) => {
  const {sent} = personalSetup(t, "session-token", true, "session-token", undefined, true, {
    enabled: true,
    token: "session-token",
  }, 1);
  await sendToUser(personal, {
    uid: "u1",
    email: "sam@example.com",
    postAlertsToken: "session-token",
  });

  assert.equal(sent.length, 0);
});

test("a digest session read failure rejects so the claim can retry", async (t) => {
  const readFailure = new Error("session read failed");
  const {sent} = personalSetup(t, "session-token", true, "session-token", undefined, true, {
    enabled: true,
    token: "session-token",
  }, 2, {session: readFailure});
  await assert.rejects(
    sendToUser(personal, {uid: "u1", email: "sam@example.com", postAlertsToken: "session-token"}),
    readFailure,
  );
  assert.equal(sent.length, 0);
});

test("a digest account read failure rejects so the claim can retry", async (t) => {
  const readFailure = new Error("account read failed");
  const {sent} = personalSetup(t, "session-token", true, "session-token", undefined, true, {
    enabled: true,
    token: "session-token",
  }, 2, {profile: readFailure});
  await assert.rejects(
    sendToUser(personal, {uid: "u1", email: "sam@example.com", postAlertsToken: "session-token"}),
    readFailure,
  );
  assert.equal(sent.length, 0);
});

test("a v2 digest token receives native localization", async (t) => {
  const {sent} = personalSetup(t, "session-token", true, "session-token", undefined, true, {
    enabled: true,
    token: "session-token",
  }, 2);
  const payload = {
    ...notificationCopyPayload({
      kind: "followDigest",
      artistName: "Asha",
      secondArtistName: "Ben",
      creatorCount: 2,
      wallCount: 5,
      tags: "Night",
    }),
    data: {route: "wall", wall_ids: "A1,B1,A2", notification_kind: "follow_digest"},
    modifier: "all",
    channelId: "posts",
  };
  await sendToUser(payload, {
    uid: "u1",
    email: "sam@example.com",
    postAlertsToken: "session-token",
  });

  assert.equal(sent.length, 1);
  assert.equal(sent[0].notification, undefined);
  assert.equal(sent[0].android?.notification?.titleLocKey, "notif_push_follow_digest_title_pair");
  const apsAlert = sent[0]?.apns?.payload?.aps?.alert;
  assert.ok(apsAlert && typeof apsAlert !== "string");
  assert.equal(apsAlert.titleLocKey, "notif_push_follow_digest_title_pair");
});

test("a v2 token keeps native localization for existing notification kinds", async (t) => {
  const {sent} = personalSetup(t, "session-token", true, "session-token", undefined, true, undefined, 2);
  await sendToUser({
    ...notificationCopyPayload({kind: "newFollower", followerName: "Asha"}),
    data: {route: "followers"},
    modifier: "all",
    channelId: "followers",
  }, {uid: "u1", email: "sam@example.com"});

  assert.equal(sent.length, 1);
  assert.equal(sent[0].notification, undefined);
  assert.equal(sent[0].android?.notification?.titleLocKey, "notif_push_new_follower_title");
});

test("a moderation nudge for an unbound admin carries no report details", async (t) => {
  const {sent} = personalSetup(t, "old-token", false, "old-token", {});
  await sendToUser({
    ...personal,
    data: {route: "wall", report_id: "r1", reporter_uid: "secret-user", reason: "private reason"},
    modifier: "admin@example.com",
    scoreKind: "moderation",
  }, {uid: "u1", email: "admin@example.com"});
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0].data, {route: "announcement"});
  assert.deepEqual(sent[0].notification, {title: "Prism", body: "You have a new notification."});
  assert.ok(!JSON.stringify(sent[0]).includes("r1"));
  assert.ok(!JSON.stringify(sent[0]).includes("secret-user"));
  assert.ok(!JSON.stringify(sent[0]).includes("private reason"));
});

test("an invalid private session token falls back to the nudge and keeps the inbox", async (t) => {
  const {inbox, sent} = personalSetup(t, {token: "not-an-fcm-token"});
  assert.equal(await sendToUser(personal, {uid: "u1", email: "sam@example.com", legacyToken: "legacy-token"}), true);
  assert.equal(inbox.length, 1);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].token, undefined);
  assert.equal(sent[0].condition, "'u_u1' in topics || 'u_u1_loc_v1' in topics");
});

test("a private session token without the current account binding falls back to the nudge", async (t) => {
  const {inbox, sent} = personalSetup(t, "old-token", false, "old-token", {version: 1, token: "stale-token"});
  assert.equal(await sendToUser(personal, {uid: "u1", email: "sam@example.com"}), true);
  assert.equal(inbox.length, 1);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].token, undefined);
  assert.equal(sent[0].condition, "'u_u1' in topics || 'u_u1_loc_v1' in topics");
});

test("a stored signed-out profile blocks personal push even if the caller omitted loggedOut", async (t) => {
  const {inbox, sent} = personalSetup(t, "session-token", false, "session-token", undefined, false);
  assert.equal(await sendToUser(personal, {uid: "u1", email: "sam@example.com"}), true);
  assert.equal(inbox.length, 1);
  assert.equal(sent.length, 0);
});

test("a personal push keeps the caller's collapse key", async (t) => {
  const {sent} = personalSetup(t, "session-token");
  await sendToUser(
    {...personal, collapseKey: "follow_1"},
    {uid: "u1", email: "sam@example.com"},
  );
  assert.equal(sent[0].android?.notification?.tag, "follow_1");
});

test("a signed-out or muted user keeps the inbox doc and gets no push", async (t) => {
  const {inbox, sent} = personalSetup(t, "session-token");
  await sendToUser(personal, {
    uid: "u1",
    email: "sam@example.com",
    loggedOut: true,
  });
  await sendToUser(personal, {uid: "u1", email: "sam@example.com"}, false);
  assert.equal(inbox.length, 2);
  assert.equal(sent.length, 0);
});

test("a recipient with no uid gets the inbox doc and no push", async (t) => {
  const {sent, inbox} = personalSetup(t);
  const ok = await sendToUser(personal, {email: "sam@example.com"});
  assert.equal(ok, true);
  assert.deepEqual(sent, []);
  assert.equal(inbox.length, 1);
});

test("a recipient lookup error gives no push and never falls back to the prefix topic", async (t) => {
  const {sent, inbox} = personalSetup(t);
  const failing = {
    where: () => failing,
    limit: () => failing,
    get: async () => {
      throw new Error("lookup failed");
    },
  };
  t.mock.method(db, "collection", (name: string) =>
    name === "usersv2" ?
      failing :
      {add: async (data: Record<string, unknown>) => inbox.push({data})},
  );
  await sendToUserByEmail(personal, "sam@example.com");
  assert.deepEqual(sent, []);
  assert.equal(inbox.length, 1);
});

test("sendToUser reports a failed delivery", async (t) => {
  personalSetup(t, "session-token");
  t.mock.method(admin.messaging(), "send", async () => {
    throw new Error("fcm down");
  });
  assert.equal(
    await sendToUser(personal, {
      uid: "u1",
      email: "sam@example.com",
      legacyToken: "x",
    }),
    false,
  );
});

test("a fixed docId writes one inbox doc that a retry rewrites", async (t) => {
  const {inbox} = personalSetup(t);
  await sendToUser(
    {...personal, docId: "streak_u1_2026-01-02"},
    {uid: "u1", email: "sam@example.com"},
    false,
  );
  await sendToUser(
    {...personal, docId: "streak_u1_2026-01-02"},
    {uid: "u1", email: "sam@example.com"},
    false,
  );
  assert.deepEqual(
    inbox.map((d) => d.id),
    ["streak_u1_2026-01-02", "streak_u1_2026-01-02"],
  );
});

test("structured copy stays beside legacy text in the inbox and push payload", async (t) => {
  const {inbox, sent} = personalSetup(t, "session-token");
  const payload = {
    ...notificationCopyPayload({kind: "newFollower", followerName: "Asha"}),
    data: {route: "follower"},
    modifier: "sam@example.com",
    channelId: "followers",
  };
  await sendToUser(payload, {uid: "u1", email: "sam@example.com"});

  assert.deepEqual(inbox[0].data.message, {
    kind: "newFollower",
    args: {followerName: "Asha"},
  });
  assert.equal(
    (inbox[0].data.notification as Record<string, unknown>).body,
    "Asha is now following you.",
  );
  assert.equal(sent[0].data?.notification_copy_kind, "newFollower");
  assert.equal(
    sent[0].data?.notification_args,
    JSON.stringify({followerName: "Asha"}),
  );
});

test("structured personal sends localize a capable session token", async (t) => {
  const {sent} = personalSetup(t, "session-token", true);
  const payload = {
    ...notificationCopyPayload({kind: "newFollower", followerName: "Asha"}),
    data: {route: "follower"},
    modifier: "sam@example.com",
    channelId: "followers",
  };

  await sendToUser(payload, {uid: "u1", email: "sam@example.com"});

  assert.equal(sent.length, 1);
  assert.equal(sent[0].token, "session-token");
  assert.equal(sent[0].notification, undefined);
  assert.equal(sent[0].android?.notification?.bodyLocKey, "notif_push_new_follower_body");
});

test("a capable direct token omits English notification fields", async (t) => {
  const {sent} = personalSetup(t, "session-token", true);
  const payload = {
    ...notificationCopyPayload({kind: "newFollower", followerName: "Asha"}),
    data: {route: "follower"},
    modifier: "sam@example.com",
    channelId: "followers",
  };

  await sendToUser(payload, {uid: "u1", email: "sam@example.com"});

  const direct = sent.find((message) => message.token === "session-token");
  assert.ok(direct);
  assert.equal(direct.notification, undefined);
  assert.equal(direct.android?.notification?.titleLocKey, "notif_push_new_follower_title");
  assert.equal(direct.data?.notification_copy_kind, "newFollower");
});

test("a stale localization marker does not classify a replaced token as capable", async (t) => {
  const {sent} = personalSetup(t, "replaced-token", true, "old-token");
  const payload = {
    ...notificationCopyPayload({kind: "newFollower", followerName: "Asha"}),
    data: {route: "follower"},
    modifier: "sam@example.com",
    channelId: "followers",
  };

  await sendToUser(payload, {uid: "u1", email: "sam@example.com"});

  const direct = sent.find((message) => message.token === "replaced-token");
  assert.ok(direct);
  assert.deepEqual(direct.notification, {
    title: "You have a new follower! 🎉",
    body: "Asha is now following you.",
  });
  assert.equal(direct.android?.notification?.titleLocKey, undefined);
});

test("new content report inbox retains detail while its push stays generic", async (t) => {
  const {inbox, sent} = personalSetup(t, "session-token");
  const payload = {
    ...notificationCopyPayload({
      kind: "newContentReport",
      contentType: "wall",
      reason: "spam",
      targetId: "wall-123",
    }),
    data: {route: "content_report"},
    modifier: "admin@example.com",
    channelId: "moderation",
  };
  await sendToUser(payload, {uid: "admin-uid", email: "admin@example.com"});

  assert.deepEqual(inbox[0].data.message, {
    kind: "newContentReport",
    args: {contentType: "wall", reason: "spam", targetId: "wall-123"},
  });
  assert.equal(
    (inbox[0].data.notification as Record<string, unknown>).body,
    "A new content report is ready for review.",
  );
  assert.equal(sent[0].data?.notification_copy_kind, undefined);
  assert.deepEqual(sent[0].data, {route: "content_report", channel_id: "moderation", push_kind: "moderation"});
  assert.deepEqual(sent[0].notification, {
    title: "Moderation update",
    body: "Open Prism to review.",
  });
});

test("sendNotification returns false when the broadcast push fails and true when none was asked for", async (t) => {
  t.mock.method(db, "collection", () => ({add: async () => undefined}));
  t.mock.method(admin.messaging(), "send", async () => {
    throw new Error("fcm down");
  });
  assert.equal(
    await sendNotification({...personal, modifier: "all", fcmTarget: {topic: "x"}}),
    false,
  );
  assert.equal(await sendNotification(personal), true);
});

test("pushes carry no app icon badge", () => {
  const message = fcmMessage({...personal, fcmTarget: {topic: "x"}});
  assert.equal(message.apns?.payload?.aps.badge, undefined);
  assert.equal(message.apns?.payload?.aps.sound, "default");
});

test("only string session tokens are accepted", () => {
  assert.equal(pickFcmToken(" s ", "l"), "s");
  assert.equal(pickFcmToken("", "l"), "");
  assert.equal(pickFcmToken({token: "bad"}, "l"), "");
  assert.equal(pickFcmToken(123, "l"), "");
});

const gallery: PushGallery = {
  wallIds: ["W1", "W2", "W3", "W4"],
  stripUrl: "https://img.example.com/push-gallery/v1/strip.jpg",
  heroUrl: "https://img.example.com/push-gallery/v1/hero.jpg",
  count: 4,
  thumbIndex: 2,
  tags: ["Night", "Neon"],
};

test("a gallery push sends the strip, count and thumb index, and Android shows the hero", () => {
  const message = fcmMessage({
    title: "t",
    body: "b",
    data: {route: "wall_of_the_day", wall_id: "w1", wall_ids: "W1,W2,W3,W4"},
    imageUrl: "https://img.example.com/previews/w1.img",
    gallery,
    modifier: "all",
    channelId: "wall_of_the_day",
    fcmTarget: {token: "t"},
  });
  assert.equal(message.data?.gallery, "1");
  assert.equal(message.data?.gallery_url, gallery.stripUrl);
  assert.equal(message.data?.gallery_count, "4");
  assert.equal(message.data?.gallery_thumb_index, "2");
  assert.equal(message.data?.imageUrl, undefined);
  assert.equal(message.data?.wall_ids, "W1,W2,W3,W4");
  assert.equal(message.android?.notification?.imageUrl, gallery.heroUrl);
  assert.equal(message.apns?.payload?.aps.mutableContent, true);
});

test("a single-image push without a gallery still asks iOS to attach its image", () => {
  const message = fcmMessage({
    title: "t",
    body: "b",
    data: {route: "wall_of_the_day", wall_id: "w1"},
    imageUrl: "https://img.example.com/previews/w1.img",
    modifier: "all",
    channelId: "wall_of_the_day",
    fcmTarget: {token: "t"},
  });
  assert.equal(message.data?.gallery, undefined);
  assert.equal(message.data?.gallery_url, undefined);
  assert.equal(message.android?.notification?.imageUrl, "https://img.example.com/previews/w1.img");
  assert.equal(message.apns?.payload?.aps.mutableContent, true);
});

test("a push with neither an image nor a gallery has no mutable content or Android image", () => {
  const message = fcmMessage({
    title: "t",
    body: "b",
    data: {route: "wall_of_the_day", wall_id: "w1"},
    modifier: "all",
    channelId: "wall_of_the_day",
    fcmTarget: {token: "t"},
  });
  assert.equal(message.apns?.payload?.aps.mutableContent, undefined);
  assert.equal(message.android?.notification?.imageUrl, undefined);
});

test("maximum WOTD galleries fit the topic limit for legacy and localized topic generations", () => {
  const ids = Array.from({length: 4}, (_, index) => `${index}${"x".repeat(199)}`);
  const imageUrl = `https://img.example.com/previews/${"a".repeat(64)}.img`;
  const stripUrl = `https://img.example.com/push-gallery/v1/${"b".repeat(64)}.jpg`;
  const tags = ["界".repeat(18), "闇".repeat(18), "光".repeat(18)].join(" · ");
  const boundedTags = `${"界".repeat(18)} · ${"闇".repeat(12)}`;
  const shareUrl = `https://prismwalls.com/share?${new URLSearchParams({
    id: ids[0],
    source: "prism",
    provider: "Prism",
    thumb: imageUrl,
  })}`;
  const payload = {
    ...notificationCopyPayload({kind: "wotdForAudience", wallTitle: tags}),
    data: {route: "wall_of_the_day", wall_id: ids[0], wall_ids: ids.join(","), url: shareUrl},
    imageUrl,
    gallery: {...gallery, wallIds: ids, stripUrl, heroUrl: stripUrl, tags: tags.split(" · ")},
    modifier: "all",
    channelId: "wall_of_the_day",
  };
  const messages = [
    fcmMessage({...payload, fcmTarget: {topic: "wall_of_the_day_utc_p0530"}}),
    fcmMessage({...payload, fcmTarget: {topic: "wall_of_the_day_utc_p0530_loc_v1"}}),
  ];

  for (const message of messages) {
    const alert = message.apns?.payload?.aps.alert ?? message.notification;
    const mappedAlert = typeof alert === "string" ? alert : alert ? {
      ...(alert.title !== undefined ? {title: alert.title} : {}),
      ...(alert.body !== undefined ? {body: alert.body} : {}),
      ...("titleLocKey" in alert && alert.titleLocKey ? {"title-loc-key": alert.titleLocKey} : {}),
      ...("titleLocArgs" in alert && alert.titleLocArgs ? {"title-loc-args": alert.titleLocArgs} : {}),
      ...("locKey" in alert && alert.locKey ? {"loc-key": alert.locKey} : {}),
      ...("locArgs" in alert && alert.locArgs ? {"loc-args": alert.locArgs} : {}),
    } : undefined;
    const apnsPayload = {
      ...message.data,
      aps: {
        ...(message.apns?.payload?.aps.sound ? {sound: message.apns.payload.aps.sound} : {}),
        ...(message.apns?.payload?.aps.mutableContent ? {"mutable-content": 1} : {}),
        ...(mappedAlert !== undefined ? {alert: mappedAlert} : {}),
      },
    };
    const payloadSizes = [
      Buffer.byteLength(JSON.stringify(message.data), "utf8"),
      Buffer.byteLength(JSON.stringify({data: message.data, notification: message.notification}), "utf8"),
      Buffer.byteLength(JSON.stringify({data: message.data, android: message.android?.notification}), "utf8"),
      Buffer.byteLength(JSON.stringify(apnsPayload), "utf8"),
    ];
    const target = "topic" in message ? message.topic : "token";
    assert.ok(Math.max(...payloadSizes) < 2048, `${target} payload is ${Math.max(...payloadSizes)} bytes`);
    assert.equal(message.data?.route, "wall_of_the_day");
    assert.equal(message.data?.wall_id, ids[0]);
    assert.ok((message.data?.wall_ids?.split(",").length ?? 0) >= 2);
    const copyArgs = JSON.parse(message.data?.notification_args ?? "{}") as {wallTitle?: string};
    assert.equal(copyArgs.wallTitle, boundedTags);
  }

  const localized = messages[1];
  assert.equal(localized.notification, undefined);
  assert.equal(localized.android?.notification?.titleLocKey, "notif_push_wotd_for_audience_title");
  assert.deepEqual(localized.android?.notification?.bodyLocArgs, [boundedTags]);
  const localizedAlert = localized.apns?.payload?.aps.alert;
  assert.ok(localizedAlert && typeof localizedAlert !== "string");
  assert.equal(localizedAlert.locKey, "notif_push_wotd_for_audience_body");
});

test("wall request filled copy shows the request text and localizes with it as the body argument", () => {
  const copy = renderNotificationCopy({kind: "wallRequestFilled", requestText: "Valorant Jett"});
  assert.equal(copy.title, "Your request is here");
  assert.equal(copy.body, "Valorant Jett");
  assert.deepEqual(nativeNotificationLocalization(copy), {
    titleKey: "notif_push_wall_request_filled_title",
    titleArgs: [],
    bodyKey: "notif_push_wall_request_filled_body",
    bodyArgs: ["Valorant Jett"],
  });
});

test("gallery drop copy localizes to the Drop title and the tags line", () => {
  assert.deepEqual(
    nativeNotificationLocalization(notificationCopyPayload({kind: "galleryDrop", wallCount: 7, tags: "Dreamy · Neon"}).message),
    {titleKey: "notif_push_drop_live_title", titleArgs: [], bodyKey: "notif_push_wotd_for_audience_body", bodyArgs: ["Dreamy · Neon"]},
  );
  assert.deepEqual(
    nativeNotificationLocalization(notificationCopyPayload({kind: "galleryDrop", wallCount: 7, tags: ""}).message),
    {titleKey: "notif_push_drop_live_title", titleArgs: [], bodyKey: "notif_push_drop_live_body", bodyArgs: ["7"]},
  );
  const english = notificationCopyPayload({kind: "galleryDrop", wallCount: 7, tags: "Dreamy · Neon"});
  assert.equal(english.title, "A new Drop is live");
  assert.equal(english.body, "Dreamy · Neon");
  const untagged = notificationCopyPayload({kind: "galleryDrop", wallCount: 7, tags: ""});
  assert.equal(untagged.body, "7 walls, this week only. Preview them before they are gone.");
});

test("follow digest copy picks its title shape and native keys", () => {
  const digest = (creatorCount: number, wallCount: number, tags: string) => notificationCopyPayload({
    kind: "followDigest",
    artistName: "Asha",
    secondArtistName: "Ben",
    creatorCount,
    wallCount,
    tags,
  });
  const one = digest(1, 1, "Night");
  assert.equal(one.title, "Asha posted a new wall");
  assert.equal(one.body, "Night");
  assert.deepEqual(nativeNotificationLocalization(one.message), {
    titleKey: "notif_push_follow_digest_title_one",
    titleArgs: ["Asha"],
    bodyKey: "notif_push_follow_digest_body",
    bodyArgs: ["Night"],
  });

  const solo = digest(1, 3, "Night");
  assert.equal(solo.title, "Asha posted 3 new walls");
  assert.equal(nativeNotificationLocalization(solo.message)?.titleKey, "notif_push_follow_digest_title_solo");
  assert.deepEqual(nativeNotificationLocalization(solo.message)?.titleArgs, ["Asha", "3"]);

  const pair = digest(2, 5, "Night");
  assert.equal(pair.title, "Asha and Ben posted 5 new walls");
  assert.equal(nativeNotificationLocalization(pair.message)?.titleKey, "notif_push_follow_digest_title_pair");
  assert.deepEqual(nativeNotificationLocalization(pair.message)?.titleArgs, ["Asha", "Ben", "5"]);

  const group = digest(4, 9, "Night");
  assert.equal(group.title, "Asha and 3 others posted 9 new walls");
  assert.equal(nativeNotificationLocalization(group.message)?.titleKey, "notif_push_follow_digest_title_group");
  assert.deepEqual(nativeNotificationLocalization(group.message)?.titleArgs, ["Asha", "3", "9"]);

  const untitled = digest(4, 9, "");
  assert.equal(untitled.body, "Tap to see them all.");
  assert.deepEqual(nativeNotificationLocalization(untitled.message), {
    titleKey: "notif_push_follow_digest_title_group",
    titleArgs: ["Asha", "3", "9"],
    bodyKey: "notif_push_follow_digest_body_untitled",
    bodyArgs: [],
  });
});

test("follow digest pushes keep literal copy for localization-v1 clients without its new resources", () => {
  const payload = {
    ...notificationCopyPayload({
      kind: "followDigest",
      artistName: "Asha",
      secondArtistName: "Ben",
      creatorCount: 2,
      wallCount: 5,
      tags: "Night",
    }),
    data: {route: "wall", wall_ids: "A1,B1,A2", notification_kind: "follow_digest"},
    modifier: "all",
    channelId: "posts",
    nativeLocalization: true,
    fcmTarget: {token: "token-v1"},
  };
  const message = fcmMessage(payload);

  assert.deepEqual(message.notification, {
    title: "Asha and Ben posted 5 new walls",
    body: "Night",
  });
  assert.equal(message.android?.notification?.titleLocKey, undefined);
  assert.equal(message.android?.notification?.bodyLocKey, undefined);
  assert.equal(message.apns?.payload?.aps.alert, undefined);
});

test("native localization v2 enables the follow-digest resources", () => {
  const payload = {
    ...notificationCopyPayload({
      kind: "followDigest",
      artistName: "Asha",
      secondArtistName: "Ben",
      creatorCount: 2,
      wallCount: 5,
      tags: "Night",
    }),
    data: {route: "wall"},
    modifier: "all",
    channelId: "posts",
    nativeLocalization: true,
    nativeLocalizationVersion: 2 as const,
    fcmTarget: {token: "token-v2"},
  };
  const message = fcmMessage(payload);

  assert.equal(message.notification, undefined);
  assert.equal(message.android?.notification?.titleLocKey, "notif_push_follow_digest_title_pair");
  const alert = message.apns?.payload?.aps.alert;
  assert.ok(alert && typeof alert !== "string");
  assert.equal(alert.titleLocKey, "notif_push_follow_digest_title_pair");
});

test("oversized follow digest payloads keep the gallery route and fit below the FCM limit", () => {
  const ids = Array.from({length: 12}, (_, index) => `${index}${"x".repeat(199)}`);
  const hugeName = "名".repeat(1200);
  const payload = {
    ...notificationCopyPayload({
      kind: "followDigest",
      artistName: hugeName,
      secondArtistName: hugeName,
      creatorCount: 2,
      wallCount: 12,
      tags: "Dreamy · Neon · Night",
    }),
    data: {route: "wall", wall_id: ids[0], wall_ids: ids.join(","), notification_kind: "follow_digest"},
    imageUrl: `https://img.example.com/previews/${"a".repeat(64)}.img`,
    modifier: "all",
    channelId: "posts",
    nativeLocalization: true,
    fcmTarget: {token: "token-v1"},
  };
  const messages = [
    fcmMessage(payload),
    fcmMessage({...payload, nativeLocalizationVersion: 2}),
  ];
  for (const message of messages) {
    const alert = message.apns?.payload?.aps.alert ?? message.notification;
    const mappedAlert = typeof alert === "string" ? alert : alert ? {
      ...(alert.title !== undefined ? {title: alert.title} : {}),
      ...(alert.body !== undefined ? {body: alert.body} : {}),
      ...("titleLocKey" in alert && alert.titleLocKey ? {"title-loc-key": alert.titleLocKey} : {}),
      ...("titleLocArgs" in alert && alert.titleLocArgs ? {"title-loc-args": alert.titleLocArgs} : {}),
      ...("locKey" in alert && alert.locKey ? {"loc-key": alert.locKey} : {}),
      ...("locArgs" in alert && alert.locArgs ? {"loc-args": alert.locArgs} : {}),
    } : undefined;
    const apnsPayload = {
      ...message.data,
      aps: {
        ...(message.apns?.payload?.aps.sound ? {sound: message.apns.payload.aps.sound} : {}),
        ...(message.apns?.payload?.aps.mutableContent ? {"mutable-content": 1} : {}),
        ...(mappedAlert !== undefined ? {alert: mappedAlert} : {}),
      },
    };
    const payloadSizes = [
      Buffer.byteLength(JSON.stringify(message.data), "utf8"),
      Buffer.byteLength(JSON.stringify({data: message.data, notification: message.notification}), "utf8"),
      Buffer.byteLength(JSON.stringify({data: message.data, android: message.android?.notification}), "utf8"),
      Buffer.byteLength(JSON.stringify(apnsPayload), "utf8"),
    ];
    assert.ok(Math.max(...payloadSizes) < 4096, `digest payload is ${Math.max(...payloadSizes)} bytes`);
    assert.equal(message.data?.route, "wall");
    assert.equal(message.data?.wall_id, ids[0]);
    assert.ok(message.data?.wall_ids?.startsWith(ids[0]));
    assert.ok((message.data?.wall_ids?.split(",").length ?? 0) >= 2);
    const args = JSON.parse(message.data?.notification_args ?? "{}") as {artistName?: string};
    assert.ok(Buffer.byteLength(args.artistName ?? "", "utf8") <= 80);
    const localizedAlert = message.apns?.payload?.aps.alert;
    if (localizedAlert && typeof localizedAlert !== "string" && localizedAlert.titleLocArgs) {
      assert.ok(Buffer.byteLength(localizedAlert.titleLocArgs[0] ?? "", "utf8") <= 80);
    }
    const androidTitleArgs = message.android?.notification?.titleLocArgs;
    if (androidTitleArgs) assert.ok(Buffer.byteLength(androidTitleArgs[0] ?? "", "utf8") <= 80);
  }
});

const topicSession = (fields: Record<string, unknown>) => ({
  "usersv2/u1/private/session": {fcmTokenBindingVersion: 1, ...fields},
});

test("an inbox write still rechecks a topic opt-out before FCM", async (t) => {
  const store = installFakeDb(t, {
    ...topicSession({fcmToken: "T", fcmTokenBindingToken: "T", topicAlerts: true, topicAlertsToken: "T"}),
    "usersv2/u1": {email: "u1@x.com", loggedIn: true},
  });
  const disableTopics = () => store.set("usersv2/u1/private/session", {
    ...store.get("usersv2/u1/private/session"), topicAlerts: false,
  });
  const collection = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => {
    const inbox = collection(name);
    if (name !== "notifications") return inbox;
    return {...inbox, add: async (data: admin.firestore.DocumentData) => {
      const ref = await inbox.add(data);
      disableTopics();
      return ref;
    }};
  });
  const transact = db.runTransaction.bind(db);
  t.mock.method(db, "runTransaction", async (action: (tx: admin.firestore.Transaction) => Promise<unknown>) => {
    const result = await transact(action);
    if ([...store.keys()].some((path) => path.startsWith("notifications/"))) {
      disableTopics();
    }
    return result;
  });
  const send = t.mock.method(admin.messaging(), "send", async () => "id");

  assert.equal(await sendToUser(personal, {
    uid: "u1", email: "u1@x.com", topicAlertsToken: "T",
  }), true);
  assert.equal(send.mock.callCount(), 0);
});

test("a digest cannot recreate its inbox entry after account deletion closes the barrier", async (t) => {
  const store = installFakeDb(t, {
    ...topicSession({fcmToken: "T", fcmTokenBindingToken: "T", topicAlerts: true, topicAlertsToken: "T"}),
    "usersv2/u1": {email: "u1@x.com", loggedIn: true},
  });
  const collection = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => {
    const original = collection(name);
    if (name !== "notifications") return original;
    return {
      doc: (id: string) => {
        store.set("creatorDeletionState/u1", {closed: true});
        return original.doc(id);
      },
    };
  });
  const send = t.mock.method(admin.messaging(), "send", async () => "id");

  assert.equal(await sendToUser({...personal, docId: "topic_digest_u1_day"}, {
    uid: "u1", email: "u1@x.com", topicAlertsToken: "T",
  }), true);
  assert.equal(store.has("notifications/topic_digest_u1_day"), false);
  assert.equal(send.mock.callCount(), 0);
});

test("userPushTokens returns the topic token only while the session has that exact opt-in", async (t) => {
  installFakeDb(t, topicSession({fcmToken: "T", fcmTokenBindingToken: "T", topicAlerts: false, topicAlertsToken: "T"}));
  assert.deepEqual(await userPushTokens("u1", undefined, undefined, undefined, "T"), []);

  installFakeDb(t, topicSession({fcmToken: "T", fcmTokenBindingToken: "T", topicAlerts: true, topicAlertsToken: "OLD"}));
  assert.deepEqual(await userPushTokens("u1", undefined, undefined, undefined, "T"), []);

  installFakeDb(t, topicSession({fcmToken: "T2", fcmTokenBindingToken: "T2", topicAlerts: true, topicAlertsToken: "T"}));
  assert.deepEqual(await userPushTokens("u1", undefined, undefined, undefined, "T"), []);

  installFakeDb(t, topicSession({fcmToken: "T", fcmTokenBindingToken: "T", topicAlerts: true, topicAlertsToken: "T"}));
  assert.deepEqual((await userPushTokens("u1", undefined, undefined, undefined, "T")).map((row) => row.token), ["T"]);
});

test("sendToUser with a topic token writes no inbox doc and sends no FCM after the session stops matching", async (t) => {
  const topic = TOPICS.get("category:Pastel") as Topic;
  const payload = topicDigestPayload({
    topics: [{topic, count: 2}],
    walls: [
      {id: "p1", thumb: "https://img.prismwalls.com/previews/p1.img", tags: []},
      {id: "p2", thumb: "https://img.prismwalls.com/previews/p2.img", tags: []},
    ],
  }, "u1", "2026-11-05", null);
  const recipient = {uid: "u1", email: "u1@x.com", topicAlertsToken: "T"};
  const base = topicSession({fcmToken: "T", fcmTokenBindingToken: "T", topicAlerts: true, topicAlertsToken: "T"});

  for (const session of [
    {...base["usersv2/u1/private/session"], fcmToken: "T2", fcmTokenBindingToken: "T2", topicAlertsToken: "T2"},
    {...base["usersv2/u1/private/session"], topicAlerts: false},
  ]) {
    const store = installFakeDb(t, {...base, "usersv2/u1": {email: "u1@x.com", loggedIn: true}});
    store.set("usersv2/u1/private/session", session);
    const send = t.mock.method(admin.messaging(), "send", async () => "id");

    assert.equal(await sendToUser({...payload, modifier: "u1@x.com"}, recipient), true);
    assert.equal([...store.keys()].some((path) => path.startsWith("notifications/")), false);
    assert.equal(send.mock.callCount(), 0);
  }
});

test("sendToUser writes one topic digest inbox entry and sends once to the bound token", async (t) => {
  const topic = TOPICS.get("category:Pastel") as Topic;
  const payload = topicDigestPayload({
    topics: [{topic, count: 2}],
    walls: [
      {id: "p1", thumb: "https://img.prismwalls.com/previews/p1.img", tags: []},
      {id: "p2", thumb: "https://img.prismwalls.com/previews/p2.img", tags: []},
    ],
  }, "u1", "2026-11-05", null);
  const observed = {reads: 0, writes: 0};
  const store = installFakeDb(t, {
    ...topicSession({fcmToken: "T", fcmTokenBindingToken: "T", topicAlerts: true, topicAlertsToken: "T"}),
    "usersv2/u1": {email: "u1@x.com", loggedIn: true},
  }, observed);
  const send = t.mock.method(admin.messaging(), "send", async () => "id");

  assert.equal(await sendToUser({...payload, modifier: "u1@x.com"}, {
    uid: "u1", email: "u1@x.com", topicAlertsToken: "T",
  }), true);

  assert.equal(store.has("notifications/topic_digest_u1_2026-11-05"), true);
  assert.equal(observed.writes, 3, "one inbox write plus one scoreboard write for each FCM outcome");
  assert.equal(send.mock.callCount(), 1);
  const message = send.mock.calls[0].arguments[0];
  assert.ok(message);
  assert.equal("token" in message, true);
  assert.equal("token" in message && message.token, "T");
});

test("sendNotificationWithOutcome distinguishes unregistered tokens and sendNotification keeps returning a boolean", async (t) => {
  const info = t.mock.method(logger, "info", () => undefined);
  const error = t.mock.method(logger, "error", () => undefined);
  const tokenPayload = {
    ...personal,
    modifier: "sam@example.com",
    fcmTarget: {token: "secret-fcm-token"},
    pushOnly: true,
  };

  let sendBehavior: () => Promise<string> = async () => "msg-1";
  t.mock.method(admin.messaging(), "send", () => sendBehavior());

  assert.equal(await sendNotificationWithOutcome(tokenPayload), "sent");
  assert.equal(await sendNotification(tokenPayload), true);

  sendBehavior = async () => {
    throw Object.assign(new Error("not registered"), {code: "messaging/registration-token-not-registered"});
  };
  info.mock.resetCalls();
  error.mock.resetCalls();
  assert.equal(await sendNotificationWithOutcome(tokenPayload), "unregistered");
  assert.equal(await sendNotification(tokenPayload), false);
  assert.equal(error.mock.callCount(), 0);
  assert.equal(info.mock.callCount(), 2);
  for (const call of info.mock.calls) {
    assert.ok(!JSON.stringify(call.arguments).includes("secret-fcm-token"));
  }

  for (const err of [
    new Error("fcm down"),
    Object.assign(new Error("unavailable"), {code: "messaging/unavailable"}),
    Object.assign(new Error("invalid"), {code: "messaging/invalid-registration-token"}),
  ]) {
    sendBehavior = async () => {
      throw err;
    };
    error.mock.resetCalls();
    assert.equal(await sendNotificationWithOutcome(tokenPayload), "failed");
    assert.equal(await sendNotification(tokenPayload), false);
    assert.equal(error.mock.callCount(), 2);
  }
});

test("a topic send that FCM answers with not registered stays a logged failure", async (t) => {
  t.mock.method(logger, "info", () => undefined);
  const error = t.mock.method(logger, "error", () => undefined);
  let failures = 2;
  const send = t.mock.method(admin.messaging(), "send", async () => {
    if (failures-- > 0) {
      throw Object.assign(new Error("not found"), {code: "messaging/registration-token-not-registered"});
    }
    return "msg-1";
  });
  const topicPayload = {...personal, modifier: "all", fcmTarget: {topic: "drops"}, pushOnly: true};

  assert.equal(await sendNotificationWithOutcome(topicPayload), "failed");
  assert.equal(send.mock.callCount(), 2);
  assert.equal(error.mock.callCount(), 2);

  // One of the two topic sends is enough for a delivered push.
  failures = 1;
  assert.equal(await sendNotification(topicPayload), true);
  assert.equal(await sendNotification({...topicPayload, fcmTarget: {topic: "u_abc"}}), false);
});

test("rate-limit retry records one send and one final scoreboard outcome", async (t) => {
  const {documents} = scoreboardSetup(t);
  t.mock.method(logger, "warn", () => undefined);
  t.mock.method(logger, "info", () => undefined);
  t.mock.method(logger, "error", () => undefined);
  const waits: number[] = [];
  t.mock.method(globalThis, "setTimeout", (fn: (...args: unknown[]) => void, ms?: number) => {
    waits.push(Number(ms));
    fn();
    return 0 as unknown as ReturnType<typeof setTimeout>;
  });
  let calls = 0;
  t.mock.method(admin.messaging(), "send", async () => {
    calls++;
    if (calls === 1) throw Object.assign(new Error("limit"), {code: "messaging/message-rate-exceeded"});
    if (calls >= 2 && calls <= 3) return "msg-1";
    throw Object.assign(new Error("limit"), {code: "messaging/message-rate-exceeded"});
  });
  const payload = {
    ...personal,
    data: {route: "wall_of_the_day"},
    scoreKind: "wotd",
    modifier: "all",
    fcmTarget: {topic: "wall_of_the_day_utc_p0530_loc_v1"},
    pushOnly: true,
    retryRateLimitMs: 60_000,
  };

  assert.equal(await sendNotificationWithOutcome(payload), "sent");
  assert.equal(calls, 2);
  assert.equal(waits.length, 1);
  assert.ok(waits[0] >= 60_000 && waits[0] < 75_000);

  // Without retryRateLimitMs, a rate limit fails immediately with no wait.
  calls = 3;
  assert.equal(await sendNotificationWithOutcome({...payload, retryRateLimitMs: undefined}), "failed");
  assert.equal(calls, 4);
  assert.equal(waits.length, 1);

  const totals = {sends: 0, accepts: 0, fails: 0};
  for (const data of documents.values()) {
    totals.sends += Number((data.sends as Record<string, number> | undefined)?.wotd ?? 0);
    totals.accepts += Number((data.accepts as Record<string, number> | undefined)?.wotd ?? 0);
    totals.fails += Number((data.fails as Record<string, number> | undefined)?.wotd ?? 0);
  }
  assert.deepEqual(totals, {sends: 2, accepts: 1, fails: 1});
});

test("apns-collapse-id hashes only keys over 64 UTF-8 bytes and keeps Android tag", () => {
  const build = (collapseKey: string) => fcmMessage({
    title: "t",
    body: "b",
    data: {route: "wall"},
    modifier: "all",
    channelId: "posts",
    collapseKey,
    fcmTarget: {token: "session-token"},
  });
  const collapseId = (msg: admin.messaging.Message) =>
    msg.apns?.headers?.["apns-collapse-id"];

  // Real-length upload key: deterministic, <= 64 bytes, prefixed with ck_, Android tag intact.
  const uploadKey = `wall_wall_${"a".repeat(28)}_1766000000000_${"photo_name_".repeat(7)}1234567890.jpg`;
  assert.ok(Buffer.byteLength(uploadKey, "utf8") > 64);
  const first = build(uploadKey);
  const second = build(uploadKey);
  const firstId = collapseId(first);
  assert.ok(firstId);
  assert.match(firstId, /^ck_[0-9a-f]{32}$/);
  assert.ok(Buffer.byteLength(firstId, "utf8") <= 64);
  assert.equal(firstId, collapseId(second));
  assert.equal(first.android?.notification?.tag, uploadKey);

  // Boundary: 64 bytes unchanged, 65 bytes hashed.
  const exact64 = "a".repeat(64);
  const over65 = "a".repeat(65);
  assert.equal(collapseId(build(exact64)), exact64);
  assert.equal(build(exact64).android?.notification?.tag, exact64);
  const over65Id = collapseId(build(over65));
  assert.ok(over65Id);
  assert.match(over65Id, /^ck_[0-9a-f]{32}$/);
  assert.ok(Buffer.byteLength(over65Id, "utf8") <= 64);
  assert.equal(build(over65).android?.notification?.tag, over65);

  // Multi-byte UTF-8: fewer than 64 JS chars, more than 64 UTF-8 bytes.
  const utf8Key = "壁".repeat(25);
  assert.equal(utf8Key.length, 25);
  assert.equal(Buffer.byteLength(utf8Key, "utf8"), 75);
  const utf8Id = collapseId(build(utf8Key));
  assert.ok(utf8Id);
  assert.match(utf8Id, /^ck_[0-9a-f]{32}$/);
  assert.ok(Buffer.byteLength(utf8Id, "utf8") <= 64);
  assert.equal(build(utf8Key).android?.notification?.tag, utf8Key);

  // Two long keys sharing the same first 64 bytes produce different headers.
  const sharedPrefix = `wall_wall_${"b".repeat(54)}`;
  assert.equal(Buffer.byteLength(sharedPrefix, "utf8"), 64);
  const variantA = `${sharedPrefix}_one`;
  const variantB = `${sharedPrefix}_two`;
  assert.notEqual(collapseId(build(variantA)), collapseId(build(variantB)));
});
