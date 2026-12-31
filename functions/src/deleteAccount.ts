import * as admin from "firebase-admin";
import {PHOTO_SEARCH_RATE} from "./photoSearchLabels";
import {removeChallengeVotesForAccount} from "./weeklyChallenges";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {logger} from "firebase-functions/v2";
import {isNameless} from "./callerAccount";
import {db, CALLABLE_REGIONS, str} from "./common";
import {closeCreatorProgressForDeletion} from "./creatorProgressDeletion";
import {verifiedEmailForUid} from "./wallAuthor";
import {removeUidFollowGraph} from "./profiles";
import {FOLDERS, FOLDER_ITEMS, isFolderItemPath} from "./folders";
import {removeAllFolderMemberships} from "./sharedFolders";
import {removeOwnerSmartFolders} from "./smartFolders";
import {removeWallRequestsForAccount, REQUEST_RATE_DAILY, VOTE_RATE_DAILY} from "./wallRequests";
import {WRAPPED_COLLECTION} from "./wrapped";
import {FOLLOWED_FOLDERS, removeAllFolderFollows, removeOwnerPublicFolders} from "./publicFolders";
import {COMMENT_RATE, removeCommentsForAccount} from "./comments";
import {removeDesktopSubmissionsForAccount} from "./desktopSubmissions";
import {removeHomeSetupsForAccount, SETUP_SAVE_RATE_DAILY} from "./homeSetups";
import {PHOTO_JOB_CLOSURES, PHOTO_JOB_DAILY, removePhotoJobsForAccount} from "./photoWallpaper";
import {r2Secrets} from "./r2Storage";
import {falKey} from "./wallDepth";
import {tombstoneUnreferencedLiveUploads} from "./wallLive";
import {removePlaceOwnership} from "./place";

const USERS = "usersv2";
const COIN_TRANSACTIONS = "coinTransactions";
const AI_GENERATIONS = "aiGenerations";
const DRAFT_SETUPS = "draftSetups";
const BLOCKED_USERS = "blockedUsers";
const GITHUB_UPLOADS = "githubUploads";
const DRAW_TICKETS = "drawTickets";
const PLACE_USERS = "placeUsers";
const BOOSTS = "boosts";
const DELETED_NAME = "Deleted Account";
/** Docs keyed by the bare uid. The last two are legacy collections. */
const UID_KEYED = ["referralStats", "subscriptionSync", "githubUploadStats", "badgeCheckRate", "users", "tokens", "rewardedAdUsers", "creatorTips", "creatorSales", "placeBans", COMMENT_RATE,
  PHOTO_JOB_DAILY, PHOTO_JOB_CLOSURES];
/** Docs keyed `<uid>_<day>`. */
const UID_PREFIX_KEYED = [
  "coinAdRateDaily", "coinRefundDaily", "contentReportRateDaily", "userBlockRateDaily", REQUEST_RATE_DAILY, VOTE_RATE_DAILY,
  SETUP_SAVE_RATE_DAILY,
];
/** Public docs that carry the caller's email: they stay, with the creator details blanked. */
const SCRUBBED_BY_EMAIL = ["walls", "setups"];
/** Docs that carry the caller's email and are deleted. */
const DELETED_BY_EMAIL = ["rejectedWalls", "rejectedSetups"];

/** Mirrors the client's requirement in delete_account_service.dart: a fresh sign-in before deleting. */
const RECENT_LOGIN_WINDOW_S = 300;

type QueueDelete = (ref: admin.firestore.DocumentReference) => void;
type QueueUpdate = (ref: admin.firestore.DocumentReference, data: admin.firestore.UpdateData<admin.firestore.DocumentData>) => void;

async function queueDeleteWhereEqual(
  collection: string,
  field: string,
  value: string,
  queue: QueueDelete,
): Promise<void> {
  if (!value) return;
  const snap = await db.collection(collection).where(field, "==", value).get();
  snap.docs.forEach((doc) => queue(doc.ref));
}

async function queueUpdateWhere(
  collection: string,
  field: string,
  op: admin.firestore.WhereFilterOp,
  value: string,
  data: admin.firestore.UpdateData<admin.firestore.DocumentData>,
  queue: QueueUpdate,
): Promise<void> {
  const snap = await db.collection(collection).where(field, op, value).get();
  snap.docs.forEach((doc) => queue(doc.ref, data));
}

export async function removeFundData(uid: string): Promise<void> {
  await db.recursiveDelete(db.doc(`creatorDeletionState/${uid}`).collection("fundStrikes"));
  const weeks = db.collection("creatorFund").select();
  for (const query of [weeks, db.collection("creatorFundEvents").where("actorUid", "==", uid),
    db.collectionGroup("fundPairs").where("uid", "==", uid)]) {
    let cursor: admin.firestore.QueryDocumentSnapshot | undefined;
    for (;;) {
      const page = await (cursor ? query.startAfter(cursor) : query).limit(200).get();
      const batch = db.batch();
      for (const doc of page.docs) {
        if (query === weeks) {
          batch.delete(db.doc(`creatorFund/${doc.id}/creators/${uid}`));
          const key = encodeURIComponent(uid).replace(/_/g, "%5F");
          batch.delete(db.doc(`notifications/creator_fund_${key}_${doc.id}`));
        } else if (doc.ref.path.startsWith("creatorFundEvents/") || /^creatorFund\/[^/]+\/fundPairs\/[^/]+$/.test(doc.ref.path)) {
          batch.delete(doc.ref);
        }
      }
      if (page.size) await batch.commit();
      if (page.size < 200) break;
      cursor = page.docs[page.size - 1];
    }
  }
}

/** Deletes the user's boosts and clears `boostedUntil` on the walls they boosted. */
async function queueBoosts(uid: string, queue: QueueDelete, queueUpdate: QueueUpdate): Promise<void> {
  const snap = await db.collection(BOOSTS).where("uid", "==", uid).get();
  for (const doc of snap.docs) {
    queue(doc.ref);
    const wallRef = db.collection("walls").doc(str(doc.data().wallId) || doc.id);
    if ((await wallRef.get()).exists) queueUpdate(wallRef, {boostedUntil: admin.firestore.FieldValue.delete()});
  }
}

async function queueDeleteByIdPrefix(collection: string, prefix: string, queue: QueueDelete): Promise<void> {
  const snap = await db.collection(collection)
    .where(admin.firestore.FieldPath.documentId(), ">=", prefix)
    .where(admin.firestore.FieldPath.documentId(), "<", `${prefix}\uf8ff`)
    .get();
  snap.docs.forEach((doc) => queue(doc.ref));
}

/** Deleted names may be reused. Include stale reservations, but never delete a reassigned name on retry. */
async function releaseUsernames(uid: string): Promise<void> {
  const names = await db.collection("usernames").where("uid", "==", uid).get();
  for (const name of names.docs) {
    await db.runTransaction(async (tx) => {
      const current = await tx.get(name.ref);
      if (current.data()?.uid === uid) tx.delete(name.ref);
    });
  }
}

/** True when Firebase Auth lists Google, Apple, email or another real sign-in for the account. */
async function hasSignedIn(uid: string): Promise<boolean> {
  try {
    const providers = (await admin.auth().getUser(uid)).providerData ?? [];
    return providers.some((provider) => !!provider.providerId && provider.providerId !== "anonymous");
  } catch (err) {
    // Already gone: an earlier call removed the auth user, and this one finishes the rest.
    if ((err as {code?: string}).code === "auth/user-not-found") return false;
    throw err;
  }
}

/**
 * Every step before the auth deletion can run again: deletes of missing docs succeed, the email used to find
 * draft setups is read before the profile is anonymized, and any failed delete throws before the profile is
 * anonymized or the auth user is removed. A retry therefore finishes what an earlier call left.
 */
export const deleteAccount = onCall({region: CALLABLE_REGIONS, cors: true, timeoutSeconds: 300, secrets: [falKey, ...r2Secrets]}, async (request: CallableRequest<unknown>) => {
  const callerUid = request.auth?.uid;
  if (!callerUid) throw new HttpsError("unauthenticated", "Sign in to delete your account.");

  const authTimeS = request.auth?.token?.auth_time;
  const nowS = Date.now() / 1000;
  // A nameless account has nothing to sign in with again. Only the phone that made it can delete it.
  // The token can be an hour older than a sign-in, so Firebase Auth has the last word on whether one happened.
  const nameless = isNameless(request.auth) && !(await hasSignedIn(callerUid));
  if (!nameless && (typeof authTimeS !== "number" || nowS - authTimeS > RECENT_LOGIN_WINDOW_S)) {
    throw new HttpsError("failed-precondition", "requires-recent-login");
  }

  const userRef = db.collection(USERS).doc(callerUid);
  const email = await verifiedEmailForUid(callerUid);

  // Close rewards before deleting private state, including cross-user member receipts.
  await closeCreatorProgressForDeletion(callerUid);
  await removeFundData(callerUid);
  await removeUidFollowGraph(callerUid);
  await removeWallRequestsForAccount(callerUid);
  await removeChallengeVotesForAccount(callerUid);
  // The deletion barrier is closed, so no sync can project these folders again.
  await removeOwnerPublicFolders(callerUid);
  await removeAllFolderFollows(callerUid);
  await removeAllFolderMemberships(callerUid);
  await removeOwnerSmartFolders(callerUid);
  await removeCommentsForAccount(callerUid);
  await removeDesktopSubmissionsForAccount(callerUid);
  await removeHomeSetupsForAccount(callerUid);
  await removePhotoJobsForAccount(callerUid);
  await removePlaceOwnership(callerUid);

  // 1. Favourite/private subcollections — same set the client wipes in delete_account_service.dart.
  await db.recursiveDelete(userRef.collection("images"));
  await db.recursiveDelete(userRef.collection("setups"));
  await db.recursiveDelete(userRef.collection(BLOCKED_USERS));
  await db.recursiveDelete(userRef.collection("private"));
  await db.recursiveDelete(userRef.collection("history"));
  await db.recursiveDelete(userRef.collection("wallActionReceipts"));
  await db.recursiveDelete(userRef.collection("creatorWallUnlocks"));
  await db.recursiveDelete(userRef.collection(FOLLOWED_FOLDERS));
  await db.recursiveDelete(db.collection(WRAPPED_COLLECTION).doc(callerUid));
  await db.recursiveDelete(db.collection(PHOTO_SEARCH_RATE).doc(callerUid));
  // Items are found by owner, not through their folder, so items whose folder is already gone are deleted too.
  // The owner filter keeps another owner's items in a reused folder id. Items go before their folders.
  const items = (await db.collectionGroup(FOLDER_ITEMS).where("ownerId", "==", callerUid).get())
    .docs.filter((item) => isFolderItemPath(item.ref.path));
  for (let start = 0; start < items.length; start += 400) {
    const batch = db.batch();
    for (const item of items.slice(start, start + 400)) {
      batch.delete(item.ref, {lastUpdateTime: item.updateTime});
    }
    await batch.commit();
  }
  const folders = await db.collection(FOLDERS).where("ownerId", "==", callerUid).get();
  await tombstoneUnreferencedLiveUploads(callerUid, Date.now(), {accountClosing: true});

  // 2-4. Owned records elsewhere in Firestore.
  const writer = db.bulkWriter();
  // A handler is attached as each delete is queued, so an early failure is never an unhandled rejection.
  const outcomes: Promise<boolean>[] = [];
  const track = (ref: admin.firestore.DocumentReference, write: Promise<unknown>) => {
    outcomes.push(write.then(() => true, (err) => {
      logger.warn("deleteAccount: a write failed.", {path: ref.path, err});
      return false;
    }));
  };
  const queue: QueueDelete = (ref) => track(ref, writer.delete(ref));
  const queueUpdate: QueueUpdate = (ref, data) => track(ref, writer.update(ref, data));
  try {
    await queueDeleteWhereEqual(COIN_TRANSACTIONS, "userId", callerUid, queue);
    await queueDeleteWhereEqual("tipRateDaily", "senderUid", callerUid, queue);
    await queueDeleteWhereEqual("tipRateDaily", "creatorUid", callerUid, queue);
    await queueDeleteWhereEqual("creatorWallSaleDaily", "buyerUid", callerUid, queue);
    await queueDeleteWhereEqual("creatorWallSaleDaily", "creatorUid", callerUid, queue);
    await queueDeleteWhereEqual("rewardedAdSessions", "uid", callerUid, queue);
    await queueDeleteWhereEqual(AI_GENERATIONS, "userId", callerUid, queue);
    await queueDeleteWhereEqual("githubUploadIntents", "uid", callerUid, queue);
    await queueDeleteWhereEqual(GITHUB_UPLOADS, "uid", callerUid, queue);
    for (const collection of ["wallMetadataEdits", "wallMetadataOperations", "wallResubmissionRoots", "wallResubmissions",
      "wallResubmissionOperations", "wallResubmissionConsumptions"]) {
      await queueDeleteWhereEqual(collection, "ownerUid", callerUid, queue);
    }
    for (const collection of ["wallMetadataEdits", "wallMetadataOperations", "wallResubmissionOperations"]) {
      await queueDeleteWhereEqual(collection, "actorUid", callerUid, queue);
    }
    await queueDeleteWhereEqual("wallMetadataEditRates", "uid", callerUid, queue);
    await queueDeleteWhereEqual(DRAW_TICKETS, "uid", callerUid, queue);
    await queueDeleteWhereEqual(PLACE_USERS, "uid", callerUid, queue);
    await queueBoosts(callerUid, queue, queueUpdate);
    // No update-time precondition: the repair trigger updates a folder while its items are deleted above.
    folders.docs.forEach((folder) => queue(folder.ref));
    // The email may be stored as typed or in lower case.
    for (const address of new Set(email ? [email, email.toLowerCase()] : [])) {
      await queueDeleteWhereEqual(DRAFT_SETUPS, "email", address, queue);
      for (const collection of SCRUBBED_BY_EMAIL) {
        await queueUpdateWhere(collection, "email", "==", address,
          {by: DELETED_NAME, userPhoto: "", email: ""}, queueUpdate);
      }
      for (const collection of DELETED_BY_EMAIL) await queueDeleteWhereEqual(collection, "email", address, queue);
      await queueDeleteWhereEqual("notifications", "modifier", address, queue);
      for (const field of ["followers", "following"]) {
        await queueUpdateWhere(USERS, field, "array-contains", address,
          {[field]: admin.firestore.FieldValue.arrayRemove(address)}, queueUpdate);
      }
      await queueUpdateWhere("contentReports", "reporterEmail", "==", address, {reporterEmail: null}, queueUpdate);
    }
    for (const collection of UID_KEYED) queue(db.collection(collection).doc(callerUid));
    for (const collection of UID_PREFIX_KEYED) {
      await queueDeleteByIdPrefix(collection, `${callerUid}_`, queue);
    }
  } finally {
    await writer.close();
  }
  if ((await Promise.all(outcomes)).includes(false)) {
    throw new HttpsError("internal", "Could not delete all account data. Try again.");
  }

  // The deletion barrier already prevents new claims by this UID while its old names are released.
  await releaseUsernames(callerUid);
  // 5. Anonymize usersv2 doc — same fields/shape as the client's anonymize step (full overwrite, not merge),
  // so uploaded walls/setups still resolve to "Deleted Account".
  await userRef.set({
    name: "Deleted Account",
    profilePhoto: "",
    bio: "",
    email: "",
    following: [],
    followers: [],
    premium: false,
    loggedIn: false,
    deleted: true,
    interestCategories: [],
    onboardingV2: {},
    coinState: {},
    coins: 0,
  });

  // 6. Delete the Firebase Auth user record. Already gone means an earlier call finished this step.
  try {
    await admin.auth().deleteUser(callerUid);
  } catch (err) {
    if ((err as {code?: string}).code !== "auth/user-not-found") throw err;
  }

  return {ok: true};
});
