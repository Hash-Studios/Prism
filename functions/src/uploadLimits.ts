import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {CALLABLE_REGIONS, db, int, str} from "./common";
import {canSellWalls} from "./creatorWalls";
import {weeklyUploadsUsed} from "./githubContent";
import {RESUBMISSION_ROOTS, RESUBMISSIONS, rootRefFor} from "./wallResubmissions";
import {wallDocumentId} from "./wallMetadataValidation";

/** Resubmissions the server counted for the original of this rejected wall, or null when it is not the caller's. */
async function resubmissionsUsed(
  uid: string,
  email: string,
  emailVerified: boolean,
  rejectedDocId: string,
): Promise<number | null> {
  const [archivedSnap, attemptSnap] = await Promise.all([
    db.collection("rejectedWalls").doc(rejectedDocId).get(),
    db.collection(RESUBMISSIONS).doc(rejectedDocId).get(),
  ]);
  const archived = archivedSnap.data();
  if (!archived) return null;
  const owner = str(archived.creatorUid) ?
    archived.creatorUid === uid :
    emailVerified && email !== "" && archived.email === email;
  if (!owner) return null;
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
    const uid = str(request.auth?.uid);
    if (!uid) throw new HttpsError("unauthenticated", "You must be signed in.");
    const data = request.data && typeof request.data === "object" && !Array.isArray(request.data) ? request.data : {};
    const rejectedDocId = data.rejectedDocId;
    const docId = rejectedDocId === undefined ? null : wallDocumentId(rejectedDocId);
    const email = str(request.auth?.token.email);
    const emailVerified = request.auth?.token.email_verified === true;
    const [weeklyUsed, used, canSell] = await Promise.all([
      weeklyUploadsUsed(uid, Date.now()),
      docId === null ? null : resubmissionsUsed(uid, email, emailVerified, docId),
      data.seller === true ? canSellWalls(uid) : null,
    ]);
    return {weeklyUsed, resubmissionsUsed: used, canSell};
  },
);
