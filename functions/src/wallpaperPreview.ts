import {createHash} from "node:crypto";
import {logger} from "firebase-functions/v2";
import {onRequest} from "firebase-functions/v2/https";
import {CALLABLE_REGIONS, db} from "./common";
import {creatorPriceOf} from "./creatorWalls";
import {getOwnedWallDelivery, verifyStoredUploadObject, verifyStoredUploadRegistry} from "./ownedAssetDelivery";
import {R2Storage, r2Secrets} from "./r2Storage";
import {readyDesktopCompanion} from "./studio/desktop";
import {isWotdEligible} from "./wallEligibility";
import {webCatalogDeps} from "./webCatalog";

export type PreviewFormat = "jpeg" | "webp";
export const PREVIEW_WIDTH_PRESETS = [600, 1170, 1440, 2560] as const;
export type PreviewWidth = typeof PREVIEW_WIDTH_PRESETS[number];
export interface PreviewRenderOptions {
  format?: PreviewFormat;
  width?: PreviewWidth;
}

const PREVIEW_WEBP_QUALITY = 88;
const PREVIEW_WEBP_EFFORT = 4;

/** Snaps a requested width up to the smallest discrete preset so cache keys stay bounded without softening output. */
export function snapPreviewWidth(requested: number): PreviewWidth {
  for (const preset of PREVIEW_WIDTH_PRESETS) {
    if (requested <= preset) return preset;
  }
  return PREVIEW_WIDTH_PRESETS[PREVIEW_WIDTH_PRESETS.length - 1];
}

/** True when the HTTP Accept header allows image/webp with non-zero quality. */
export function acceptsWebp(acceptHeader: string | string[] | undefined): boolean {
  const raw = Array.isArray(acceptHeader) ? acceptHeader.join(",") : acceptHeader;
  if (!raw) return false;
  for (const part of raw.split(",")) {
    const [mediaType, ...params] = part.trim().toLowerCase().split(";").map((item) => item.trim());
    if (mediaType !== "image/webp") continue;
    const qParam = params.find((param) => param.startsWith("q="));
    if (!qParam) return true;
    const q = Number(qParam.slice(2));
    if (Number.isFinite(q) && q > 0) return true;
  }
  return false;
}

/** Weak-comparison ETag matcher per RFC 9110 §13.1.2 for conditional GET (If-None-Match). */
export function ifNoneMatchMatches(header: string | string[] | undefined, etag: string): boolean {
  const raw = Array.isArray(header) ? header.join(",") : header;
  if (!raw) return false;
  const trimmed = raw.trim();
  if (trimmed === "*") return true;
  const normalize = (tag: string) => tag.trim().replace(/^W\//i, "");
  const expected = normalize(etag);
  return trimmed.split(",").some((candidate) => normalize(candidate) === expected);
}

/** Strong ETag derived from the verified immutable cache identity (wall id, original SHA-256, variant, format, width). */
export const previewEtag = (cacheObject: string) => `"${createHash("sha256").update(cacheObject).digest("hex").slice(0, 32)}"`;

const formatExtension = (format: PreviewFormat) => format === "webp" ? "webp" : "jpg";
const formatContentType = (format: PreviewFormat) => format === "webp" ? "image/webp" : "image/jpeg";

/** A display derivative, never the original bytes or a signed original URL. */
export async function renderWallpaperPreview(bytes: Buffer, options: PreviewRenderOptions = {}): Promise<Buffer> {
  const {default: sharp} = await import("sharp");
  const format = options.format ?? "jpeg";
  const maxWidth = options.width ?? 2560;
  const pipeline = sharp(bytes, {limitInputPixels: 100000000, animated: false})
    .rotate().resize({width: maxWidth, height: 2560, fit: "inside", withoutEnlargement: true});
  return format === "webp" ?
    pipeline.webp({quality: PREVIEW_WEBP_QUALITY, effort: PREVIEW_WEBP_EFFORT}).toBuffer() :
    pipeline.jpeg({quality: 90, mozjpeg: true}).toBuffer();
}

/** The web renditions of a desktop companion. The 2560 px originals stay in the app. */
export const DESKTOP_WEB_SIZES = {"desktop": {width: 1920, height: 1200}, "desktop-16x9": {width: 1920, height: 1080}} as const;
export type PreviewVariant = "phone" | keyof typeof DESKTOP_WEB_SIZES;

export async function renderDesktopWebRendition(bytes: Buffer, variant: keyof typeof DESKTOP_WEB_SIZES,
  format: PreviewFormat = "jpeg"): Promise<Buffer> {
  const {default: sharp} = await import("sharp");
  const {width, height} = DESKTOP_WEB_SIZES[variant];
  const pipeline = sharp(bytes, {limitInputPixels: 100000000, animated: false})
    .resize({width, height, fit: "inside", withoutEnlargement: true});
  return format === "webp" ?
    pipeline.webp({quality: PREVIEW_WEBP_QUALITY, effort: PREVIEW_WEBP_EFFORT}).toBuffer() :
    pipeline.jpeg({quality: 85, mozjpeg: true}).toBuffer();
}

const digest = (bytes: Buffer) => createHash("sha256").update(bytes).digest("hex");

/** Where a wall's rendered preview is kept: beside the originals, private, one per wall, original digest, width and format. */
export const previewCacheObject = (id: string, originalSha256: string, options: PreviewRenderOptions = {}) => {
  const format = options.format ?? "jpeg";
  const ext = formatExtension(format);
  const widthSuffix = options.width && options.width !== 2560 ? `-w${options.width}` : "";
  return `display-previews/${id}/${originalSha256}${widthSuffix}.${ext}`;
};

const desktopPreviewCacheObject = (id: string, variant: keyof typeof DESKTOP_WEB_SIZES, sourceSha256: string,
  format: PreviewFormat = "jpeg") => `display-previews/${id}/${variant}-${sourceSha256}.${formatExtension(format)}`;

/** The stored preview from a single R2 GET, or null when missing or its bytes do not match its stored digest metadata. */
async function storedPreview(storage: R2Storage, object: string): Promise<Buffer | null> {
  const result = await storage.getWithMeta("private", object).catch(() => null);
  if (!result || result.sha256 !== digest(result.bytes)) return null;
  return result.bytes;
}

type PreviewResolution =
  | {notModified: true; etag: string; contentType: string}
  | {notModified: false; bytes: Buffer; etag: string; contentType: string};

/** Throws unless the wall is approved, free and unreserved now, and the caller knows its current thumbnail. */
function requirePreviewable(wall: FirebaseFirestore.DocumentData, thumbnail: string): void {
  if (wall.review !== true || wall.wallpaper_thumb !== thumbnail || wall.is_streak_exclusive === true ||
      wall.dropReserved === true || wall.dropWeek || creatorPriceOf(wall) > 0) {
    throw new Error("Preview unavailable");
  }
}

async function resolveWallpaperPreview(
  id: string,
  thumbnail: string,
  variant: PreviewVariant = "phone",
  version = "",
  options: PreviewRenderOptions = {},
  ifNoneMatch?: string | string[],
): Promise<PreviewResolution> {
  if (!/^[A-Za-z0-9_-]{1,200}$/.test(id) || !thumbnail || thumbnail.length > 2048) {
    throw new Error("Invalid preview identity");
  }
  const format = options.format ?? "jpeg";
  if (variant !== "phone") {
    const rows = await db.collection("walls").where("id", "==", id).limit(2).get();
    if (rows.size !== 1) throw new Error("Preview unavailable");
    const wall = rows.docs[0].data();
    requirePreviewable(wall, thumbnail);
    return resolveDesktopWebRendition(id, wall, variant, version, format, ifNoneMatch);
  }
  const {wall, original, thumb} = await getOwnedWallDelivery(id);
  requirePreviewable(wall, thumbnail);
  if (original.previewObjectId || !thumb.previewObjectId || original.objectId === thumb.objectId) {
    throw new Error("Invalid preview source");
  }
  const cacheObject = previewCacheObject(id, original.sha256, options);
  const etag = previewEtag(cacheObject);
  const contentType = formatContentType(format);
  const notModified = ifNoneMatchMatches(ifNoneMatch, etag);
  const storage = new R2Storage();
  // The stored preview is read while the original is verified. A failed check rejects here, so its bytes are dropped.
  const [cached] = await Promise.all([
    notModified ? null : storedPreview(storage, cacheObject),
    verifyStoredUploadRegistry(original),
    verifyStoredUploadObject(original),
  ]);
  if (notModified) return {notModified, etag, contentType};
  if (cached) return {notModified, bytes: cached, etag, contentType};
  const bytes = await storage.get("private", original.object);
  if (digest(bytes) !== original.sha256) {
    throw new Error("Preview source mismatch");
  }
  const preview = await renderWallpaperPreview(bytes, options);
  try {
    await storage.put("private", cacheObject, preview, {sha256: digest(preview)}, contentType);
  } catch (error) {
    logger.warn("wallpaperPreview: could not store the rendered preview", {id, error: String(error)});
  }
  return {notModified: false, bytes: preview, etag, contentType};
}

export async function loadWallpaperPreview(id: string, thumbnail: string, variant: PreviewVariant = "phone",
  version = "", options: PreviewRenderOptions = {}): Promise<Buffer> {
  const result = await resolveWallpaperPreview(id, thumbnail, variant, version, options);
  if (result.notModified) throw new Error("Preview unavailable");
  return result.bytes;
}

/**
 * Desktop renditions are for the web only, so they follow the web gate: a premium-collection wall gets none, and a
 * failed Remote Config read refuses every request.
 */
async function resolveDesktopWebRendition(id: string, wall: FirebaseFirestore.DocumentData,
  variant: keyof typeof DESKTOP_WEB_SIZES, version: string, format: PreviewFormat = "jpeg",
  ifNoneMatch?: string | string[]): Promise<PreviewResolution> {
  if (!isWotdEligible(wall, await webCatalogDeps.premium())) throw new Error("Preview unavailable");
  const {original, wide, variant: published} = await readyDesktopCompanion(id, wall);
  if (published.v !== version) throw new Error("Preview unavailable");
  const source = variant === "desktop" ? original : wide;
  const storage = new R2Storage();
  const sourceHead = await storage.head("private", source.object);
  if (!sourceHead || sourceHead.sha256 !== source.sha256) throw new Error("Preview source mismatch");
  const cacheObject = desktopPreviewCacheObject(id, variant, source.sha256, format);
  const etag = previewEtag(cacheObject);
  const contentType = formatContentType(format);
  if (ifNoneMatchMatches(ifNoneMatch, etag)) {
    return {notModified: true, etag, contentType};
  }
  const cached = await storedPreview(storage, cacheObject);
  if (cached) return {notModified: false, bytes: cached, etag, contentType};
  const bytes = await storage.get("private", source.object);
  if (digest(bytes) !== source.sha256) throw new Error("Preview source mismatch");
  const rendition = await renderDesktopWebRendition(bytes, variant, format);
  try {
    await storage.put("private", cacheObject, rendition, {sha256: digest(rendition)}, contentType);
  } catch (error) {
    logger.warn("wallpaperPreview: could not store the desktop rendition", {id, error: String(error)});
  }
  return {notModified: false, bytes: rendition, etag, contentType};
}

export const wallpaperPreview = onRequest({region: CALLABLE_REGIONS, secrets: r2Secrets,
  memory: "1GiB", cpu: 1, concurrency: 8, maxInstances: 10, timeoutSeconds: 60}, async (req, res) => {
  res.set("Cache-Control", "no-store");
  if (req.method !== "GET") {
    res.set("Allow", "GET").status(405).send("Method not allowed");
    return;
  }
  const {id, thumb, variant = "phone", v = "", fmt, w} = req.query;
  const fmtValid = fmt === undefined || (typeof fmt === "string" && (fmt === "jpeg" || fmt === "webp"));
  const parsedWidth = typeof w === "string" && /^\d{1,5}$/.test(w) ? Number(w) : NaN;
  const widthValid = w === undefined || (variant === "phone" && Number.isSafeInteger(parsedWidth) && parsedWidth >= 1);
  if (typeof id !== "string" || typeof thumb !== "string" || typeof variant !== "string" || typeof v !== "string" ||
      !fmtValid || !widthValid ||
      !["phone", ...Object.keys(DESKTOP_WEB_SIZES)].includes(variant) ||
      (variant === "phone" ? v !== "" : !/^[a-f0-9]{16}$/.test(v)) ||
      Object.keys(req.query).some((key) => !["id", "thumb", "variant", "v", "fmt", "w"].includes(key))) {
    res.status(400).send("Invalid preview request");
    return;
  }
  const format: PreviewFormat = fmt === "webp" ? "webp" : fmt === "jpeg" ? "jpeg" :
    (acceptsWebp(req.headers?.accept) ? "webp" : "jpeg");
  const width = w !== undefined ? snapPreviewWidth(parsedWidth) : undefined;
  try {
    const result = await resolveWallpaperPreview(id, thumb, variant as PreviewVariant, v, {format, width},
      req.headers?.["if-none-match"]);
    // Allow short private reuse so repeat opens render instantly without burning a us-central1 RTT, while keeping
    // ETag/304 conditional revalidation intact and still refusing withdrawn/priced walls with 404 no-store.
    res.set("Cache-Control", "private, max-age=300, stale-while-revalidate=86400")
      .set("ETag", result.etag)
      .set("Vary", "Accept");
    if (result.notModified) {
      res.status(304).send();
      return;
    }
    res.type(result.contentType).send(result.bytes);
  } catch {
    // The app keeps its thumbnail when a wall is missing, withheld, or storage is unavailable.
    res.set("Cache-Control", "no-store").status(404).send("Preview unavailable");
  }
});
