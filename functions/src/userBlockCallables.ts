import * as admin from "firebase-admin";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {logger} from "firebase-functions/v2";
import {accountUid} from "./callerAccount";
import {db, readDailyCount, CALLABLE_REGIONS, utcDateString} from "./common";
import {applyFollowEdge} from "./profiles";
import {removeFolderFollowsBetween} from "./publicFolders";
import {removeFolderMembershipsBetween} from "./sharedFolders";

const USERS_V2 = "usersv2";
const BLOCKED_USERS = "blockedUsers";
const RATE_DAILY = "userBlockRateDaily";
const RATE_TARGET = "userBlockRateByTarget";
const CONTENT_REPORTS = "contentReports";

const MAX_ACTIONS_PER_DAY = 200;
const MIN_MS_BETWEEN_SAME_TARGET = 60 * 1000;

const MAX_UID_LEN = 128;

function normalizeUid(raw: unknown): string {
  if (typeof raw !== "string") {
    throw new HttpsError("invalid-argument", "targetUserId must be a string.");
  }
  const t = raw.trim();
  if (t.length === 0 || t.length > MAX_UID_LEN) {
    throw new HttpsError("invalid-argument", "targetUserId has invalid length.");
  }
  if (t.includes("/") || t.includes("..")) {
    throw new HttpsError("invalid-argument", "targetUserId is invalid.");
  }
  return t;
}

function normalizeEmailForMatch(email: string): string {
  return email.trim().toLowerCase();
}

/** Entries in following/followers arrays that match normalized target (case-insensitive). */
function matchingEmailsFromList(list: unknown, normalizedTarget: string): string[] {
  if (!Array.isArray(list)) {
    return [];
  }
  const out: string[] = [];
  for (const e of list) {
    const s = (e ?? "").toString().trim();
    if (s && normalizeEmailForMatch(s) === normalizedTarget) {
      out.push(s);
    }
  }
  return out;
}

type OkResponse = {ok: true};

/**
 * Shape of the auto-filed `contentReports` doc created when a user blocks
 * another user, so admins are alerted via the same pipeline as a manual
 * report. Field names must match what `submitContentReport` writes and what
 * `onContentReportCreated` / the admin review screen read.
 */
export function buildBlockContentReportDoc(params: {
  blockedUid: string;
  callerUid: string;
  now: admin.firestore.Timestamp;
}): Record<string, unknown> {
  return {
    contentType: "user",
    targetFirestoreDocId: params.blockedUid,
    targetCollection: USERS_V2,
    reason: "blocked",
    reporterUid: params.callerUid,
    status: "open",
    createdAt: params.now,
  };
}

export function isSameTargetCooldownActive(lastAtMs: number | undefined, nowMs: number): boolean {
  if (lastAtMs == null) {
    return false;
  }
  const elapsed = nowMs - lastAtMs;
  return elapsed >= 0 && elapsed < MIN_MS_BETWEEN_SAME_TARGET;
}

export const blockUser = onCall(
  {
    region: CALLABLE_REGIONS,
    cors: true,
  },
  async (request: CallableRequest<{targetUserId?: string}>): Promise<OkResponse> => {
    const callerUid = accountUid(request.auth);
    if (!callerUid) {
      throw new HttpsError("unauthenticated", "Sign in to block a user.");
    }

    const blockedUid = normalizeUid(request.data?.targetUserId);
    if (blockedUid === callerUid) {
      throw new HttpsError("invalid-argument", "You cannot block yourself.");
    }

    const callerRef = db.collection(USERS_V2).doc(callerUid);
    const blockedRef = db.collection(USERS_V2).doc(blockedUid);
    const blockDocRef = callerRef.collection(BLOCKED_USERS).doc(blockedUid);

    const now = admin.firestore.Timestamp.now();
    const nowMs = Date.now();
    const today = utcDateString(new Date(nowMs));

    const dailyRateRef = db.collection(RATE_DAILY).doc(`${callerUid}_${today}`);
    const targetRateRef = db.collection(RATE_TARGET).doc(`${callerUid}_${blockedUid}`);
    const contentReportRef = db.collection(CONTENT_REPORTS).doc();

    await db.runTransaction(async (tx) => {
      const [callerSnap, blockedSnap, blockSnap, dailyRateSnap, targetRateSnap] = await Promise.all([
        tx.get(callerRef),
        tx.get(blockedRef),
        tx.get(blockDocRef),
        tx.get(dailyRateRef),
        tx.get(targetRateRef),
      ]);

      if (!callerSnap.exists) {
        throw new HttpsError("failed-precondition", "Your profile was not found.");
      }
      if (!blockedSnap.exists) {
        throw new HttpsError("not-found", "User not found.");
      }

      const blockedData = blockedSnap.data();
      if (!blockedData) {
        throw new HttpsError("not-found", "User not found.");
      }
      const blockedEmailRaw = (blockedData.email ?? "").toString().trim();
      if (!blockedEmailRaw) {
        throw new HttpsError("failed-precondition", "Target user has no email.");
      }
      const blockedEmailNorm = normalizeEmailForMatch(blockedEmailRaw);

      const callerData = callerSnap.data();
      if (!callerData) {
        throw new HttpsError("failed-precondition", "Your profile was not found.");
      }
      const callerEmailRaw = (callerData.email ?? "").toString().trim();
      const callerEmailNorm = callerEmailRaw ? normalizeEmailForMatch(callerEmailRaw) : "";

      // The block already prevents new follows. Let this call repair any cleanup left by an earlier failure.
      if (blockSnap.exists) return;

      if (targetRateSnap.exists) {
        const last = targetRateSnap.data()?.lastAt as admin.firestore.Timestamp | undefined;
        if (isSameTargetCooldownActive(last?.toMillis(), nowMs)) {
          throw new HttpsError("resource-exhausted", "Please wait a moment before changing this block.");
        }
      }

      const dailyCount = readDailyCount(dailyRateSnap, today);
      if (dailyCount >= MAX_ACTIONS_PER_DAY) {
        throw new HttpsError("resource-exhausted", "Daily limit reached. Try again tomorrow.");
      }

      const blockedUsername = ((blockedData.username ?? blockedData.name ?? "") as string).toString().trim();

      tx.set(
        blockDocRef,
        {
          blockedUid,
          blockedEmail: blockedEmailNorm,
          blockedUsername: blockedUsername || null,
          createdAt: blockSnap.exists ? (blockSnap.data()?.createdAt ?? now) : now,
        },
        {merge: true},
      );

      // Both follow directions end: the blocked user stops following the caller too.
      const callerUpdate: Record<string, admin.firestore.FieldValue> = {};
      const blockedUpdate: Record<string, admin.firestore.FieldValue> = {};
      const addRemoves = (update: typeof callerUpdate, field: string, list: unknown, target: string) => {
        const removes = target ? matchingEmailsFromList(list, target) : [];
        if (removes.length > 0) update[field] = admin.firestore.FieldValue.arrayRemove(...removes);
      };
      addRemoves(callerUpdate, "following", callerData.following, blockedEmailNorm);
      addRemoves(callerUpdate, "followers", callerData.followers, blockedEmailNorm);
      addRemoves(blockedUpdate, "followers", blockedData.followers, callerEmailNorm);
      addRemoves(blockedUpdate, "following", blockedData.following, callerEmailNorm);
      if (Object.keys(callerUpdate).length > 0) tx.update(callerRef, callerUpdate);
      if (Object.keys(blockedUpdate).length > 0) tx.update(blockedRef, blockedUpdate);

      tx.set(
        targetRateRef,
        {
          lastAt: now,
          action: "block",
          callerUid,
          blockedUid,
        },
        {merge: true},
      );

      tx.set(
        dailyRateRef,
        {
          day: today,
          count: dailyCount + 1,
          userId: callerUid,
          updatedAt: now,
        },
        {merge: true},
      );

      // File a contentReports doc so admins are alerted (via onContentReportCreated)
      // within the same 24h moderation pipeline as a manual report.
      tx.set(contentReportRef, buildBlockContentReportDoc({blockedUid, callerUid, now}));
    });

    // The block doc now refuses new follows, so removing the UID edges after the commit cannot race a re-follow.
    for (const [followerUid, targetUid] of [[callerUid, blockedUid], [blockedUid, callerUid]]) {
      try {
        await applyFollowEdge({followerUid, targetUid, follow: false});
      } catch (err) {
        logger.error("blockUser: could not remove a follow edge.", {callerUid, blockedUid, err});
      }
    }
    try {
      await removeFolderFollowsBetween(callerUid, blockedUid);
      await removeFolderMembershipsBetween(callerUid, blockedUid);
    } catch (err) {
      logger.error("blockUser: could not remove folder follows.", {callerUid, blockedUid, err});
      throw new HttpsError("internal", "Could not remove folder follows or members. Try again.");
    }

    logger.info("blockUser: success", {callerUid, blockedUid, contentReportId: contentReportRef.id});

    return {ok: true};
  },
);

export const unblockUser = onCall(
  {
    region: CALLABLE_REGIONS,
    cors: true,
  },
  async (request: CallableRequest<{targetUserId?: string}>): Promise<OkResponse> => {
    const callerUid = accountUid(request.auth);
    if (!callerUid) {
      throw new HttpsError("unauthenticated", "Sign in to unblock a user.");
    }

    const blockedUid = normalizeUid(request.data?.targetUserId);
    if (blockedUid === callerUid) {
      throw new HttpsError("invalid-argument", "Invalid target.");
    }

    const callerRef = db.collection(USERS_V2).doc(callerUid);
    const blockDocRef = callerRef.collection(BLOCKED_USERS).doc(blockedUid);

    const now = admin.firestore.Timestamp.now();
    const nowMs = Date.now();
    const today = utcDateString(new Date(nowMs));

    const dailyRateRef = db.collection(RATE_DAILY).doc(`${callerUid}_${today}`);
    const targetRateRef = db.collection(RATE_TARGET).doc(`${callerUid}_${blockedUid}`);

    await db.runTransaction(async (tx) => {
      const [blockSnap, dailyRateSnap] = await Promise.all([
        tx.get(blockDocRef),
        tx.get(dailyRateRef),
      ]);

      if (!blockSnap.exists) {
        throw new HttpsError("not-found", "This user is not blocked.");
      }

      const dailyCount = readDailyCount(dailyRateSnap, today);
      if (dailyCount >= MAX_ACTIONS_PER_DAY) {
        throw new HttpsError("resource-exhausted", "Daily limit reached. Try again tomorrow.");
      }

      tx.delete(blockDocRef);

      tx.set(
        targetRateRef,
        {
          lastAt: now,
          action: "unblock",
          callerUid,
          blockedUid,
        },
        {merge: true},
      );

      tx.set(
        dailyRateRef,
        {
          day: today,
          count: dailyCount + 1,
          userId: callerUid,
          updatedAt: now,
        },
        {merge: true},
      );
    });

    logger.info("unblockUser: success", {callerUid, blockedUid});

    return {ok: true};
  },
);
