import * as admin from "firebase-admin";
import {createHash, randomUUID} from "node:crypto";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {accountUid} from "./callerAccount";
import {isActiveContentOwner} from "./authoredContentUid";
import {CALLABLE_REGIONS, db, readDailyCount, utcDateString} from "./common";
import {isValidGithubPath, isWallSubmissionUpload, weekStartUtc} from "./githubContent";
import {inspectLiveVideo, isLiveFramePath, isLiveVideoPath, LIVE_VIDEO_LIMITS} from "./liveVideo";
import {
  DIRECT_PROFILE_UPLOAD_ID_PREFIX,
  isProfileAssetPath,
  ownedAssetStorageEnabled,
  ownedThumbnailUrl,
  PermanentOwnedAssetError,
  promoteStagedUpload,
  sniffMediaContentType,
} from "./ownedAssetDelivery";
import {R2Storage, r2Secrets} from "./r2Storage";
import {exactKeys} from "./wallMetadataValidation";

/**
 * Abandoned uploads are cleaned in two places, because finalize may never be called:
 * - Staging docs carry `expireAt` (STAGING_DOC_RETENTION_MS) and the `ownedUploadStaging.expireAt` TTL policy in
 *   firestore.indexes.json deletes them.
 * - Staged bytes live under `staging-uploads/` in the private R2 bucket. That bucket needs an R2 lifecycle rule that
 *   deletes objects with the `staging-uploads/` prefix 1 day after upload. Configure it in the Cloudflare dashboard
 *   (R2 > bucket > Settings > Object lifecycle rules) before enabling direct uploads.
 */
export const DIRECT_UPLOAD_STAGING_COLLECTION = "ownedUploadStaging";
export const MAX_IMAGE_BYTES = 15 * 1024 * 1024;
export const MAX_LIVE_VIDEO_BYTES = LIVE_VIDEO_LIMITS.maxBytes;
export const STAGING_TTL_MS = 5 * 60_000;
/**
 * Finalize still accepts a session this long after the presigned PUT expires. A PUT that started just before expiry
 * can take minutes for a 20 MB video on a slow link; S3 checks the signature only when the request starts.
 */
export const FINALIZE_GRACE_MS = 10 * 60_000;
const FINALIZE_LEASE_MS = 120_000;
const STAGING_DOC_RETENTION_MS = 24 * 60 * 60_000;
const MAGIC_SNIFF_BYTES = 64;
const MAX_UPLOADS_PER_DAY = 30;
const FREE_WALLS_PER_WEEK = 3;
const UPLOADS = "githubUploads";
const UPLOAD_STATS = "githubUploadStats";
const UPLOAD_INTENTS = "githubUploadIntents";

export const ALLOWED_IMAGE_CONTENT_TYPES = new Set([
  "image/jpeg",
  "image/png",
  "image/webp",
  "image/gif",
  "image/heic",
  "image/heif",
  "image/avif",
]);

export type DirectUploadPurpose = "wall" | "live" | "profile";

export type RequestOwnedUploadUrlResponse = {
  uploadId: string;
  uploadUrl: string;
  method: "PUT";
  requiredHeaders: {
    "content-length": string;
    "content-type": string;
    "x-amz-content-sha256": string;
  };
  expiresAt: number;
  maxBytes: number;
};

export type FinalizeOwnedUploadResponse = {
  content: {
    path: string;
    sha: string;
    download_url: string;
  };
  sourceKind: "owned";
  uploadId: string;
  objectId: string;
  sha256: string;
  size: number;
  contentType: string;
};

type StagingRecord = {
  uploadId: string;
  uid: string;
  repo: string;
  path: string;
  purpose: DirectUploadPurpose;
  contentType: string;
  contentLength: number;
  sha256: string;
  stagingObject: string;
  status: "staged" | "finalizing" | "complete" | "failed" | "expired" | "closed";
  createdAtMs: number;
  expiresAtMs: number;
  finalizeAttemptId?: string;
  finalizeExpiresAtMs?: number;
  response?: FinalizeOwnedUploadResponse;
};

const sha256Hex = (value: string | Buffer): string => createHash("sha256").update(value).digest("hex");
const gitBlobSha = (bytes: Buffer): string =>
  createHash("sha1").update(`blob ${bytes.length}\0`).update(bytes).digest("hex");
const ownedIntentId = (repo: string, filePath: string): string => `owned_path_${sha256Hex(`${repo}\0${filePath}`)}`;
const legacyIntentId = (repo: string, filePath: string): string => `path_${sha256Hex(`${repo}\0${filePath}`)}`;
const ownedUploadRecordId = (repo: string, filePath: string, sha: string): string =>
  `owned_file_${sha256Hex(`${repo}\0${filePath}\0${sha}`)}`;

function isCompatibleContentType(declared: string, detected: string): boolean {
  if (declared === detected) return true;
  const heifFamily = new Set(["image/heic", "image/heif"]);
  return heifFamily.has(declared) && heifFamily.has(detected);
}

function validateUploadSpec(data: unknown): {
  purpose: DirectUploadPurpose;
  repo: string;
  path: string;
  contentType: string;
  contentLength: number;
  sha256: string;
  maxBytes: number;
} {
  const input = exactKeys(
    data,
    ["purpose", "path", "contentType", "contentLength", "sha256", "repo"],
    ["purpose", "path", "contentType", "contentLength", "sha256"],
  );
  const wallsRepo = process.env.GH_REPO_WALLS?.trim() ?? "";
  if (!wallsRepo) throw new HttpsError("failed-precondition", "Owned upload repository is not configured.");
  let repo = wallsRepo;
  if ("repo" in input && input.repo !== undefined) {
    if (typeof input.repo !== "string" || input.repo.trim() !== wallsRepo) {
      throw new HttpsError("permission-denied", "Repository is not allowed for direct uploads.");
    }
    repo = input.repo.trim();
  }
  const purpose = input.purpose;
  if (purpose !== "wall" && purpose !== "live" && purpose !== "profile") {
    throw new HttpsError("invalid-argument", "purpose must be wall, live, or profile.");
  }
  if (!isValidGithubPath(input.path)) {
    throw new HttpsError("invalid-argument", "Invalid file path.");
  }
  const filePath = input.path.trim();
  const liveVideo = isLiveVideoPath(filePath);
  const liveFrame = isLiveFramePath(filePath);
  const profileAsset = isProfileAssetPath(filePath);
  if (purpose === "wall" && (liveVideo || liveFrame || profileAsset)) {
    throw new HttpsError("invalid-argument", "Invalid file path for wall upload.");
  }
  if (purpose === "live" && !liveVideo && !liveFrame) {
    throw new HttpsError("invalid-argument", "Live uploads require a live_ video or frame_ image path.");
  }
  if (purpose === "profile" && !profileAsset) {
    throw new HttpsError("invalid-argument", "Profile uploads require a profile_ or profile/ path.");
  }
  if (typeof input.contentType !== "string" || !input.contentType.trim()) {
    throw new HttpsError("invalid-argument", "contentType is required.");
  }
  const contentType = input.contentType.trim().toLowerCase();
  const isVideo = purpose === "live" && liveVideo;
  if (isVideo) {
    if (contentType !== "video/mp4") {
      throw new HttpsError("invalid-argument", "Live video uploads require video/mp4 contentType.");
    }
  } else if (!ALLOWED_IMAGE_CONTENT_TYPES.has(contentType)) {
    throw new HttpsError("invalid-argument", "Unsupported image contentType.");
  }
  const maxBytes = isVideo ? MAX_LIVE_VIDEO_BYTES : MAX_IMAGE_BYTES;
  const contentLength = input.contentLength;
  if (typeof contentLength !== "number" || !Number.isSafeInteger(contentLength) || contentLength < 1) {
    throw new HttpsError("invalid-argument", "contentLength must be a positive integer.");
  }
  if (contentLength > maxBytes) {
    throw new HttpsError("invalid-argument", "File is too large.");
  }
  if (typeof input.sha256 !== "string" || !/^[a-f0-9]{64}$/.test(input.sha256)) {
    throw new HttpsError("invalid-argument", "sha256 must be a 64-character lowercase hex digest.");
  }
  return {purpose, repo, path: filePath, contentType, contentLength, sha256: input.sha256, maxBytes};
}

export async function createOwnedUploadUrl(
  callerUid: string,
  data: unknown,
  nowMs = Date.now(),
  client?: R2Storage,
): Promise<RequestOwnedUploadUrlResponse> {
  if (!callerUid) throw new HttpsError("unauthenticated", "Sign in to upload files.");
  if (!ownedAssetStorageEnabled()) {
    throw new HttpsError("failed-precondition", "Owned upload storage is not enabled.");
  }
  const spec = validateUploadSpec(data);
  // Profile ids carry a prefix so promotion can tell them from legacy githubPutFile wallpapers named profile_*.
  const uploadId = spec.purpose === "profile" ? `${DIRECT_PROFILE_UPLOAD_ID_PREFIX}${randomUUID()}` : randomUUID();
  const stagingObject = `staging-uploads/${uploadId}`;
  const expiresAtMs = nowMs + STAGING_TTL_MS;
  const today = utcDateString(new Date(nowMs));
  const week = weekStartUtc(nowMs);
  const countsAsWall = isWallSubmissionUpload(spec.repo, spec.path);

  const userRef = db.collection("usersv2").doc(callerUid);
  const barrierRef = db.collection("creatorDeletionState").doc(callerUid);
  const statsRef = db.collection(UPLOAD_STATS).doc(callerUid);
  const intentRef = db.collection(UPLOAD_INTENTS).doc(ownedIntentId(spec.repo, spec.path));
  const legacyRef = db.collection(UPLOAD_INTENTS).doc(legacyIntentId(spec.repo, spec.path));
  const stagingRef = db.collection(DIRECT_UPLOAD_STAGING_COLLECTION).doc(uploadId);

  await db.runTransaction(async (tx) => {
    const [userSnap, barrierSnap, statsSnap, intentSnap, legacySnap] = await Promise.all([
      tx.get(userRef),
      tx.get(barrierRef),
      tx.get(statsRef),
      tx.get(intentRef),
      tx.get(legacyRef),
    ]);
    if (!isActiveContentOwner(userSnap, barrierSnap)) {
      throw new HttpsError("failed-precondition", "account-closed");
    }
    if (legacySnap.exists && (legacySnap.data()?.status === "pending" || legacySnap.data()?.sourceKind === "owned")) {
      throw new HttpsError("failed-precondition", "Legacy original upload requires reconciliation before retry.");
    }
    if (intentSnap.exists) {
      const existing = intentSnap.data() ?? {};
      if (existing.uid !== callerUid) {
        throw new HttpsError("permission-denied", "This upload path is already claimed.");
      }
      if (existing.status === "complete") {
        throw new HttpsError("already-exists", "File already exists.");
      }
      if (existing.status === "deleting") {
        throw new HttpsError("resource-exhausted", "Deletion is already in progress.");
      }
      if (existing.status === "pending" && typeof existing.attemptExpiresAt === "number" &&
        existing.attemptExpiresAt > nowMs) {
        throw new HttpsError("resource-exhausted", "Upload is already in progress.");
      }
    }
    const daily = readDailyCount(statsSnap, today);
    if (daily >= MAX_UPLOADS_PER_DAY) {
      throw new HttpsError("resource-exhausted", "Daily upload limit reached.");
    }
    const stats = statsSnap.data() ?? {};
    const weekly = stats.week === week && typeof stats.weekCount === "number" ? stats.weekCount : 0;
    const isFreeWall = countsAsWall && userSnap.data()?.premium !== true;
    if (isFreeWall && weekly >= FREE_WALLS_PER_WEEK) {
      throw new HttpsError("resource-exhausted", "Free weekly wallpaper upload limit reached.");
    }
    tx.set(statsRef, {day: today, count: daily + 1, week, weekCount: weekly});
    tx.create(stagingRef, {
      uploadId,
      uid: callerUid,
      repo: spec.repo,
      path: spec.path,
      purpose: spec.purpose,
      contentType: spec.contentType,
      contentLength: spec.contentLength,
      sha256: spec.sha256,
      stagingObject,
      status: "staged",
      createdAtMs: nowMs,
      expiresAtMs,
      expireAt: admin.firestore.Timestamp.fromMillis(nowMs + STAGING_DOC_RETENTION_MS),
    });
  });

  const storage = client ?? new R2Storage(undefined, () => new Date(nowMs));
  const uploadUrl = storage.presignPut({
    kind: "private",
    object: stagingObject,
    expiresAt: new Date(expiresAtMs),
    contentLength: spec.contentLength,
    contentType: spec.contentType,
    sha256: spec.sha256,
  });

  return {
    uploadId,
    uploadUrl,
    method: "PUT",
    requiredHeaders: {
      "content-length": String(spec.contentLength),
      "content-type": spec.contentType,
      "x-amz-content-sha256": spec.sha256,
    },
    expiresAt: expiresAtMs,
    maxBytes: spec.maxBytes,
  };
}

async function markStagingTerminal(
  stagingRef: FirebaseFirestore.DocumentReference,
  attemptId: string,
  status: "failed" | "expired" | "closed",
): Promise<void> {
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(stagingRef);
    const current = snap.data() as StagingRecord | undefined;
    if (!current || current.status === "complete") return;
    if (current.status === "finalizing" && current.finalizeAttemptId !== attemptId) return;
    tx.update(stagingRef, {status, finalizeAttemptId: "", finalizeExpiresAtMs: 0});
  }).catch(() => undefined);
}

async function releaseFinalizeLease(
  stagingRef: FirebaseFirestore.DocumentReference,
  attemptId: string,
): Promise<void> {
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(stagingRef);
    const current = snap.data() as StagingRecord | undefined;
    if (!current || current.status !== "finalizing" || current.finalizeAttemptId !== attemptId) return;
    tx.update(stagingRef, {status: "staged", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
  }).catch(() => undefined);
}

async function tombstoneOrphanPromotion(
  stagingRef: FirebaseFirestore.DocumentReference,
  registryRef: FirebaseFirestore.DocumentReference,
  objectId: string,
  attemptId: string,
  nowMs: number,
): Promise<void> {
  await db.runTransaction(async (tx) => {
    const [stagingSnap, registrySnap] = await Promise.all([tx.get(stagingRef), tx.get(registryRef)]);
    const staging = stagingSnap.data() as StagingRecord | undefined;
    if (staging?.status === "complete" && staging.response?.objectId === objectId) return;
    // A newer attempt on the same session promotes to the same objectId; leave its object alone.
    if (staging?.status === "finalizing" && staging.finalizeAttemptId !== attemptId &&
      typeof staging.finalizeExpiresAtMs === "number" && staging.finalizeExpiresAtMs > nowMs) return;
    if (!registrySnap.exists || registrySnap.data()?.status !== "active") return;
    tx.update(registryRef, {
      status: "tombstoned",
      cleanupNotBeforeMs: nowMs + 5 * 60_000,
      deletedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }).catch(() => undefined);
}

export async function completeOwnedUpload(
  callerUid: string,
  data: unknown,
  nowMs = Date.now(),
  client?: R2Storage,
): Promise<FinalizeOwnedUploadResponse> {
  if (!callerUid) throw new HttpsError("unauthenticated", "Sign in to finalize uploads.");
  if (!ownedAssetStorageEnabled()) {
    throw new HttpsError("failed-precondition", "Owned upload storage is not enabled.");
  }
  const input = exactKeys(data, ["uploadId"]);
  const uploadId = input.uploadId;
  if (typeof uploadId !== "string" || !/^[A-Za-z0-9_-]{1,80}$/.test(uploadId)) {
    throw new HttpsError("invalid-argument", "Invalid uploadId.");
  }

  const storage = client ?? new R2Storage(undefined, () => new Date(nowMs));
  const stagingRef = db.collection(DIRECT_UPLOAD_STAGING_COLLECTION).doc(uploadId);
  const userRef = db.collection("usersv2").doc(callerUid);
  const barrierRef = db.collection("creatorDeletionState").doc(callerUid);
  const attemptId = randomUUID();

  const claimed = await db.runTransaction(async (tx) => {
    const [stagingSnap, userSnap, barrierSnap] = await Promise.all([
      tx.get(stagingRef),
      tx.get(userRef),
      tx.get(barrierRef),
    ]);
    if (!stagingSnap.exists) {
      throw new HttpsError("not-found", "Upload session was not found.");
    }
    const record = stagingSnap.data() as StagingRecord;
    if (record.uid !== callerUid) {
      throw new HttpsError("permission-denied", "You do not own this upload session.");
    }
    if (!isActiveContentOwner(userSnap, barrierSnap)) {
      if (record.status !== "complete") {
        tx.update(stagingRef, {status: "closed", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
      }
      return {kind: "closed" as const, record};
    }
    if (record.status === "complete" && record.response) {
      return {kind: "complete" as const, response: record.response};
    }
    if (record.status === "finalizing" && typeof record.finalizeExpiresAtMs === "number" &&
      record.finalizeExpiresAtMs > nowMs) {
      throw new HttpsError("resource-exhausted", "Upload finalization is already in progress.");
    }
    if (record.status !== "staged" && record.status !== "finalizing") {
      throw new HttpsError("failed-precondition", "Upload session is no longer active.");
    }
    if (nowMs > record.expiresAtMs + FINALIZE_GRACE_MS) {
      tx.update(stagingRef, {status: "expired", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
      return {kind: "expired" as const, record};
    }
    tx.update(stagingRef, {
      status: "finalizing",
      finalizeAttemptId: attemptId,
      finalizeExpiresAtMs: nowMs + FINALIZE_LEASE_MS,
    });
    return {kind: "claimed" as const, record};
  });

  if (claimed.kind === "complete") return claimed.response;
  if (claimed.kind === "closed") {
    await storage.delete("private", claimed.record.stagingObject).catch(() => undefined);
    throw new HttpsError("failed-precondition", "account-closed");
  }
  if (claimed.kind === "expired") {
    await storage.delete("private", claimed.record.stagingObject).catch(() => undefined);
    throw new HttpsError("deadline-exceeded", "Upload session has expired.");
  }

  const record = claimed.record;
  const isVideo = record.purpose === "live" && isLiveVideoPath(record.path);
  // From the path alone, so no purpose can skip frame decode validation.
  const isFrame = isLiveFramePath(record.path);
  const maxBytes = isVideo ? MAX_LIVE_VIDEO_BYTES : MAX_IMAGE_BYTES;

  const failAndCleanup = async (code: HttpsError["code"], message: string, details?: unknown): Promise<never> => {
    await markStagingTerminal(stagingRef, attemptId, "failed");
    await storage.delete("private", record.stagingObject).catch(() => undefined);
    throw new HttpsError(code, message, details);
  };

  try {
    const head = await storage.head("private", record.stagingObject);
    if (!head) {
      await releaseFinalizeLease(stagingRef, attemptId);
      throw new HttpsError("failed-precondition", "Staged upload object was not found.");
    }
    if (!Number.isSafeInteger(head.size) || head.size < 1 || head.size > maxBytes ||
      head.size !== record.contentLength) {
      await failAndCleanup("invalid-argument", "Uploaded file size does not match declared contentLength.");
    }
    // Pin the validated bytes: promotion copies only if the staged object still has this ETag.
    const stagingEtag = head.etag;
    if (!stagingEtag) {
      await releaseFinalizeLease(stagingRef, attemptId);
      throw new HttpsError("unavailable", "Staged upload is missing an ETag. Try again.");
    }

    const headerEnd = Math.min(head.size - 1, MAGIC_SNIFF_BYTES - 1);
    const headerBytes = await storage.getRange("private", record.stagingObject, 0, headerEnd);
    const detectedType = sniffMediaContentType(headerBytes);
    if (!detectedType) {
      return await failAndCleanup("invalid-argument", "Uploaded file content is not an allowed media format.");
    }
    if (isVideo) {
      if (detectedType !== "video/mp4") {
        return await failAndCleanup("invalid-argument", "Live videos must be MP4 files.");
      }
    } else if (!ALLOWED_IMAGE_CONTENT_TYPES.has(detectedType) ||
      !isCompatibleContentType(record.contentType, detectedType)) {
      return await failAndCleanup("invalid-argument", "Uploaded file magic bytes do not match declared contentType.");
    }

    let blobSha: string;
    if (isVideo) {
      const bytes = await storage.get("private", record.stagingObject);
      if (bytes.length !== record.contentLength || sha256Hex(bytes) !== record.sha256) {
        return await failAndCleanup("invalid-argument", "Uploaded file digest does not match declared sha256.");
      }
      const check = inspectLiveVideo(bytes);
      if (!check.ok) {
        return await failAndCleanup("invalid-argument", "The live video is not allowed.", {liveVideo: check.error});
      }
      blobSha = gitBlobSha(bytes);
    } else if (isFrame) {
      const bytes = await storage.get("private", record.stagingObject);
      if (bytes.length !== record.contentLength || sha256Hex(bytes) !== record.sha256) {
        return await failAndCleanup("invalid-argument", "Uploaded file digest does not match declared sha256.");
      }
      try {
        const sharp = (await import("sharp")).default;
        await sharp(bytes, {failOn: "warning", limitInputPixels: 1440 * 3200}).raw().toBuffer();
      } catch {
        return await failAndCleanup("invalid-argument", "Live frames must be decodable images within the video frame limit.");
      }
      blobSha = gitBlobSha(bytes);
    } else {
      const hashes = await storage.streamHashes("private", record.stagingObject, record.contentLength);
      if (hashes.sha256 !== record.sha256) {
        return await failAndCleanup("invalid-argument", "Uploaded file digest does not match declared sha256.");
      }
      blobSha = hashes.gitSha;
    }

    const asset = await promoteStagedUpload({
      repo: record.repo,
      path: record.path,
      sha: blobSha,
      uid: callerUid,
      sourceKind: "owned",
      uploadId: record.uploadId,
      stagingObject: record.stagingObject,
      stagingEtag,
      size: record.contentLength,
      sha256: record.sha256,
      contentType: detectedType,
      client: storage,
    });

    const downloadUrl = asset.previewObjectId ? ownedThumbnailUrl(asset) : "";
    const receipt: FinalizeOwnedUploadResponse = {
      content: {path: record.path, sha: blobSha, download_url: downloadUrl},
      sourceKind: "owned",
      uploadId: record.uploadId,
      objectId: asset.objectId,
      sha256: asset.sha256,
      size: record.contentLength,
      contentType: detectedType,
    };

    const week = weekStartUtc(nowMs);
    const countsAsWall = isWallSubmissionUpload(record.repo, record.path);
    const intentRef = db.collection(UPLOAD_INTENTS).doc(ownedIntentId(record.repo, record.path));
    const uploadRef = db.collection(UPLOADS).doc(ownedUploadRecordId(record.repo, record.path, blobSha));
    const statsRef = db.collection(UPLOAD_STATS).doc(callerUid);
    const registryRef = db.collection("r2ObjectRegistry").doc(asset.objectId);
    const generation = randomUUID();

    const commitOutcome = await db.runTransaction(async (tx) => {
      const [currentStagingSnap, userSnap, barrierSnap, intentSnap, statsSnap, registrySnap] = await Promise.all([
        tx.get(stagingRef),
        tx.get(userRef),
        tx.get(barrierRef),
        tx.get(intentRef),
        tx.get(statsRef),
        tx.get(registryRef),
      ]);
      const currentStaging = currentStagingSnap.data() as StagingRecord | undefined;
      if (currentStaging?.status === "complete" && currentStaging.response) {
        return {kind: "complete" as const, response: currentStaging.response};
      }
      if (!isActiveContentOwner(userSnap, barrierSnap)) {
        if (registrySnap.exists && registrySnap.data()?.status !== "tombstoned") {
          tx.update(registryRef, {
            status: "tombstoned",
            cleanupNotBeforeMs: nowMs + 5 * 60_000,
            deletedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
        tx.update(stagingRef, {status: "closed", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
        return {kind: "closed" as const};
      }
      if (!currentStaging || currentStaging.status !== "finalizing" ||
        currentStaging.finalizeAttemptId !== attemptId) {
        throw new HttpsError("failed-precondition", "Upload finalization lease expired.");
      }
      if (registrySnap.data()?.status !== "active" || registrySnap.data()?.objectId !== asset.objectId) {
        throw new HttpsError("failed-precondition", "Promoted upload is no longer active.");
      }
      if (intentSnap.exists) {
        const existingIntent = intentSnap.data() ?? {};
        if (existingIntent.uid !== callerUid) {
          tx.update(registryRef, {
            status: "tombstoned",
            cleanupNotBeforeMs: nowMs + 5 * 60_000,
            deletedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          tx.update(stagingRef, {status: "failed", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
          return {kind: "error" as const, code: "permission-denied" as const, message: "This upload path is already claimed."};
        }
        if (existingIntent.status === "complete") {
          if (existingIntent.blobSha === blobSha && existingIntent.uploadId === record.uploadId) {
            tx.update(stagingRef, {
              status: "complete",
              response: receipt,
              objectId: asset.objectId,
              sha: blobSha,
              completedAtMs: nowMs,
              finalizeAttemptId: "",
              finalizeExpiresAtMs: 0,
            });
            return {kind: "complete" as const, response: receipt};
          }
          tx.update(registryRef, {
            status: "tombstoned",
            cleanupNotBeforeMs: nowMs + 5 * 60_000,
            deletedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          tx.update(stagingRef, {status: "failed", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
          return {kind: "error" as const, code: "already-exists" as const, message: "File already exists."};
        }
        if (existingIntent.status === "pending" && typeof existingIntent.attemptExpiresAt === "number" &&
          existingIntent.attemptExpiresAt > nowMs) {
          tx.update(registryRef, {
            status: "tombstoned",
            cleanupNotBeforeMs: nowMs + 5 * 60_000,
            deletedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          tx.update(stagingRef, {status: "failed", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
          return {kind: "error" as const, code: "resource-exhausted" as const, message: "Upload is already in progress."};
        }
        if (existingIntent.status === "deleting") {
          tx.update(registryRef, {
            status: "tombstoned",
            cleanupNotBeforeMs: nowMs + 5 * 60_000,
            deletedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          tx.update(stagingRef, {status: "failed", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
          return {kind: "error" as const, code: "resource-exhausted" as const, message: "Deletion is already in progress."};
        }
      }

      const stats = statsSnap.data() ?? {};
      const weekCount = stats.week === week && typeof stats.weekCount === "number" ? stats.weekCount : 0;
      const chargeWeekly = countsAsWall && userSnap.data()?.premium !== true;
      if (chargeWeekly && weekCount >= FREE_WALLS_PER_WEEK) {
        tx.update(registryRef, {
          status: "tombstoned",
          cleanupNotBeforeMs: nowMs + 5 * 60_000,
          deletedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.update(stagingRef, {status: "failed", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
        return {kind: "weekly-limit" as const};
      }
      if (chargeWeekly) {
        tx.set(statsRef, {...stats, week, weekCount: weekCount + 1});
      }
      const savedResponse = {
        content: {path: record.path, sha: blobSha, download_url: downloadUrl},
        sourceKind: "owned" as const,
      };
      tx.set(uploadRef, {
        uid: callerUid,
        repo: record.repo,
        path: record.path,
        sha: blobSha,
        sourceKind: "owned",
        retainedAsset: asset,
        generation,
        weeklyQuotaCharged: chargeWeekly,
        uploadWeek: week,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      tx.set(intentRef, {
        uid: callerUid,
        repo: record.repo,
        path: record.path,
        sha: blobSha,
        blobSha,
        sourceKind: "owned",
        uploadId: record.uploadId,
        status: "complete",
        generation,
        weeklyQuotaCharged: chargeWeekly,
        uploadWeek: week,
        retainedAsset: asset,
        response: savedResponse,
        attemptId: "",
        attemptExpiresAt: 0,
      });
      tx.update(stagingRef, {
        status: "complete",
        response: receipt,
        objectId: asset.objectId,
        sha: blobSha,
        completedAtMs: nowMs,
        finalizeAttemptId: "",
        finalizeExpiresAtMs: 0,
      });
      return {kind: "complete" as const, response: receipt};
    }).catch(async (error: unknown) => {
      // Promotion already made the registry entry active. Without a committed intent nothing references it, so
      // tombstone it; sweepR2Tombstones then deletes the copied bytes.
      await tombstoneOrphanPromotion(stagingRef, registryRef, asset.objectId, attemptId, nowMs);
      throw error;
    });

    await storage.delete("private", record.stagingObject).catch(() => undefined);
    if (commitOutcome.kind === "closed" || commitOutcome.kind === "weekly-limit" || commitOutcome.kind === "error") {
      await storage.delete("private", asset.object).catch(() => undefined);
      if (asset.previewObjectId) {
        await storage.delete("preview", `previews/${asset.previewObjectId}.img`).catch(() => undefined);
      }
      if (commitOutcome.kind === "closed") {
        throw new HttpsError("failed-precondition", "account-closed");
      }
      if (commitOutcome.kind === "weekly-limit") {
        throw new HttpsError("resource-exhausted", "Free weekly wallpaper upload limit reached.");
      }
      throw new HttpsError(commitOutcome.code, commitOutcome.message);
    }
    return commitOutcome.response;
  } catch (error) {
    if (error instanceof PermanentOwnedAssetError) {
      await markStagingTerminal(stagingRef, attemptId, "failed");
      await storage.delete("private", record.stagingObject).catch(() => undefined);
      throw new HttpsError("failed-precondition", error.message);
    }
    if (!(error instanceof HttpsError)) {
      await releaseFinalizeLease(stagingRef, attemptId);
    }
    throw error;
  }
}

export const requestOwnedUploadUrl = onCall(
  {region: CALLABLE_REGIONS, cors: true, secrets: r2Secrets, timeoutSeconds: 30},
  async (request: CallableRequest<unknown>) => createOwnedUploadUrl(accountUid(request.auth) ?? "", request.data),
);

export const finalizeOwnedUpload = onCall(
  {region: CALLABLE_REGIONS, cors: true, secrets: r2Secrets, timeoutSeconds: 120, memory: "512MiB", concurrency: 4},
  async (request: CallableRequest<unknown>) => completeOwnedUpload(accountUid(request.auth) ?? "", request.data),
);
