import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {accountUid} from "./callerAccount";
import {CALLABLE_REGIONS, db, int, str} from "./common";
import {canSellWalls} from "./creatorWalls";
import {weeklyUploadsUsed} from "./githubContent";
import {activeWallOwner} from "./wallEditingCommon";
import {RESUBMISSION_ROOTS, RESUBMISSIONS, rootRefFor} from "./wallResubmissions";
import {wallDocumentId} from "./wallMetadataValidation";

/** Resubmissions the server counted for the original of this rejected wall, or null when it is not the caller's. */
async function resubmissionsUsed(
  uid: string,
  rejectedDocId: string,
): Promise<number | null> {
  const [archivedSnap, attemptSnap] = await Promise.all([
    db.collection("rejectedWalls").doc(rejectedDocId).get(),
    db.collection(RESUBMISSIONS).doc(rejectedDocId).get(),
  ]);
  const archived = archivedSnap.data();
  if (!archived) return null;
  // The same owner lookup as submitWallResubmission. It refuses an unowned wall and a closed account.
  const owner = await db.runTransaction((tx) => activeWallOwner(tx, archived), {readOnly: true})
    .catch((error: unknown) => {
      if (error instanceof HttpsError) return null;
      throw error;
    });
  if (owner !== uid) return null;
  const attempt = attemptSnap.data();
  if (attempt && attempt.ownerUid !== uid) return null;
  const rootRef = attempt && typeof attempt.rootKey === "string" && attempt.rootKey ?
    db.collection(RESUBMISSION_ROOTS).doc(attempt.rootKey) :
    rootRefFor(rejectedDocId);
  const root = (await rootRef.get()).data();
  if (root && root.ownerUid !== uid) return null;
  return Math.max(0, int(root?.count, 0));
}

export interface UploadLimitsResponse {weeklyUsed: number; resubmissionsUsed: number | null; canSell: boolean | null}

/** The upload limits as the server counts them, so the app can show them before the work starts. Read only. */
export const getUploadLimits = onCall(
  {region: CALLABLE_REGIONS, cors: true},
  async (
    request: CallableRequest<{rejectedDocId?: unknown; seller?: unknown} | null>,
  ): Promise<UploadLimitsResponse> => {
    const uid = str(accountUid(request.auth));
    if (!uid) throw new HttpsError("unauthenticated", "You must be signed in.");
    const data = request.data && typeof request.data === "object" && !Array.isArray(request.data) ? request.data : {};
    const rejectedDocId = data.rejectedDocId;
    const docId = rejectedDocId === undefined ? null : wallDocumentId(rejectedDocId);
    const [weeklyUsed, used, canSell] = await Promise.all([
      weeklyUploadsUsed(uid, Date.now()),
      docId === null ? null : resubmissionsUsed(uid, docId),
      data.seller === true ? canSellWalls(uid) : null,
    ]);
    return {weeklyUsed, resubmissionsUsed: used, canSell};
  },
);
