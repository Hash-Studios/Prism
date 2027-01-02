import {createHash} from "node:crypto";
import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {db as database, findUserByEmail} from "./common";
import {recordPushOutcome, scoreKindFor} from "./notificationScoreboard";
import type {PushGallery} from "./pushGallery";
import {
  isNativeLocalizationTopic,
  nativeLocalizationTopic,
  nativeNotificationLocalization,
  notificationCopyPayload,
  type RenderedNotificationCopy,
} from "./notificationCatalog";

export interface NotificationData extends Record<string, string> {
  route: string;
}

export interface NotificationPayload {
  title: string;
  body: string;
  message?: RenderedNotificationCopy;
  data: NotificationData;
  imageUrl?: string;
  /** Determines which users see this notification in their in-app inbox.
   *  Values: "all" | "premium" | "free" | appVersion | userEmail */
  modifier: string;
  channelId: string;
  /** FCM delivery target. Omit for in-app-only (no push). */
  fcmTarget?: { topic: string } | { token: string } | { condition: string };
  /** If true, only send FCM push; do not write an in-app notification doc.
   *  Use for e.g. follower broadcasts where one doc per recipient would not scale. */
  pushOnly?: boolean;
  /** Pushes with the same key replace each other on the device during retry or duplicate delivery. */
  collapseKey?: string;
  /** Fixed inbox doc id, so a retried or repeated event rewrites one doc instead of adding another. */
  docId?: string;
  /** Scoreboard kind. When omitted, the route is used. Unknown routes are not counted. */
  scoreKind?: string;
  /** Sends localized resource keys without common English strings for capable native clients. */
  nativeLocalization?: boolean;
  /** Native resource version negotiated by this token. Topic localization remains at version 1. */
  nativeLocalizationVersion?: 1 | 2;
  /** Android shows `heroUrl`; the iOS service extension shows `stripUrl` with wall `thumbIndex` as the thumbnail. */
  gallery?: PushGallery;
  /** Wait this long plus up to 15 s of jitter, then retry once on messaging/message-rate-exceeded. */
  retryRateLimitMs?: number;
}

export function notificationDocument(payload: NotificationPayload) {
  return {
    notification: {title: payload.title, body: payload.body},
    ...(payload.message ? {message: {kind: payload.message.kind, args: payload.message.args}} : {}),
    data: {
      route: payload.data.route,
      imageUrl: payload.imageUrl ?? "",
      url: payload.data.url ?? "",
      pageName: payload.data.pageName ?? "",
      arguments: [],
      ...Object.fromEntries(
        Object.entries(payload.data).filter(([k]) => !["route", "url", "pageName"].includes(k)),
      ),
    },
    modifier: payload.modifier,
    pushHandled: true,
    createdAt: admin.firestore.Timestamp.now(),
  };
}

/**
 * An inbox entry that a transaction writes together with the change it reports. `onNotificationCreated` claims it and
 * pushes it once. A transaction that deletes the entry before the claim also stops the push.
 */
export function queuedNotificationDocument(payload: PersonalPayload) {
  return {
    ...notificationDocument(payload),
    pushHandled: false,
    ...(payload.collapseKey ? {collapseKey: payload.collapseKey} : {}),
  };
}

/** `unregistered` means FCM said the device token is gone. A topic or condition send never returns it. */
export type PushOutcome = "sent" | "unregistered" | "failed";

const UNREGISTERED_TOKEN_CODE = "messaging/registration-token-not-registered";
const RATE_LIMIT_CODE = "messaging/message-rate-exceeded";
const RATE_LIMIT_JITTER_MS = 15_000;

/**
 * Core notification helper — used by every Cloud Function that needs to
 * send a notification. It attempts two independent operations:
 *   1. Writes a document to the `notifications` Firestore collection so the
 *      notification appears in the user's in-app inbox.
 *   2. Sends an FCM push via the Admin SDK (unless fcmTarget is omitted).
 *
 * The Firestore document schema matches what InAppNotif.fromSnapshot()
 * expects in the Flutter client.
 */
export async function sendNotification(
  payload: NotificationPayload,
): Promise<boolean> {
  return (await sendNotificationWithOutcome(payload)) === "sent";
}

/** Same as `sendNotification`, for a caller that treats a token that is gone differently from a failed push. */
export async function sendNotificationWithOutcome(
  payload: NotificationPayload,
): Promise<PushOutcome> {
  const db = admin.firestore();

  if (!payload.pushOnly) {
    try {
      const inbox = db.collection("notifications");
      const doc = notificationDocument(payload);
      if (payload.docId) {
        await inbox.doc(payload.docId).set(doc);
      } else {
        await inbox.add(doc);
      }
    } catch (err) {
      logger.error("Failed to write notification doc to Firestore.", {
        err,
        route: payload.data.route,
      });
      // Do not throw: still attempt the FCM push.
    }
  }

  if (!payload.fcmTarget) {
    return "sent";
  }

  if (
    "topic" in payload.fcmTarget &&
    !isNativeLocalizationTopic(payload.fcmTarget.topic)
  ) {
    const legacy = sendPush(payload, payload.fcmTarget);
    const localized = sendPush(
      {...payload, nativeLocalization: true},
      {topic: nativeLocalizationTopic(payload.fcmTarget.topic)},
    );
    const results = await Promise.all([legacy, localized]);
    return results.includes("sent") ? "sent" : "failed";
  }
  return sendPush(payload, payload.fcmTarget);
}

async function sendPush(
  payload: NotificationPayload,
  fcmTarget: NonNullable<NotificationPayload["fcmTarget"]>,
): Promise<PushOutcome> {
  const messaging = admin.messaging();
  if ("topic" in fcmTarget && fcmTarget.topic.startsWith("u_")) {
    logger.warn("Refusing to send a personal notification to a UID topic.", {
      route: payload.data.route,
    });
    return "failed";
  }
  if (
    "condition" in fcmTarget &&
    (payload.modifier.includes("@") || /['"]u_[^'"]*['"]\s+in\s+topics/.test(fcmTarget.condition))
  ) {
    logger.warn("Refusing a personal or UID-topic condition target.", {
      route: payload.data.route,
    });
    return "failed";
  }
  if ("topic" in fcmTarget && payload.modifier.includes("@")) {
    const legacyTopic = isNativeLocalizationTopic(fcmTarget.topic) ?
      fcmTarget.topic.slice(0, -"_loc_v1".length) :
      fcmTarget.topic;
    const isFollowerTopic = legacyTopic.endsWith("_posts") || legacyTopic.startsWith("posts_");
    if (legacyTopic === emailToTopic(payload.modifier) || !isFollowerTopic) {
      logger.warn(
        "Refusing to push a personal notification to an audience topic.",
        {route: payload.data.route},
      );
      return "sent";
    }
    if (!payload.pushOnly) {
      try {
        const user = await findUserByEmail(payload.modifier);
        if (isLoggedOut(user?.data())) return "sent";
      } catch (err) {
        logger.error("Failed to resolve the personal notification recipient.", {
          err,
          route: payload.data.route,
        });
        return "failed";
      }
    }
  }

  const message = fcmMessage({...payload, fcmTarget});
  const kind = scoreKindFor(payload);
  const gallery = Boolean(payload.gallery);
  const targetType = "token" in fcmTarget ? "token" : "topic" in fcmTarget ? "topic" : "condition";
  try {
    if (kind) await recordPushOutcome(kind, "sends", new Date(), gallery);
    let messageId: string;
    try {
      messageId = await messaging.send(message);
    } catch (err) {
      const code = (err as {code?: unknown} | null)?.code;
      const waitMs = payload.retryRateLimitMs;
      if (!waitMs || !Number.isFinite(waitMs) || waitMs <= 0 || code !== RATE_LIMIT_CODE) throw err;
      const delayMs = waitMs + Math.floor(Math.random() * RATE_LIMIT_JITTER_MS);
      logger.warn("FCM push rate-limited; retrying once.", {
        route: payload.data.route,
        kind,
        code,
        delayMs,
        targetType,
      });
      await new Promise((resolve) => setTimeout(resolve, delayMs));
      messageId = await messaging.send(message);
    }
    if (kind) await recordPushOutcome(kind, "accepts", new Date(), gallery);
    logger.info("FCM push sent.", {
      messageId,
      route: payload.data.route,
      kind,
      targetType,
    });
    return "sent";
  } catch (err) {
    if (kind) await recordPushOutcome(kind, "fails", new Date(), gallery);
    const code = (err as {code?: unknown} | null)?.code;
    // The Admin SDK maps every FCM 404 to this code, so on a topic it is a real failure, not an uninstalled app.
    if ("token" in fcmTarget && code === UNREGISTERED_TOKEN_CODE) {
      logger.info("FCM push skipped: token is not registered.", {
        route: payload.data.route,
        kind,
        code,
      });
      return "unregistered";
    }
    // As an argument, not a field: an Error in a field is logged as {}.
    logger.error("Failed to send FCM push.", err, {route: payload.data.route, kind});
    return "failed";
  }
}

/** APNs caps apns-collapse-id at 64 UTF-8 bytes; hash longer keys with a dedicated prefix. */
function apnsCollapseId(key: string): string {
  if (Buffer.byteLength(key, "utf8") <= 64) return key;
  return `ck_${createHash("sha256").update(key).digest("hex").slice(0, 32)}`;
}

/** Builds the FCM message for a payload that has a delivery target. */
export function fcmMessage(
  payload: NotificationPayload & {
    fcmTarget: NonNullable<NotificationPayload["fcmTarget"]>;
  },
): admin.messaging.Message {
  const bounded = (value: unknown, bytes: number) => {
    let result = "";
    for (const character of String(value ?? "")) {
      if (Buffer.byteLength(result + character, "utf8") > bytes) break;
      result += character;
    }
    return result;
  };
  const outgoing = payload.message?.kind === "followDigest" ? {
    ...payload,
    ...notificationCopyPayload({
      kind: "followDigest",
      artistName: bounded(payload.message.args.artistName, 80),
      secondArtistName: bounded(payload.message.args.secondArtistName, 80),
      creatorCount: Number(payload.message.args.creatorCount ?? 0),
      wallCount: Number(payload.message.args.wallCount ?? 0),
      tags: bounded(payload.message.args.tags, 120),
    }),
  } : payload.message?.kind === "folderDigest" ? {
    ...payload,
    ...notificationCopyPayload({
      kind: "folderDigest",
      folderName: bounded(payload.message.args.folderName, 80),
      folderCount: Number(payload.message.args.folderCount ?? 0),
      wallCount: Number(payload.message.args.wallCount ?? 0),
      tags: bounded(payload.message.args.tags, 120),
    }),
  } : payload.message?.kind === "wotdForAudience" ? {
    ...payload,
    ...notificationCopyPayload({
      kind: "wotdForAudience",
      wallTitle: bounded(payload.message.args.wallTitle, 96),
    }),
  } : payload.message?.kind === "wallRequestFilled" ? {
    ...payload,
    ...notificationCopyPayload({
      kind: "wallRequestFilled",
      requestText: bounded(payload.message.args.requestText, 320),
    }),
  } : payload;
  const kind = scoreKindFor(outgoing);
  const nativeCopy = outgoing.message ?
    nativeNotificationLocalization(outgoing.message) :
    null;
  const targetIsLocalized =
    "topic" in outgoing.fcmTarget &&
    isNativeLocalizationTopic(outgoing.fcmTarget.topic);
  const nativeLocalization =
    Boolean(outgoing.nativeLocalization || targetIsLocalized) &&
    Boolean(nativeCopy) &&
    (outgoing.message?.kind !== "followDigest" || (outgoing.nativeLocalizationVersion ?? 1) >= 2);
  const gallery = outgoing.gallery;
  const androidImage = gallery?.heroUrl ?? outgoing.imageUrl;
  const message: admin.messaging.Message = {
    ...(nativeLocalization ?
      {} :
      {notification: {title: outgoing.title, body: outgoing.body}}),
    data: {
      ...outgoing.data,
      ...(outgoing.message ?
        {
          notification_kind: outgoing.data.notification_kind ?? "generic",
          notification_copy_kind: outgoing.message.kind,
          notification_args: JSON.stringify(outgoing.message.args),
        } :
        {}),
      ...(kind ? {push_kind: kind} : {}),
      channel_id: outgoing.channelId,
      ...(outgoing.imageUrl && !gallery ? {imageUrl: outgoing.imageUrl} : {}),
      ...(gallery ?
        {
          gallery: "1",
          gallery_url: gallery.stripUrl,
          gallery_count: String(gallery.count),
          gallery_thumb_index: String(gallery.thumbIndex),
        } :
        {}),
    },
    android: {
      notification: {
        channelId: outgoing.channelId,
        clickAction: "FLUTTER_NOTIFICATION_CLICK",
        ...(androidImage ? {imageUrl: androidImage} : {}),
        ...(outgoing.collapseKey ? {tag: outgoing.collapseKey} : {}),
        ...(nativeLocalization && nativeCopy ?
          {
            titleLocKey: nativeCopy.titleKey,
            ...(nativeCopy.titleArgs.length > 0 ?
              {titleLocArgs: nativeCopy.titleArgs} :
              {}),
            bodyLocKey: nativeCopy.bodyKey,
            ...(nativeCopy.bodyArgs.length > 0 ?
              {bodyLocArgs: nativeCopy.bodyArgs} :
              {}),
          } :
          {}),
      },
      priority: "high",
    },
    apns: {
      ...(outgoing.collapseKey ?
        {headers: {"apns-collapse-id": apnsCollapseId(outgoing.collapseKey)}} :
        {}),
      payload: {
        aps: {
          sound: "default",
          // The service extension attaches the image. It runs only for an alert with mutable-content.
          ...(outgoing.imageUrl || gallery ? {mutableContent: true} : {}),
          ...(nativeLocalization && nativeCopy ?
            {
              alert: {
                titleLocKey: nativeCopy.titleKey,
                ...(nativeCopy.titleArgs.length > 0 ?
                  {titleLocArgs: nativeCopy.titleArgs} :
                  {}),
                locKey: nativeCopy.bodyKey,
                ...(nativeCopy.bodyArgs.length > 0 ?
                  {locArgs: nativeCopy.bodyArgs} :
                  {}),
              },
            } :
            {}),
        },
      },
    },
    ...outgoing.fcmTarget,
  };

  // Topic messages cap at 2 KiB; leave room for transport encoding below both topic and direct-token limits.
  const payloadLimit = "topic" in outgoing.fcmTarget ? 1950 : 3900;
  const wireSize = () => {
    const aps = message.apns?.payload?.aps;
    const rawAlert = aps?.alert ?? message.notification;
    const alert = typeof rawAlert === "string" ? rawAlert : rawAlert ? {
      ...(rawAlert.title !== undefined ? {title: rawAlert.title} : {}),
      ...(rawAlert.body !== undefined ? {body: rawAlert.body} : {}),
      ...("titleLocKey" in rawAlert && rawAlert.titleLocKey ? {"title-loc-key": rawAlert.titleLocKey} : {}),
      ...("titleLocArgs" in rawAlert && rawAlert.titleLocArgs ? {"title-loc-args": rawAlert.titleLocArgs} : {}),
      ...("locKey" in rawAlert && rawAlert.locKey ? {"loc-key": rawAlert.locKey} : {}),
      ...("locArgs" in rawAlert && rawAlert.locArgs ? {"loc-args": rawAlert.locArgs} : {}),
    } : undefined;
    const apnsPayload = {
      ...message.data,
      aps: {
        ...(aps?.sound ? {sound: aps.sound} : {}),
        ...(aps?.mutableContent ? {"mutable-content": 1} : {}),
        ...(alert !== undefined ? {alert} : {}),
      },
    };
    return Math.max(
      Buffer.byteLength(JSON.stringify({
        data: message.data,
        ...(message.notification ? {notification: message.notification} : {}),
      }), "utf8"),
      Buffer.byteLength(JSON.stringify({data: message.data, android: message.android?.notification}), "utf8"),
      Buffer.byteLength(JSON.stringify(apnsPayload), "utf8"),
    );
  };
  const wallIds = message.data?.wall_ids?.split(",");
  if (wallIds && wallIds.length > 1 && wireSize() >= payloadLimit) {
    while (wallIds.length > 2 && wireSize() >= payloadLimit) {
      wallIds.pop();
      if (message.data) message.data.wall_ids = wallIds.join(",");
    }
    if (wireSize() >= payloadLimit && message.data) delete message.data.wall_ids;
  }

  return message;
}

export type PersonalPayload = Omit<NotificationPayload, "fcmTarget">;

export interface PushRecipient {
  uid?: string;
  email: string;
  loggedOut?: boolean;
  /** When set, deliver only if this exact post-alert token is still enabled in the private session. */
  postAlertsToken?: string;
  /** When set, deliver only if this exact folder-alert token is still enabled in the private session. */
  folderAlertsToken?: string;
  /** When set, deliver only if this exact topic-alert token is still enabled in the private session. */
  topicAlertsToken?: string;
  /** Deprecated legacy token input. Kept for caller compatibility; never used for delivery. */
  legacyToken?: unknown;
}

export interface UserPushToken {
  token: string;
  nativeLocalization: boolean;
  nativeLocalizationVersion?: 1 | 2;
}

export const FCM_TOKEN_BINDING_VERSION = 1;

/** Reads only string tokens from private/session. */
export function pickFcmToken(
  sessionToken: unknown,
  legacyToken: unknown,
): string {
  void legacyToken;
  return typeof sessionToken === "string" ? sessionToken.trim() : "";
}

export async function userPushTokens(
  uid: string,
  legacyToken: unknown,
  expectedPostAlertsToken?: string,
  expectedFolderAlertsToken?: string,
  expectedTopicAlertsToken?: string,
): Promise<UserPushToken[]> {
  let session: Record<string, unknown> | undefined;
  try {
    session = (
      await database.doc(`usersv2/${uid}/private/session`).get()
    ).data();
  } catch (err) {
    logger.warn("Could not read the session FCM token.", {uid, err});
    if (expectedPostAlertsToken || expectedFolderAlertsToken || expectedTopicAlertsToken) throw err;
  }
  return sessionPushTokens(session, legacyToken, expectedPostAlertsToken, expectedFolderAlertsToken,
    expectedTopicAlertsToken);
}

function sessionPushTokens(
  session: Record<string, unknown> | undefined,
  legacyToken: unknown,
  expectedPostAlertsToken?: string,
  expectedFolderAlertsToken?: string,
  expectedTopicAlertsToken?: string,
): UserPushToken[] {
  const sessionToken = pickFcmToken(session?.fcmToken, legacyToken);
  if (expectedPostAlertsToken && (session?.postAlerts !== true ||
    session?.postAlertsToken !== expectedPostAlertsToken || sessionToken !== expectedPostAlertsToken ||
    session?.notificationLocalizationVersion !== 2 ||
    session?.notificationLocalizationToken !== expectedPostAlertsToken)) return [];
  if (expectedFolderAlertsToken && (session?.folderAlerts !== true ||
    session?.folderAlertsToken !== expectedFolderAlertsToken || sessionToken !== expectedFolderAlertsToken)) return [];
  if (expectedTopicAlertsToken && (session?.topicAlerts !== true ||
    session?.topicAlertsToken !== expectedTopicAlertsToken || sessionToken !== expectedTopicAlertsToken)) return [];
  if (sessionToken) {
    if (
      session?.fcmTokenBindingVersion !== FCM_TOKEN_BINDING_VERSION ||
      session?.fcmTokenBindingToken !== sessionToken
    ) return [];
    const localizationVersion = session?.notificationLocalizationToken === sessionToken &&
      (session?.notificationLocalizationVersion === 1 || session?.notificationLocalizationVersion === 2) ?
      session.notificationLocalizationVersion : undefined;
    return [{
      token: sessionToken,
      nativeLocalization: localizationVersion !== undefined,
      ...(localizationVersion !== undefined ? {nativeLocalizationVersion: localizationVersion} : {}),
    }];
  }
  return [];
}

async function userCanReceivePersonalPush(
  uid: string, throwOnReadError = false, checkDeletion = false,
): Promise<boolean> {
  try {
    const [account, barrier] = await Promise.all([
      database.doc(`usersv2/${uid}`).get(),
      checkDeletion ? database.doc(`creatorDeletionState/${uid}`).get() : Promise.resolve(undefined),
    ]);
    const user = account.data();
    return Boolean(user) && user?.loggedIn !== false &&
      (!checkDeletion || (user?.deleted !== true && barrier?.data()?.closed !== true));
  } catch (err) {
    logger.warn("Could not confirm the personal push recipient account.", {uid, err});
    if (throwOnReadError) throw err;
    return false;
  }
}

/** Same key on every push of one event, so a retry replaces the existing device notification. */
function personalCollapseKey(payload: PersonalPayload): string {
  const hash = createHash("sha1")
    .update(JSON.stringify([payload.title, payload.body, payload.data]))
    .digest("hex")
    .slice(0, 16);
  return `p_${hash}`;
}

async function writeDigestInbox(payload: PersonalPayload, uid: string, recipient: PushRecipient): Promise<boolean> {
  const inbox = database.collection("notifications");
  const ref = payload.docId ? inbox.doc(payload.docId) : inbox.doc();
  return database.runTransaction(async (tx) => {
    const [account, barrier, session] = await tx.getAll(
      database.doc(`usersv2/${uid}`),
      database.doc(`creatorDeletionState/${uid}`),
      database.doc(`usersv2/${uid}/private/session`),
    );
    const user = account.data();
    if (!user || user.loggedIn === false || user.deleted === true || barrier.data()?.closed === true) return false;
    if (sessionPushTokens(session.data(), recipient.legacyToken, recipient.postAlertsToken, recipient.folderAlertsToken,
      recipient.topicAlertsToken).length === 0) return false;
    tx.set(ref, notificationDocument(payload));
    return true;
  });
}

/**
 * Writes the in-app doc (unless pushOnly), then pushes only to the user's private session FCM token. The email-prefix
 * topic is shared by every address with the same prefix, so personal payloads never go there. Returns false when a
 * push failed; an account without a bound session token keeps its inbox entry and gets only the legacy inbox nudge.
 */
export async function sendToUser(
  payload: PersonalPayload,
  recipient: PushRecipient,
  pushEnabled = true,
): Promise<boolean> {
  const inboxPayload = {...payload, fcmTarget: undefined};
  const alertsToken = recipient.folderAlertsToken || recipient.topicAlertsToken;
  if (alertsToken) {
    if (!recipient.uid || !pushEnabled || recipient.loggedOut) return true;
    if (!payload.pushOnly && !(await writeDigestInbox(inboxPayload, recipient.uid, recipient))) return true;
  } else {
    await sendNotification(inboxPayload);
  }
  if (!pushEnabled || recipient.loggedOut) return true;

  let pushPayload: PersonalPayload = inboxPayload;
  if (scoreKindFor(payload) === "moderation") {
    const reportId = typeof payload.data.report_id === "string" ? payload.data.report_id : "";
    pushPayload = {
      ...inboxPayload,
      title: reportId ? "Content report needs review" : "Moderation update",
      body: reportId ? "A content report is waiting for review." : "Open Prism to review.",
      message: undefined,
      imageUrl: undefined,
      data: {route: "content_report", ...(reportId ? {report_id: reportId} : {})},
      nativeLocalization: false,
    };
  }

  if (!recipient.uid) {
    logger.warn("No uid for the recipient, skipping the personal push.", {
      route: payload.data.route,
    });
    return true;
  }
  if (!(await userCanReceivePersonalPush(recipient.uid, Boolean(recipient.postAlertsToken || alertsToken),
    Boolean(alertsToken)))) return true;
  const collapseKey = payload.collapseKey ?? personalCollapseKey(payload);
  const targets: Array<{
    fcmTarget: NonNullable<NotificationPayload["fcmTarget"]>;
    nativeLocalization?: boolean;
    nativeLocalizationVersion?: 1 | 2;
  }> = [
    ...(await userPushTokens(recipient.uid, recipient.legacyToken, recipient.postAlertsToken, recipient.folderAlertsToken,
      recipient.topicAlertsToken)).map(
      ({token, nativeLocalization, nativeLocalizationVersion}) => ({
        fcmTarget: {token},
        nativeLocalization,
        nativeLocalizationVersion,
      }),
    ),
  ];
  const results = await Promise.all(
    targets.map(({fcmTarget, nativeLocalization, nativeLocalizationVersion}) =>
      sendNotification({
        ...pushPayload,
        collapseKey,
        fcmTarget,
        nativeLocalization,
        nativeLocalizationVersion,
        pushOnly: true,
      }),
    ),
  );
  if (targets.length === 0) {
    return recipient.postAlertsToken || alertsToken ? true : sendInboxNudge(recipient.uid, payload.data.route);
  }
  return results.some(Boolean);
}

/** Temporary: builds up to v3.9.0 lack token binding and only hear UID topics. Remove after adoption. */
async function sendInboxNudge(uid: string, route: string): Promise<boolean> {
  const topic = userIdToTopic(uid);
  const collapseKey = "prism_inbox_nudge";
  try {
    await admin.messaging().send({
      condition: `'${topic}' in topics || '${topic}_loc_v1' in topics`,
      notification: {title: "Prism", body: "You have a new notification."},
      data: {route: "announcement"},
      android: {collapseKey, notification: {tag: collapseKey}},
      apns: {headers: {"apns-collapse-id": collapseKey}},
    });
    logger.info("Sent the inbox nudge to an unbound recipient.", {route});
    return true;
  } catch (err) {
    logger.warn("Failed to send the inbox nudge.", {err, route});
    return false;
  }
}

/** Like sendToUser, for a recipient known only by email (admins, campaign and inbox audiences). */
export async function sendToUserByEmail(
  payload: PersonalPayload,
  email: string,
  pushEnabled = true,
): Promise<boolean> {
  let user: admin.firestore.QueryDocumentSnapshot | null = null;
  try {
    user = await findUserByEmail(email);
  } catch (err) {
    logger.warn(
      "Could not resolve the recipient; skipping the personal push.",
      {emailHash: emailHash(email), err},
    );
  }
  const data = user?.data();
  return sendToUser(
    payload,
    {
      uid: user?.id,
      email,
      loggedOut: isLoggedOut(data),
      legacyToken: data?.fcmToken,
    },
    pushEnabled,
  );
}

export function isLoggedOut(user: { loggedIn?: unknown } | undefined): boolean {
  return user?.loggedIn === false;
}

const INVALID_TOPIC_CHARS = /[^a-zA-Z0-9\-_.~%]/g;

/**
 * Extracts the FCM-safe topic name from an email address.
 * FCM topics must match [a-zA-Z0-9-_.~%]+. Unsafe chars are stripped, not
 * replaced, to match what the app subscribes to (followersTopicFromEmail).
 */
export function emailToTopic(email: string): string {
  return email.split("@")[0].replace(INVALID_TOPIC_CHARS, "");
}

export function userIdToTopic(uid: string): string {
  return `u_${uid.replace(INVALID_TOPIC_CHARS, "")}`;
}

/** Topic of the followers of one creator. Unlike the email prefix topic it cannot collide across creators. */
export function postsTopic(uid: string): string {
  return `posts_${uid.replace(INVALID_TOPIC_CHARS, "")}`;
}

/** Short stable id of an email for logs, so a log line never holds the address. */
export function emailHash(email: string): string {
  return createHash("sha1")
    .update(email.trim().toLowerCase())
    .digest("hex")
    .slice(0, 16);
}
