import * as admin from "firebase-admin";
import {createHash} from "node:crypto";
import {onDocumentWritten} from "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {defineSecret} from "firebase-functions/params";
import {AI_LEGACY_UID, AI_STORAGE_REPO, aiUploadId, isAiPreview, parseAiSource} from "./aiWallSource";
import {db, REGION} from "./common";
import {R2SourceChangedError, R2Storage, r2Env, r2ObjectId, r2Secrets} from "./r2Storage";
import {STUDIO_ACCOUNT} from "./studio/account";
import {STUDIO_ASSET_BASE, verifiedStudioSource} from "./studio/assetSource";
import {isLiveFramePath, isLiveVideoPath} from "./liveVideo";
import {isActiveContentOwner, verifiedUidForEmail} from "./authoredContentUid";

const hash = (value: string | Buffer) => createHash("sha256").update(value).digest("hex");
const validId = (value: unknown): value is string => typeof value === "string" &&
  /^[A-Za-z0-9_-]{1,200}$/.test(value);
export const ownedAssetStorageEnabled = (): boolean => (["R2_ACCOUNT_ID", "R2_PRIVATE_BUCKET", "R2_PREVIEW_BUCKET",
  "R2_PREVIEW_BASE_URL"] as const).some((key) => !!r2Env(key));
export class PermanentOwnedAssetError extends Error {}
class R2IntegrityError extends PermanentOwnedAssetError {}
/** Storage "repo" of Prism Studio walls: their source is the worker bucket, not a GitHub repository. */
export const STUDIO_STORAGE_REPO = "prism-studio";
/** Storage "repo" of a legacy original kept in the project's Firebase Storage bucket. It is imported like GitHub. */
export const FIREBASE_STORAGE_REPO = "firebase-storage";
export const LEGACY_FIREBASE_BUCKET = "prism-wallpapers.appspot.com";
export type SourceKind = "owned" | "studio" | "ai";
export type UploadIdentity = {repo: string; path: string; sha: string; uid?: string; sourceKind?: SourceKind;
  uploadId?: string};
const objectPrefix = (kind?: SourceKind) => kind === "owned" ? "private-originals" :
  kind === "studio" ? "studio-originals" : kind === "ai" ? "ai-originals" : "retained";
const SOURCE_KINDS: readonly string[] = ["owned", "studio", "ai"];

/** The `{bucket}/{object}` path of a public Firebase Storage download URL in the legacy bucket, or null. */
export function firebaseStoragePath(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  try {
    const url = new URL(raw);
    const match = /^\/v0\/b\/([^/]+)\/o\/([^/]+)$/.exec(url.pathname);
    const params = [...url.searchParams.keys()];
    if (url.protocol !== "https:" || url.hostname !== "firebasestorage.googleapis.com" || url.port || url.username ||
      url.password || url.hash || !match || match[1] !== LEGACY_FIREBASE_BUCKET || url.searchParams.get("alt") !== "media" ||
      params.some((key) => key !== "alt" && key !== "token") || params.length !== new Set(params).size) return null;
    const name = decodeURIComponent(match[2]);
    if (!name || name.length > 1024 || name.startsWith("/") || name.includes("\\") ||
      name.split("/").some((part) => !part || part === "." || part === "..") ||
      Array.from(name).some((character) => character.charCodeAt(0) < 32)) return null;
    return `${LEGACY_FIREBASE_BUCKET}/${name}`;
  } catch {
    return null;
  }
}
export type StoredUpload = UploadIdentity & {
  bucket: string; object: string; objectId: string; sha256: string; uid: string; previewObjectId?: string; uploadId?: string;
};
function objectName(input: UploadIdentity & {uid: string; digest?: string}): string {
  const repos = input.sourceKind === "studio" ? [STUDIO_STORAGE_REPO] : input.sourceKind === "ai" ? [AI_STORAGE_REPO] :
    [process.env.GH_REPO_WALLS, process.env.GH_REPO_SETUPS, FIREBASE_STORAGE_REPO];
  if (!input.repo || !repos.includes(input.repo) || !/^[a-f0-9]{40}$/.test(input.sha) ||
    !input.path || input.path.length > 1024 || input.path.startsWith("/") || input.path.includes("\\") ||
    input.path.split("/").some((part) => !part || part === "." || part === "..")) throw new Error("Invalid upload identity");
  if (!validId(input.uid)) throw new Error("Invalid upload identity");
  const digest = input.digest ?? "";
  const objectId = r2ObjectId(input, digest);
  return `${objectPrefix(input.sourceKind)}/${objectId}`;
}
export async function retainUpload(input: UploadIdentity & {uid: string; bytes: Buffer}): Promise<StoredUpload> {
  if (!validId(input.uid) || !input.bytes.length) throw new Error("Invalid retained upload");
  const blobSha = createHash("sha1").update(`blob ${input.bytes.length}\0`).update(input.bytes).digest("hex");
  if (blobSha !== input.sha) throw new Error("Upload bytes do not match Git blob SHA");
  const client = new R2Storage();
  const digest = hash(input.bytes);
  const objectId = r2ObjectId(input, digest);
  const object = objectName({...input, digest});
  const bucket = r2Env("R2_PRIVATE_BUCKET");
  if (!bucket) throw new Error("R2 private bucket is not configured");
  const registry = db.collection("r2ObjectRegistry").doc(objectId);
  const accountFencedAsset = input.sourceKind === "owned" &&
    (isLiveVideoPath(input.path) || isLiveFramePath(input.path));
  const ownerRef = accountFencedAsset ? db.collection("usersv2").doc(input.uid) : undefined;
  const deletionStateRef = accountFencedAsset ? db.collection("creatorDeletionState").doc(input.uid) : undefined;
  const registryData = await db.runTransaction(async (tx) => {
    const [current, owner, deletionState] = await Promise.all([
      tx.get(registry),
      ...(ownerRef && deletionStateRef ? [tx.get(ownerRef), tx.get(deletionStateRef)] : []),
    ]);
    if (accountFencedAsset && !isActiveContentOwner(owner!, deletionState!)) {
      throw new PermanentOwnedAssetError("Creator account is closed");
    }
    if (current.exists && current.data()?.status === "tombstoned") throw new PermanentOwnedAssetError("Retained object was deleted");
    if (current.exists && (current.data()?.object !== object || current.data()?.uid !== input.uid ||
      current.data()?.sha256 !== digest)) throw new PermanentOwnedAssetError("Retained object identity conflict");
    if (!current.exists) {
      tx.create(registry, {status: "writing", bucket, object, objectId, sha256: digest, uid: input.uid,
        repo: input.repo, path: input.path, sha: input.sha, sourceKind: input.sourceKind ?? "github", uploadId: input.uploadId ?? "imported",
        ...(previewId(input) ? {previewObjectId: objectId} : {})});
    }
    return current.data();
  });
  if (registryData?.status === "tombstoned") throw new PermanentOwnedAssetError("Retained object was deleted");
  const type = contentType(input.bytes);
  await client.put("private", object, input.bytes, {sha256: digest, uid: input.uid, objectid: objectId,
    repo64: Buffer.from(input.repo).toString("base64url"), path64: Buffer.from(input.path).toString("base64url"),
    gitsha: input.sha, uploadid: input.uploadId ?? "imported"}, type);
  const privateHead = await client.head("private", object);
  if (!privateHead || privateHead.objectId !== objectId || privateHead.sha256 !== digest || privateHead.uid !== input.uid ||
    privateHead.repo !== input.repo || privateHead.path !== input.path || privateHead.gitSha !== input.sha ||
    privateHead.size !== input.bytes.length || privateHead.uploadId !== (input.uploadId ?? "imported")) {
    throw new PermanentOwnedAssetError("Retained upload mismatch");
  }
  let previewObjectId: string | undefined;
  if (previewId(input)) {
    previewObjectId = objectId;
    await client.put("preview", `previews/${objectId}.img`, input.bytes,
      {sha256: digest, objectid: objectId}, type);
    const preview = await client.head("preview", `previews/${objectId}.img`);
    if (!preview || preview.sha256 !== digest || preview.objectId !== objectId || preview.size !== input.bytes.length) {
      throw new PermanentOwnedAssetError("Retained preview mismatch");
    }
  }
  const active = await db.runTransaction(async (tx) => {
    const [current, owner, deletionState] = await Promise.all([
      tx.get(registry),
      ...(ownerRef && deletionStateRef ? [tx.get(ownerRef), tx.get(deletionStateRef)] : []),
    ]);
    const data = current.data();
    if (!data || data.status === "tombstoned" || data.object !== object || data.sha256 !== digest) return false;
    if (accountFencedAsset && !isActiveContentOwner(owner!, deletionState!)) {
      tx.update(registry, {status: "tombstoned", cleanupNotBeforeMs: Date.now(),
        deletedAt: admin.firestore.FieldValue.serverTimestamp()});
      return false;
    }
    if (data.status === "writing") tx.update(registry, {status: "active"});
    return true;
  });
  if (!active) {
    await client.delete("private", object);
    if (previewObjectId) await client.delete("preview", `previews/${previewObjectId}.img`);
    throw new PermanentOwnedAssetError("Retained object was deleted during upload");
  }
  return {repo: input.repo, path: input.path, sha: input.sha, uid: input.uid,
    ...(input.sourceKind ? {sourceKind: input.sourceKind} : {}),
    bucket, object, objectId, sha256: digest, ...(input.uploadId ? {uploadId: input.uploadId} : {}),
    ...(previewObjectId ? {previewObjectId} : {})};
}
export type PromoteStagedUploadInput = UploadIdentity & {
  uid: string;
  sourceKind: "owned";
  uploadId: string;
  stagingObject: string;
  /** ETag of the staged object read before validation; the copy fails if the object was replaced since. */
  stagingEtag: string;
  size: number;
  sha256: string;
  contentType: string;
  client?: R2Storage;
};
/**
 * Promotes a server-verified staged object in the private R2 bucket to its final `private-originals/{objectId}`
 * key (and public `previews/{objectId}.img` when applicable), matching all `retainUpload` security invariants
 * without re-uploading full bytes from Cloud Functions.
 */
export async function promoteStagedUpload(input: PromoteStagedUploadInput): Promise<StoredUpload> {
  if (!validId(input.uid) || !Number.isSafeInteger(input.size) || input.size < 1 ||
    !/^[a-f0-9]{64}$/.test(input.sha256) || !/^[A-Za-z0-9_-]{1,80}$/.test(input.uploadId) ||
    !input.stagingObject || !/^staging-uploads\/[A-Za-z0-9_-]{1,80}$/.test(input.stagingObject) ||
    !input.stagingEtag) {
    throw new Error("Invalid staged upload");
  }
  const client = input.client ?? new R2Storage();
  const digest = input.sha256;
  const objectId = r2ObjectId(input, digest);
  const object = objectName({...input, digest});
  const bucket = r2Env("R2_PRIVATE_BUCKET");
  if (!bucket) throw new Error("R2 private bucket is not configured");
  const registry = db.collection("r2ObjectRegistry").doc(objectId);
  const ownerRef = db.collection("usersv2").doc(input.uid);
  const deletionStateRef = db.collection("creatorDeletionState").doc(input.uid);
  const needsPreview = previewId(input);
  const registryData = await db.runTransaction(async (tx) => {
    const [current, owner, deletionState] = await Promise.all([
      tx.get(registry),
      tx.get(ownerRef),
      tx.get(deletionStateRef),
    ]);
    if (!isActiveContentOwner(owner, deletionState)) {
      throw new PermanentOwnedAssetError("Creator account is closed");
    }
    if (current.exists && current.data()?.status === "tombstoned") {
      throw new PermanentOwnedAssetError("Retained object was deleted");
    }
    if (current.exists && (current.data()?.object !== object || current.data()?.uid !== input.uid ||
      current.data()?.sha256 !== digest)) {
      throw new PermanentOwnedAssetError("Retained object identity conflict");
    }
    if (!current.exists) {
      tx.create(registry, {
        status: "writing", bucket, object, objectId, sha256: digest, uid: input.uid,
        repo: input.repo, path: input.path, sha: input.sha, sourceKind: input.sourceKind,
        uploadId: input.uploadId, ...(needsPreview ? {previewObjectId: objectId} : {}),
      });
    }
    return current.data();
  });
  if (registryData?.status === "tombstoned") throw new PermanentOwnedAssetError("Retained object was deleted");
  try {
    await client.copyObject("private", input.stagingObject, "private", object, {
      sha256: digest, uid: input.uid, objectid: objectId,
      repo64: Buffer.from(input.repo).toString("base64url"), path64: Buffer.from(input.path).toString("base64url"),
      gitsha: input.sha, uploadid: input.uploadId,
    }, input.contentType, input.stagingEtag);
  } catch (error) {
    if (error instanceof R2SourceChangedError) {
      throw new PermanentOwnedAssetError("Staged upload changed after validation");
    }
    throw error;
  }
  const privateHead = await client.head("private", object);
  if (!privateHead || privateHead.objectId !== objectId || privateHead.sha256 !== digest ||
    privateHead.uid !== input.uid || privateHead.repo !== input.repo || privateHead.path !== input.path ||
    privateHead.gitSha !== input.sha || privateHead.size !== input.size || privateHead.uploadId !== input.uploadId) {
    throw new PermanentOwnedAssetError("Retained upload mismatch");
  }
  let previewObjectId: string | undefined;
  if (needsPreview) {
    previewObjectId = objectId;
    await client.copyObject("private", object, "preview", `previews/${objectId}.img`,
      {sha256: digest, objectid: objectId}, input.contentType);
    const preview = await client.head("preview", `previews/${objectId}.img`);
    if (!preview || preview.sha256 !== digest || preview.objectId !== objectId || preview.size !== input.size) {
      throw new PermanentOwnedAssetError("Retained preview mismatch");
    }
  }
  const active = await db.runTransaction(async (tx) => {
    const [current, owner, deletionState] = await Promise.all([
      tx.get(registry),
      tx.get(ownerRef),
      tx.get(deletionStateRef),
    ]);
    const data = current.data();
    if (!data || data.status === "tombstoned" || data.object !== object || data.sha256 !== digest) return false;
    if (!isActiveContentOwner(owner, deletionState)) {
      tx.update(registry, {
        status: "tombstoned", cleanupNotBeforeMs: Date.now(),
        deletedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      return false;
    }
    if (data.status === "writing") tx.update(registry, {status: "active"});
    return true;
  });
  if (!active) {
    await client.delete("private", object);
    if (previewObjectId) await client.delete("preview", `previews/${previewObjectId}.img`);
    throw new PermanentOwnedAssetError("Retained object was deleted during upload");
  }
  return {
    repo: input.repo, path: input.path, sha: input.sha, uid: input.uid, sourceKind: input.sourceKind,
    bucket, object, objectId, sha256: digest, uploadId: input.uploadId,
    ...(previewObjectId ? {previewObjectId} : {}),
  };
}
export async function verifyStoredUploadRegistry(asset: StoredUpload, tx?: FirebaseFirestore.Transaction): Promise<void> {
  if (!stored(asset)) throw new R2IntegrityError("Retained upload identity is invalid");
  const registryRef = db.collection("r2ObjectRegistry").doc(asset.objectId);
  const registry = (tx ? (await tx.get(registryRef)).data() : (await registryRef.get()).data());
  if (!registry || registry.status !== "active" || registry.bucket !== asset.bucket || registry.object !== asset.object ||
    registry.objectId !== asset.objectId || registry.sha256 !== asset.sha256 ||
    registry.uid !== asset.uid || registry.repo !== asset.repo || registry.path !== asset.path || registry.sha !== asset.sha ||
    registry.sourceKind !== (asset.sourceKind ?? "github") || registry.uploadId !== (asset.uploadId ?? "imported") ||
    registry.previewObjectId !== asset.previewObjectId) throw new R2IntegrityError("Retained upload registry mismatch");
}
export async function verifyStoredUpload(asset: StoredUpload, expectedSize?: number, verifyBytes = false,
  tx?: FirebaseFirestore.Transaction): Promise<void> {
  if (!stored(asset)) throw new R2IntegrityError("Retained upload identity is invalid");
  // Run together to save a wait. A registry error still wins, so callers see the same error as before.
  const [registry, object] = await Promise.allSettled([
    verifyStoredUploadRegistry(asset, tx), verifyStoredUploadObject(asset, expectedSize),
  ]);
  if (registry.status === "rejected") throw registry.reason;
  if (object.status === "rejected") throw object.reason;
  if (verifyBytes && hash(await new R2Storage().get("private", asset.object)) !== asset.sha256) {
    throw new R2IntegrityError("Retained upload content mismatch");
  }
}
/** The R2 half of `verifyStoredUpload`: the stored object still carries the identity of this upload. */
export async function verifyStoredUploadObject(asset: StoredUpload, expectedSize?: number): Promise<void> {
  const metadata = await new R2Storage().head("private", asset.object);
  if (!metadata || metadata.objectId !== asset.objectId || metadata.sha256 !== asset.sha256 || metadata.uid !== asset.uid ||
    metadata.repo !== asset.repo || metadata.path !== asset.path || metadata.gitSha !== asset.sha ||
    metadata.uploadId !== (asset.uploadId ?? "imported") ||
    expectedSize !== undefined && metadata.size !== expectedSize) throw new R2IntegrityError("Retained upload mismatch");
}
export async function deleteRetainedUpload(input: UploadIdentity & {expected?: StoredUpload;
  authorize?: (tx: FirebaseFirestore.Transaction) => Promise<void>}): Promise<void> {
  if (!input.expected) throw new Error("Expected retained upload identity is required");
  const expected = input.expected;
  if (!stored(expected)) throw new Error("Expected retained upload identity is invalid");
  if (expected.repo !== input.repo || expected.path !== input.path || expected.sha !== input.sha ||
    (expected.sourceKind === "owned") !== (input.sourceKind === "owned")) throw new Error("Retained upload identity mismatch");
  const registry = db.collection("r2ObjectRegistry").doc(expected.objectId);
  const authorized = await db.runTransaction(async (tx) => {
    await input.authorize?.(tx);
    const current = await tx.get(registry);
    const data = current.data();
    if (!data || data.object !== expected.object || data.sha256 !== expected.sha256 || data.uid !== expected.uid ||
    data.bucket !== expected.bucket || data.objectId !== expected.objectId || data.repo !== expected.repo ||
    data.path !== expected.path || data.sha !== expected.sha || data.sourceKind !== (expected.sourceKind ?? "github") ||
    data.uploadId !== (expected.uploadId ?? "imported") || data.previewObjectId !== expected.previewObjectId) return false;
    if (data.status !== "tombstoned") {
      tx.update(registry, {status: "tombstoned",
        cleanupNotBeforeMs: Date.now() + 5 * 60_000, deletedAt: admin.firestore.FieldValue.serverTimestamp()});
    }
    return true;
  });
  if (!authorized) throw new Error("Retained upload registry mismatch");
  // Tombstone first: binders read this registry in their transaction, so their writes conflict with deletion.
  for (const field of ["original.object", "thumb.object"]) {
    const manifests = await db.collection("ownedAssets").where(field, "==", expected.object).get();
    for (const manifest of manifests.docs) {
      await db.runTransaction(async (tx) => {
        const current = (await tx.get(manifest.ref)).data();
        const asset = field === "original.object" ? current?.original : current?.thumb;
        if (current?.status === "ready" && asset?.objectId === expected.objectId) tx.update(manifest.ref, {status: "deleted"});
      });
    }
  }
  const client = new R2Storage();
  await client.delete("private", expected.object);
  if (expected.previewObjectId) await client.delete("preview", `previews/${expected.previewObjectId}.img`);
}
export function isProfileAssetPath(path: string): boolean {
  const name = path.split("/").pop() ?? "";
  return name.startsWith("profile_") || path.startsWith("profile/");
}
function previewId(input: UploadIdentity) {
  if (input.sourceKind === "ai") return input.repo === AI_STORAGE_REPO && isAiPreview(input.path, input.uploadId);
  const name = input.path.split("/").pop() ?? "";
  if (input.sourceKind === "studio") return input.repo === STUDIO_STORAGE_REPO && name.startsWith("thumb_");
  // Live videos, moderation frames, and profile avatars/covers are served from the public preview bucket like thumbnails.
  // Profile assets publish only from a direct profile upload: a legacy githubPutFile wallpaper named profile_* stays private.
  return input.repo === process.env.GH_REPO_WALLS &&
    (name.startsWith("thumb_") || (input.sourceKind === "owned" &&
      (isLiveVideoPath(name) || isLiveFramePath(name) ||
        (isProfileAssetPath(input.path) && isDirectProfileUploadId(input.uploadId)))));
}
/** Upload id prefix for finalizeOwnedUpload profile uploads. Legacy githubPutFile ids are bare UUIDs. */
export const DIRECT_PROFILE_UPLOAD_ID_PREFIX = "dprofile_";
export function isDirectProfileUploadId(uploadId: string | undefined): boolean {
  return typeof uploadId === "string" && uploadId.startsWith(DIRECT_PROFILE_UPLOAD_ID_PREFIX);
}
export function stored(value: unknown): value is StoredUpload {
  if (!value || typeof value !== "object") return false;
  const asset = value as Partial<StoredUpload>;
  const kind = SOURCE_KINDS.includes(asset.sourceKind as string) ? asset.sourceKind : undefined;
  const prefix = objectPrefix(kind);
  let expectedObject: string;
  try {
    expectedObject = objectName({repo: asset.repo as string, path: asset.path as string, sha: asset.sha as string,
      uid: asset.uid as string, ...(kind ? {sourceKind: kind} : {}),
      ...(asset.uploadId ? {uploadId: asset.uploadId} : {}), digest: asset.sha256 as string});
  } catch {
    return false;
  }
  return "bucket" in value && value.bucket === r2Env("R2_PRIVATE_BUCKET") &&
    "object" in value && typeof value.object === "string" &&
    ((kind !== undefined && asset.sourceKind === kind && new RegExp(`^${prefix}/[a-f0-9]{64}$`).test(value.object)) ||
      (!("sourceKind" in value) && /^retained\/[a-f0-9]{64}$/.test(value.object))) &&
    "objectId" in value && typeof value.objectId === "string" && /^[a-f0-9]{64}$/.test(value.objectId) &&
    "sha256" in value && typeof value.sha256 === "string" && /^[a-f0-9]{64}$/.test(value.sha256) &&
    "uid" in value && validId(value.uid) && "repo" in value && typeof value.repo === "string" &&
    "path" in value && typeof value.path === "string" && "sha" in value && typeof value.sha === "string" &&
    value.objectId === r2ObjectId({uid: value.uid as string, repo: value.repo as string, path: value.path as string,
      sha: value.sha as string, ...(kind ? {sourceKind: kind} : {}),
      ...(asset.uploadId ? {uploadId: asset.uploadId} : {})}, value.sha256 as string) &&
    value.object === `${prefix}/${value.objectId}` && value.object === expectedObject &&
    (!asset.uploadId || (typeof asset.uploadId === "string" && /^[A-Za-z0-9_-]{1,80}$/.test(asset.uploadId))) &&
    (!("previewObjectId" in value) || (value.previewObjectId === value.objectId && typeof asset.path === "string" &&
      previewId({repo: asset.repo as string, path: asset.path, sha: asset.sha as string, ...(kind ? {sourceKind: kind} : {}),
        ...(asset.uploadId ? {uploadId: asset.uploadId} : {})}) === true));
}
const MP4_SNIFF_BRANDS = new Set(["isom", "iso2", "iso3", "iso4", "iso5", "iso6", "mp41", "mp42", "avc1", "M4V ", "M4VP",
  "dash", "msnv", "3gp4", "3gp5", "3gp6"]);

/** Strict magic-byte media sniffer; returns null when the header does not match an allowed image or MP4 signature. */
export function sniffMediaContentType(bytes: Buffer): string | null {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return "image/jpeg";
  if (bytes.length >= 8 && bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) {
    return "image/png";
  }
  if (bytes.length >= 6 && /^GIF8[79]a$/.test(bytes.subarray(0, 6).toString("latin1"))) return "image/gif";
  if (bytes.length >= 12 && bytes.subarray(0, 4).toString("latin1") === "RIFF" &&
    bytes.subarray(8, 12).toString("latin1") === "WEBP") return "image/webp";
  if (bytes.length >= 12 && bytes.subarray(4, 8).toString("latin1") === "ftyp") {
    const brand = bytes.subarray(8, 12).toString("latin1");
    if (brand === "avif") return "image/avif";
    if (["heic", "heix", "hevc", "heim", "heis"].includes(brand)) return "image/heic";
    if (["mif1", "msf1"].includes(brand)) return "image/heif";
    if (brand !== "qt  ") {
      if (MP4_SNIFF_BRANDS.has(brand)) return "video/mp4";
      const boxSize = bytes.readUInt32BE(0);
      const limit = Math.min(bytes.length, boxSize >= 16 ? boxSize : bytes.length);
      for (let at = 16; at + 4 <= limit; at += 4) {
        if (MP4_SNIFF_BRANDS.has(bytes.subarray(at, at + 4).toString("latin1"))) return "video/mp4";
      }
    }
  }
  return null;
}
function contentType(bytes: Buffer): string {
  if (bytes.subarray(4, 8).toString("latin1") === "ftyp") {
    const brand = bytes.subarray(8, 12).toString("latin1");
    if (brand === "avif") return "image/avif";
    if (["heic", "heix", "hevc", "heim", "heis"].includes(brand)) return "image/heic";
    if (["mif1", "msf1"].includes(brand)) return "image/heif";
    return "video/mp4";
  }
  return bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])) ? "image/png" :
    bytes.subarray(8, 12).toString() === "WEBP" ? "image/webp" : /^GIF8[79]a$/.test(bytes.subarray(0, 6).toString()) ?
      "image/gif" : "image/jpeg";
}
export function ownedThumbnailUrl(asset: StoredUpload): string {
  if (!stored(asset) || !asset.previewObjectId) throw new Error("Owned preview is not available");
  const base = r2Env("R2_PREVIEW_BASE_URL");
  if (!base) throw new Error("Owned thumbnail endpoint is not configured");
  const parsed = new URL(base);
  if (parsed.protocol !== "https:" || parsed.username || parsed.password || parsed.port || parsed.search || parsed.hash) {
    throw new Error("Invalid owned thumbnail endpoint");
  }
  return `${parsed.href.replace(/\/$/, "")}/previews/${asset.previewObjectId}.img`;
}
async function proveAsset(data: admin.firestore.DocumentData, prefix: "wallpaper" | "thumb",
  tx: admin.firestore.Transaction): Promise<{upload: StoredUpload; url: string; kind: "owned" | "github"} | null> {
  const repo = process.env.GH_REPO_WALLS;
  const owner = process.env.GH_USERNAME;
  const path = data[`${prefix}_path`];
  const sha = data[`${prefix}_sha`];
  if (!repo || !owner || typeof path !== "string" || typeof sha !== "string") return null;
  try {
    if (![process.env.GH_REPO_WALLS, process.env.GH_REPO_SETUPS].includes(repo) || !/^[a-f0-9]{40}$/.test(sha) ||
      path.length > 1024 || path.startsWith("/") || path.includes("\\") ||
      path.split("/").some((part) => !part || part === "." || part === "..")) return null;
  } catch {
    return null;
  }
  const raw = data[prefix === "thumb" ? "wallpaper_thumb" : "wallpaper_url"];
  if (typeof raw !== "string") return null;
  const privateOriginal = raw === "" && prefix === "wallpaper";
  const previewBase = r2Env("R2_PREVIEW_BASE_URL")?.replace(/\/$/, "");
  const privateThumb = prefix === "thumb" && !!previewBase && raw.startsWith(`${previewBase}/previews/`);
  const privateAsset = privateOriginal || privateThumb;
  const keyPrefix = privateAsset ? "owned_" : "";
  try {
    if (privateThumb) {
      const url = new URL(raw);
      const endpoint = new URL(previewBase!);
      const prefix = `${endpoint.pathname.replace(/\/$/, "")}/previews/`;
      const objectId = url.pathname.startsWith(prefix) ? url.pathname.slice(prefix.length).replace(/\.img$/, "") : "";
      if (url.protocol !== "https:" || url.hostname !== endpoint.hostname || url.port || url.search || url.hash ||
        url.username || url.password || !/^[a-f0-9]{64}$/.test(objectId) ||
        url.href !== `${endpoint.href.replace(/\/$/, "")}/previews/${objectId}.img`) {
        return null;
      }
    } else if (raw !== "" || prefix !== "wallpaper") {
      const url = new URL(raw);
      const parts = url.pathname.split("/").slice(1).map(decodeURIComponent);
      if (url.protocol !== "https:" || url.hostname !== "raw.githubusercontent.com" || url.search || url.hash ||
      url.username || url.password || url.port || parts[0].toLowerCase() !== owner.toLowerCase() ||
      parts[1] !== repo || parts.length <= path.split("/").length + 2 ||
      parts.slice(-path.split("/").length).join("/") !== path) return null;
    }
  } catch {
    return null;
  }
  let query = db.collection("githubUploads").where("path", "==", path).orderBy(admin.firestore.FieldPath.documentId()).limit(8);
  const records: admin.firestore.QueryDocumentSnapshot[] = [];
  while (true) {
    const rows = await tx.get(query);
    records.push(...rows.docs.filter((doc) => doc.data().repo === repo &&
      (privateAsset ? doc.data().sourceKind === "owned" : doc.data().sourceKind !== "owned")));
    if (records.length >= 8) return null;
    if (rows.size < 8) break;
    query = query.startAfter(rows.docs[rows.docs.length - 1]);
  }
  const receipt = records.find((doc) => doc.id === `${keyPrefix}file_${hash(`${repo}\0${path}\0${sha}`)}`)?.data();
  const intent = (await tx.get(db.collection("githubUploadIntents").doc(`${keyPrefix}path_${hash(`${repo}\0${path}`)}`))).data();
  if (!receipt || !validId(receipt.uid) || records.some((doc) => doc.data().uid !== receipt.uid) ||
    receipt.sha !== sha || intent?.status !== "complete" || intent.uid !== receipt.uid || intent.repo !== repo ||
    intent.path !== path || intent.blobSha !== sha || intent.response?.content?.path !== path ||
    intent.response?.content?.sha !== sha || intent.response?.content?.download_url !== raw) return null;
  const retained = receipt.retainedAsset;
  const intentAsset = intent.retainedAsset;
  if (privateAsset && (receipt.sourceKind !== "owned" || intent.sourceKind !== "owned" ||
    !stored(intentAsset) || !stored(retained) ||
    (["repo", "path", "sha", "uid", "bucket", "object", "objectId", "sha256", "sourceKind"] as const)
      .some((field) => intentAsset[field] !== retained[field]))) return null;
  if (!privateAsset && (receipt.sourceKind === "owned" || intent.sourceKind === "owned")) return null;
  if (!stored(retained) || retained.uid !== receipt.uid || retained.repo !== repo || retained.path !== path || retained.sha !== sha ||
    (retained.sourceKind === "owned") !== privateAsset ||
    retained.object !== objectName({...retained, digest: retained.sha256})) return null;
  if (privateThumb && raw !== ownedThumbnailUrl(retained)) return null;
  try {
    await verifyStoredUpload(retained, undefined, false, tx);
  } catch (error) {
    if (error instanceof R2IntegrityError) return null;
    throw error;
  }
  return {upload: retained, url: raw, kind: privateAsset ? "owned" : "github"};
}

export type WallBindingExpectation = {canonicalPath: string; incarnation: number; incarnationNanos: number;
  originalUrl: string; thumbUrl: string; originalPath: string; thumbPath: string; originalSha: string; thumbSha: string;
  recordedSource?: {originalPath: unknown; thumbPath: unknown; originalSha: unknown; thumbSha: unknown};
  studio?: {runId: string; candidateId: string; resolution: string};
  ai?: {generationId: string; resolution: string; email: string}};

function matchesExpectedWall(wall: FirebaseFirestore.QueryDocumentSnapshot, expected: WallBindingExpectation): boolean {
  const data = wall.data();
  return wall.ref.path === expected.canonicalPath && wall.createTime.toMillis() === expected.incarnation &&
    wall.createTime.nanoseconds === expected.incarnationNanos && data.review === true &&
    data.wallpaper_url === expected.originalUrl && data.wallpaper_thumb === expected.thumbUrl &&
    [[data.wallpaper_path, expected.originalPath], [data.thumb_path, expected.thumbPath],
      [data.wallpaper_sha, expected.originalSha], [data.thumb_sha, expected.thumbSha]]
      .every(([actual, value]) => actual === undefined || actual === "" || actual === value) &&
    (!expected.recordedSource || data.wallpaper_path === expected.recordedSource.originalPath &&
      data.thumb_path === expected.recordedSource.thumbPath && data.wallpaper_sha === expected.recordedSource.originalSha &&
      data.thumb_sha === expected.recordedSource.thumbSha) &&
    (!expected.studio || data.origin === "studio" && data.email === STUDIO_ACCOUNT.email &&
      data.studioRunId === expected.studio.runId && data.studioCandidateId === expected.studio.candidateId &&
      data.resolution === expected.studio.resolution) &&
    (!expected.ai || data.isAiGenerated === true && data.aiGenerationId === expected.ai.generationId &&
      data.resolution === expected.ai.resolution && data.email === expected.ai.email);
}

export async function dropAllowsBinding(data: FirebaseFirestore.DocumentData, tx?: FirebaseFirestore.Transaction,
  firestore: FirebaseFirestore.Firestore = db): Promise<boolean> {
  if (data.dropReserved === true) return false;
  if (!data.dropWeek) return true;
  if (typeof data.dropWeek !== "string" || !/^[A-Za-z0-9_-]{1,200}$/.test(data.dropWeek)) return false;
  const ref = firestore.collection("drops").doc(data.dropWeek);
  return (tx ? await tx.get(ref) : await ref.get()).data()?.released === true;
}

function releasedDropMarkers(data: FirebaseFirestore.DocumentData): FirebaseFirestore.UpdateData<FirebaseFirestore.DocumentData> {
  return Object.fromEntries(["dropWeek", "dropReserved"].filter((key) => data[key] !== undefined)
    .map((key) => [key, admin.firestore.FieldValue.delete()]));
}

export async function bindOwnedWall(wallId: string, expected?: WallBindingExpectation): Promise<void> {
  if (!validId(wallId) || !ownedAssetStorageEnabled()) return;
  await db.runTransaction(async (tx) => {
    const rows = await tx.get(db.collection("walls").where("id", "==", wallId).limit(2));
    if (rows.size !== 1) return;
    const wall = rows.docs[0];
    const data = wall.data();
    const ref = db.collection("ownedAssets").doc(wallId);
    const existing = (await tx.get(ref)).data();
    if (!wall.createTime || existing?.status === "deleted") return;
    if ((expected && !matchesExpectedWall(wall, expected)) || !await dropAllowsBinding(data, tx)) return;
    const incarnation = wall.createTime.toMillis();
    if (existing?.status === "ready") return;
    const proofData = expected ? {...data, wallpaper_path: expected.originalPath, thumb_path: expected.thumbPath,
      wallpaper_sha: expected.originalSha, thumb_sha: expected.thumbSha} : data;
    const original = await proveAsset(proofData, "wallpaper", tx);
    const thumb = await proveAsset(proofData, "thumb", tx);
    if (!original || !thumb || original.upload.uid !== thumb.upload.uid || original.kind !== thumb.kind) return;
    if (original.upload.previewObjectId || original.upload.path.split("/").pop()?.startsWith("thumb_") ||
      original.upload.path === thumb.upload.path || original.upload.object === thumb.upload.object || !thumb.upload.previewObjectId ||
      !thumb.upload.path.split("/").pop()?.startsWith("thumb_")) return;
    // A second logical wall must not become a free route to an original already sold on another share ID.
    // Conversely, a priced pending wall cannot bind an original that is already attached to another wall.
    const aliases = await tx.get(db.collection("ownedAssets").where("original.objectId", "==", original.upload.objectId));
    const otherAliases = aliases.docs.filter((doc) => doc.id !== wallId && doc.data().status === "ready");
    const currentPriced = Number.isSafeInteger(data.creatorPrice) && (data.creatorPrice as number) > 0;
    if (otherAliases.length > 0) {
      if (currentPriced) return;
      for (const alias of otherAliases) {
        const aliasPath = alias.data().canonicalPath;
        if (typeof aliasPath !== "string" || !aliasPath.startsWith("walls/")) continue;
        const aliasWall = (await tx.get(db.doc(aliasPath))).data();
        if (Number.isSafeInteger(aliasWall?.creatorPrice) && (aliasWall?.creatorPrice as number) > 0) return;
      }
    }
    let author: admin.auth.UserRecord;
    try {
      author = await admin.auth().getUser(original.upload.uid);
    } catch (error) {
      if (typeof error === "object" && error !== null && "code" in error && error.code === "auth/user-not-found") return;
      throw error;
    }
    if (author.disabled || !author.email || author.email !== data.email) return;
    const thumbUrl = ownedThumbnailUrl(thumb.upload);
    tx.set(ref, {status: "ready", canonicalPath: wall.ref.path, incarnation,
      incarnationNanos: wall.createTime.nanoseconds, original: original.upload,
      thumb: thumb.upload, originalUrl: original.url, thumbUrl: thumb.url,
      provenance: {kind: original.kind, uid: original.upload.uid}});
    tx.update(wall.ref, {wallpaper_url: "", wallpaper_thumb: thumbUrl, originalProtected: true,
      wallpaper_path: "", wallpaper_sha: "", thumb_path: "", thumb_sha: "",
      originalObjectId: original.upload.objectId, ...releasedDropMarkers(data)});
  });
}
async function delivery(wallId: string) {
  if (!validId(wallId)) throw new Error("Invalid wall identity");
  const [rows, manifestSnap] = await Promise.all([db.collection("walls").where("id", "==", wallId).limit(2).get(),
    db.collection("ownedAssets").doc(wallId).get()]);
  const manifest = manifestSnap.data();
  const wall = rows.docs[0];
  if (rows.size !== 1 || !wall?.createTime || manifest?.status !== "ready" ||
    manifest.canonicalPath !== wall.ref.path || manifest.incarnation !== wall.createTime.toMillis() ||
    manifest.incarnationNanos !== wall.createTime.nanoseconds ||
    !stored(manifest.original) || !stored(manifest.thumb) || wall.data().originalProtected !== true ||
    wall.data().originalObjectId !== manifest.original.objectId || wall.data().wallpaper_url !== "" ||
    wall.data().wallpaper_path !== "" || wall.data().wallpaper_sha !== "" ||
    wall.data().thumb_path !== "" || wall.data().thumb_sha !== "" ||
    wall.data().wallpaper_thumb !== ownedThumbnailUrl(manifest.thumb)) throw new Error("Owned wall unavailable");
  return {wall: wall.data(), original: manifest.original, thumb: manifest.thumb, originalUrl: manifest.originalUrl,
    thumbUrl: manifest.thumbUrl, provenance: manifest.provenance};
}
export const getOwnedWallDelivery = delivery;
export type StudioBinding = {kind: "studio"; runId: string; candidateId: string};
/** A user AI wall: `ai` when the Worker record proved its owner, `ai-legacy` when that record had expired. */
export type AiBinding = {kind: "ai"; generationId: string; uid: string} | {kind: "ai-legacy"; generationId: string};
/**
 * Binds a reviewed wall whose source has no upload receipts: a legacy GitHub or Firebase Storage wall, a Prism Studio
 * wall, or a user AI wall. Studio is checked against the server-owned candidate backlink and AI against its Worker
 * source. None of them gets a GitHub receipt or creator credit.
 */
export async function bindLegacyOwnedWall(input: {wallId: string; canonicalPath: string; incarnation: number;
  incarnationNanos: number;
  originalUrl: string; thumbUrl: string; original: StoredUpload; thumb: StoredUpload; source?: StudioBinding | AiBinding;
  expected?: WallBindingExpectation}): Promise<void> {
  const {source, expected, ...binding} = input;
  const kind = source?.kind === "studio" ? "studio" : source ? "ai" : undefined;
  if (!validId(input.wallId) || !stored(input.original) || !stored(input.thumb) ||
    input.original.sourceKind !== kind || input.thumb.sourceKind !== kind) throw new Error("Invalid legacy binding");
  if (source?.kind === "ai" || source?.kind === "ai-legacy") {
    const uid = source.kind === "ai" ? source.uid : AI_LEGACY_UID;
    const thumbKey = `ai/public/${source.generationId}.png`;
    const keys = [[`ai/original/${source.generationId}.png`, thumbKey], [thumbKey]];
    [input.original, input.thumb].forEach((asset, index) => {
      if (asset.repo !== AI_STORAGE_REPO || !keys[index].includes(asset.path) || asset.uid !== uid ||
        (source.kind === "ai" && uid === AI_LEGACY_UID) ||
        asset.uploadId !== aiUploadId(source.generationId, index === 0 ? "original" : "thumb") ||
        [input.originalUrl, input.thumbUrl][index] !== `${STUDIO_ASSET_BASE}/${asset.path}`) {
        throw new Error("Invalid AI origin");
      }
    });
    await Promise.all([verifyStoredUpload(input.original), verifyStoredUpload(input.thumb)]);
  } else if (source) {
    const keys = [`ai/studio/${source.candidateId}.jpg`, `ai/studio/thumb_${source.candidateId}.jpg`];
    const urls = [input.originalUrl, input.thumbUrl];
    [input.original, input.thumb].forEach((asset, index) => {
      if (asset.repo !== STUDIO_STORAGE_REPO || asset.path !== keys[index] || asset.uid !== STUDIO_ACCOUNT.id ||
        asset.uploadId !== source.candidateId || urls[index] !== `${STUDIO_ASSET_BASE}/${keys[index]}`) {
        throw new Error("Invalid Studio origin");
      }
    });
    await Promise.all([verifyStoredUpload(input.original), verifyStoredUpload(input.thumb)]);
  } else {
    for (const [asset, raw] of [[input.original, input.originalUrl], [input.thumb, input.thumbUrl]] as const) {
      if (asset.repo === FIREBASE_STORAGE_REPO) {
        // Only an original can come from Firebase Storage; the public thumbnail role stays a GitHub file.
        if (asset !== input.original || firebaseStoragePath(raw) !== asset.path ||
          asset.object !== objectName({...asset, digest: asset.sha256})) throw new Error("Invalid legacy origin");
        await verifyStoredUpload(asset);
        continue;
      }
      const url = new URL(raw);
      const parts = url.pathname.split("/").slice(1).map(decodeURIComponent);
      if (url.protocol !== "https:" || url.hostname !== "raw.githubusercontent.com" || url.username || url.password ||
        url.search || url.hash || url.port || parts[0].toLowerCase() !== process.env.GH_USERNAME?.toLowerCase() ||
        parts[1] !== process.env.GH_REPO_WALLS || parts.slice(-asset.path.split("/").length).join("/") !== asset.path ||
        asset.object !== objectName({...asset, digest: asset.sha256})) throw new Error("Invalid legacy origin");
      await verifyStoredUpload(asset);
    }
  }
  await db.runTransaction(async (tx) => {
    const rows = await tx.get(db.collection("walls").where("id", "==", input.wallId).limit(2));
    const ref = db.collection("ownedAssets").doc(input.wallId);
    const existing = await tx.get(ref);
    const wall = rows.docs[0];
    if (rows.size !== 1 || !wall || wall.ref.path !== input.canonicalPath ||
      wall.createTime?.toMillis() !== input.incarnation || wall.createTime.nanoseconds !== input.incarnationNanos || wall.data().review !== true ||
      wall.data().wallpaper_url !== input.originalUrl || wall.data().wallpaper_thumb !== input.thumbUrl || existing.exists ||
      (expected && !matchesExpectedWall(wall, expected)) || !await dropAllowsBinding(wall.data(), tx)) {
      throw new PermanentOwnedAssetError("Legacy wall changed or already bound");
    }
    if (source?.kind === "studio") {
      const verified = await verifiedStudioSource(input.wallId, wall.data(), tx);
      if (verified?.runId !== source.runId || verified.candidateId !== source.candidateId) {
        throw new PermanentOwnedAssetError("Studio wall changed or is not a Studio wall");
      }
    } else if (source) {
      const verified = parseAiSource(wall.data());
      if (verified?.generationId !== source.generationId || verified.originalUrl !== input.originalUrl ||
        verified.thumbUrl !== input.thumbUrl) throw new PermanentOwnedAssetError("AI wall changed or is not an AI wall");
      if (source.kind === "ai") {
        // The Worker record proved this uid; the wall must still be posted by that account.
        const author = await admin.auth().getUser(source.uid).catch((error: unknown) => {
          if (typeof error === "object" && error !== null && "code" in error && error.code === "auth/user-not-found") return null;
          throw error;
        });
        if (!author || author.disabled || !author.email || author.email !== wall.data().email) {
          throw new PermanentOwnedAssetError("AI wall author no longer matches the generation owner");
        }
      } else {
        const history = (await tx.get(db.collection("aiGenerations").doc(source.generationId))).data();
        if (history) {
          const email = wall.data().email;
          const author = typeof email === "string" && email ? await admin.auth().getUserByEmail(email).catch((error: unknown) => {
            if (typeof error === "object" && error !== null && "code" in error && error.code === "auth/user-not-found") return null;
            throw error;
          }) : null;
          if (!author || history.userId !== author.uid) {
            throw new PermanentOwnedAssetError("AI generation history names another user than the wall author");
          }
        }
      }
    }
    await verifyStoredUploadRegistry(input.original, tx);
    await verifyStoredUploadRegistry(input.thumb, tx);
    const thumbRole = (asset: StoredUpload) => asset.sourceKind === "ai" ? isAiPreview(asset.path, asset.uploadId) :
      asset.path.split("/").pop()?.startsWith("thumb_");
    if (input.original.previewObjectId || !input.thumb.previewObjectId || thumbRole(input.original) ||
      !thumbRole(input.thumb) || input.original.object === input.thumb.object) {
      throw new Error("Legacy wall asset roles are invalid");
    }
    tx.create(ref, {...binding, incarnationNanos: wall.createTime.nanoseconds, status: "ready",
      provenance: source ?? {kind: "legacy"}});
    tx.update(wall.ref, {wallpaper_url: "", wallpaper_thumb: ownedThumbnailUrl(input.thumb),
      wallpaper_path: "", wallpaper_sha: "", thumb_path: "", thumb_sha: "",
      originalProtected: true, originalObjectId: input.original.objectId, ...releasedDropMarkers(wall.data())});
  });
}
export async function signOriginalDelivery(wallId: string): Promise<{url: string; expiresAt: number; objectId: string}> {
  const {original} = await delivery(wallId);
  await verifyStoredUpload(original);
  const expiresAt = Date.now() + 120000;
  const url = new R2Storage().presignGet(original.object, new Date(expiresAt));
  return {url, expiresAt, objectId: original.objectId};
}
// Reads the Worker AI generation record at approval. The Studio function binds the same secret.
const studioSecret = defineSecret("STUDIO_SECRET");
// One conversion per instance: each holds and decodes full-size images, and 50 at once ran out of 512 MiB.
export const onOwnedWallWritten = onDocumentWritten({document: "walls/{wallId}", region: REGION, retry: true,
  secrets: [...r2Secrets, studioSecret], memory: "1GiB", concurrency: 1, timeoutSeconds: 120,
  maxInstances: 3}, async (event) => {
  const after = event.data?.after;
  const before = event.data?.before;
  if (after?.exists) {
    const data = after.data();
    const id = data?.id;
    if (validId(id)) {
      await bindOwnedWall(id);
      // Approval (admin, Studio, Drop release, old clients) is the moment an unprotected wall must be converted.
      // A protected wall returns here, so the redacting write that conversion makes does not loop.
      if (data?.review === true && data.originalProtected !== true) {
        await (await import("./ownedWallConversion.js")).convertApprovedWall(id);
      }
    }
  } else if (before?.exists && validId(before.data()?.id)) {
    await (await import("./wallLive.js")).tombstoneLiveAssets(before.data());
    const id: string = before.data()?.id;
    await cleanupDeletedOwnedWall({wallId: id, canonicalPath: before.ref.path,
      incarnation: before.createTime?.toMillis(), incarnationNanos: before.createTime?.nanoseconds});
  }
});

export async function cleanupDeletedOwnedWall(input: {wallId: string; canonicalPath: string;
  incarnation?: number; incarnationNanos?: number}): Promise<void> {
  if (!validId(input.wallId) || input.incarnation === undefined || input.incarnationNanos === undefined) return;
  const ref = db.collection("ownedAssets").doc(input.wallId);
  const previewObjectId = await db.runTransaction(async (tx) => {
    const manifest = (await tx.get(ref)).data();
    if (manifest?.canonicalPath !== input.canonicalPath || manifest.incarnation !== input.incarnation ||
      manifest.incarnationNanos !== input.incarnationNanos) return undefined;
    if (manifest.status !== "ready" && manifest.status !== "deleted") return undefined;
    const original = manifest.original;
    const thumb = manifest.thumb;
    if (!stored(original) || !stored(thumb) || !thumb.previewObjectId) return undefined;
    const archive = (await tx.get(db.collection("rejectedWalls").doc(input.canonicalPath.split("/").pop()!))).data();
    if (manifest.status === "ready" && archive?.kind === "live" && archive.id === input.wallId &&
      archive.sourceWallCreateTime instanceof admin.firestore.Timestamp &&
      archive.sourceWallCreateTime.toMillis() === input.incarnation &&
      archive.sourceWallCreateTime.nanoseconds === input.incarnationNanos &&
      original.uid === thumb.uid &&
      archive.originalProtected === true && archive.originalObjectId === original.objectId &&
      archive.wallpaper_url === "" && archive.wallpaper_path === "" && archive.wallpaper_sha === "" &&
      archive.thumb_path === "" && archive.thumb_sha === "" && archive.wallpaper_thumb === ownedThumbnailUrl(thumb)) {
      const email = typeof archive.email === "string" ? archive.email.trim() : "";
      const owner = archive.creatorUid !== undefined ? archive.creatorUid :
        email && !email.includes("/") ? await verifiedUidForEmail(email, tx) : null;
      if (owner === original.uid) return undefined;
    }
    const assets = [original, thumb];
    const sharedRows = await Promise.all(assets.map((asset) => Promise.all([
      tx.get(db.collection("ownedAssets").where("original.objectId", "==", asset.objectId)),
      tx.get(db.collection("ownedAssets").where("thumb.objectId", "==", asset.objectId)),
    ])));
    const refs = sharedRows.map((queries, index) => queries.flatMap((rows) => rows.docs).some((doc) => {
      const data = doc.data();
      return doc.id !== input.wallId && data.status === "ready" &&
        [(data.original as StoredUpload | undefined)?.objectId, (data.thumb as StoredUpload | undefined)?.objectId]
          .includes(assets[index].objectId);
    }));
    const registryRefs = assets.map((asset) => db.collection("r2ObjectRegistry").doc(asset.objectId));
    const registries = await Promise.all(registryRefs.map((registryRef) => tx.get(registryRef)));
    if (registries.some((snapshot, index) => {
      const asset = assets[index];
      const registry = snapshot.data();
      return !registry || !["active", "tombstoned"].includes(registry.status) ||
        registry.objectId !== asset.objectId || registry.object !== asset.object || registry.sha256 !== asset.sha256 ||
        registry.uid !== asset.uid || registry.repo !== asset.repo || registry.path !== asset.path ||
        registry.sha !== asset.sha || registry.bucket !== asset.bucket ||
        registry.sourceKind !== (asset.sourceKind ?? "github") || registry.uploadId !== (asset.uploadId ?? "imported") ||
        registry.previewObjectId !== asset.previewObjectId;
    })) return undefined;
    if (manifest.status === "ready") tx.update(ref, {status: "deleted"});
    for (let index = 0; index < assets.length; index++) {
      const registry = registries[index].data()!;
      if (!refs[index] && registry.status === "active") {
        tx.update(registryRefs[index], {status: "tombstoned",
          cleanupNotBeforeMs: Date.now() + 5 * 60_000, deletedAt: admin.firestore.FieldValue.serverTimestamp()});
      }
    }
    return !refs[1] ? thumb.previewObjectId : undefined;
  });
  if (previewObjectId) await new R2Storage().delete("preview", `previews/${previewObjectId}.img`);
}

const TOMBSTONE_SWEEP_CHUNK_SIZE = 10;

/** Reconciles tombstoned keys after the delete grace period, including a PUT that completed before a crash. */
export async function sweepR2Tombstones(nowMs = Date.now()): Promise<number> {
  if (!ownedAssetStorageEnabled()) return 0;
  const collection = db.collection("r2ObjectRegistry");
  const stateRef = db.collection("r2ObjectRegistryState").doc("tombstoneSweep");
  const state = (await stateRef.get()).data();
  const cursorId = typeof state?.cursorId === "string" ? state.cursorId : "";
  let query = collection.where("status", "==", "tombstoned")
    .orderBy(admin.firestore.FieldPath.documentId()).limit(100);
  if (cursorId) {
    const cursor = await collection.doc(cursorId).get();
    if (cursor.exists) query = query.startAfter(cursor);
  }
  const rows = await query.get();
  const client = new R2Storage();
  let cleaned = 0;
  for (let i = 0; i < rows.docs.length; i += TOMBSTONE_SWEEP_CHUNK_SIZE) {
    const chunk = rows.docs.slice(i, i + TOMBSTONE_SWEEP_CHUNK_SIZE);
    const results = await Promise.allSettled(chunk.map(async (row) => {
      const value = row.data();
      if (typeof value.cleanupNotBeforeMs === "number" && value.cleanupNotBeforeMs > nowMs) return false;
      const sourceKind = SOURCE_KINDS.includes(value.sourceKind) ? value.sourceKind as SourceKind :
        value.sourceKind === "github" ? undefined : null;
      if (sourceKind === null || typeof value.objectId !== "string" || !/^[a-f0-9]{64}$/.test(value.objectId) ||
        typeof value.uid !== "string" || !validId(value.uid) || typeof value.repo !== "string" ||
        typeof value.path !== "string" || typeof value.sha !== "string" || !/^[a-f0-9]{40}$/.test(value.sha) ||
        typeof value.sha256 !== "string" || !/^[a-f0-9]{64}$/.test(value.sha256) ||
        value.bucket !== r2Env("R2_PRIVATE_BUCKET") ||
        value.object !== `${objectPrefix(sourceKind)}/${value.objectId}` ||
        value.objectId !== r2ObjectId({uid: value.uid, repo: value.repo, path: value.path, sha: value.sha,
          ...(sourceKind ? {sourceKind} : {}),
          ...(typeof value.uploadId === "string" && value.uploadId !== "imported" ? {uploadId: value.uploadId} : {})}, value.sha256)) {
        console.warn("Skipping invalid R2 tombstone identity", {registryId: row.id});
        return false;
      }
      const preview = value.previewObjectId;
      if (preview !== undefined && (preview !== value.objectId || !previewId({repo: value.repo, path: value.path,
        sha: value.sha, ...(sourceKind ? {sourceKind} : {}),
        ...(typeof value.uploadId === "string" && value.uploadId !== "imported" ? {uploadId: value.uploadId} : {})}))) {
        console.warn("Skipping invalid R2 preview tombstone", {registryId: row.id});
        return false;
      }
      await client.delete("private", value.object);
      if (preview) await client.delete("preview", `previews/${preview}.img`);
      await db.runTransaction(async (tx) => {
        const current = await tx.get(row.ref);
        if (current.data()?.status === "tombstoned" && current.data()?.objectId === value.objectId) {
          tx.update(row.ref, {lastCleanupAt: admin.firestore.FieldValue.serverTimestamp()});
        }
      });
      return true;
    }));
    const firstFailure = results.findIndex((result) => result.status === "rejected");
    if (firstFailure >= 0) {
      if (firstFailure > 0) await stateRef.set({cursorId: chunk[firstFailure - 1].id}, {merge: true});
      throw (results[firstFailure] as PromiseRejectedResult).reason;
    }
    cleaned += results.filter((result) => result.status === "fulfilled" && result.value).length;
    await stateRef.set({cursorId: chunk[chunk.length - 1].id}, {merge: true});
  }
  if (rows.size < 100) await stateRef.set({cursorId: ""}, {merge: true});
  return cleaned;
}
export const onR2TombstoneCleanup = onSchedule(
  {schedule: "every 24 hours", region: REGION, secrets: r2Secrets, cpu: "gcf_gen1", timeoutSeconds: 180},
  async () => {
    await sweepR2Tombstones();
  });
