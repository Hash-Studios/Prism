import * as admin from "firebase-admin";
import {createHash, randomUUID} from "node:crypto";
import {logger} from "firebase-functions/v2";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {isAdminCaller} from "./adminConfig";
import {ADMIN_CALLABLE, CALLABLE_REGIONS, db, readDailyCount, str, utcDateString} from "./common";
import {base64DecodedBytes, isAllowedImageContent, isValidBase64, reserveUploadSlot} from "./githubContent";
import {notificationCopyPayload} from "./notificationCatalog";
import {isLoggedOut, sendToUser} from "./notificationHelper";
import {R2Storage, r2Env, r2Secrets} from "./r2Storage";
import {textWords} from "./textSafety";
import {dominantPaletteColors} from "./wallColors";
import {openAccount, signedIn} from "./wallEditingCommon";
import {boundedDisplayText, boundedText, exactKeys, operationId, wallDocumentId} from "./wallMetadataValidation";

/**
 * Home screen setups, for Android and iOS (docs/features/setups.md). A setup is one doc in `homeSetups`: the
 * screenshots, the parts that make the look, and its review state. Only these callables write it. The older `setups`
 * collection belongs to old app builds and is not read here.
 */
export const HOME_SETUPS = "homeSetups";
export const SAVED_SETUPS = "savedSetups";
export const SETUP_SAVE_RATE_DAILY = "homeSetupSaveRateDaily";

export const SETUP_PLATFORMS = ["ios", "android"] as const;
export const SETUP_STYLES = ["minimal", "dark", "soft", "colourful", "textOnly", "widgets"] as const;

export const MAX_SETUP_STYLES = 2;
export const MAX_SETUP_WIDGETS = 6;
export const MAX_SETUP_NAME = 40;
export const MAX_SETUP_NOTE = 200;
export const MAX_SETUP_PART = 40;
export const MAX_WAITING_SETUPS = 5;
export const MAX_SAVE_CHANGES_PER_DAY = 200;
/** One screenshot. The app sends about 0.5 MB. Two of these stay under the callable request limit. */
export const MAX_SETUP_IMAGE_BYTES = 8 * 1024 * 1024;
export const SETUP_MIN_WIDTH = 700;
/** Height over width. Wider than this is a tablet or a landscape image, narrower is a scrolling screenshot. */
export const SETUP_ASPECT = {min: 1.6, max: 2.6} as const;
export const SETUP_FULL_WIDTH = 1080;
export const SETUP_THUMB_WIDTH = 540;
/** Longer than a submit can run, so an older `uploading` setup is a crashed one. */
export const SETUP_UPLOAD_LEASE_MS = 10 * 60 * 1000;

export type SetupPlatform = typeof SETUP_PLATFORMS[number];
export type SetupState = "uploading" | "pending" | "approved" | "rejected";
type SetupImage = {object: string; url: string; width: number; height: number};
type SetupScreen = {full: SetupImage; thumb: SetupImage};
type SetupPart = {name: string; builtIn: boolean};
type SetupWallpaper =
  | {kind: "prism"; wallId: string; title: string; by: string; thumb: string}
  | {kind: "other"; label: string};
interface SetupInput {
  setupId: string;
  platform: SetupPlatform;
  name: string;
  note: string;
  styles: string[];
  wallpaper: {kind: "prism"; wallId: string} | {kind: "other"; label: string};
  launcher: string;
  icons: SetupPart | null;
  widgets: SetupPart[];
  home: Buffer | null;
  lock: Buffer | null | undefined;
}

const now = () => admin.firestore.FieldValue.serverTimestamp();
const bad = (message: string) => new HttpsError("invalid-argument", message);
const setupRef = (id: string) => db.collection(HOME_SETUPS).doc(id);
const savedRef = (uid: string, id: string) => db.collection("usersv2").doc(uid).collection(SAVED_SETUPS).doc(id);

/** `Arcticons Black` to `arcticons-black`. The app builds the same key for a filter. */
export const partSlug = (name: string): string => textWords(name).join("-");

function parsePart(raw: unknown): SetupPart {
  const input = exactKeys(raw, ["name", "builtIn"]);
  const name = boundedText(input.name, MAX_SETUP_PART);
  if (!partSlug(name) || typeof input.builtIn !== "boolean") throw bad("setup-part-invalid");
  return {name, builtIn: input.builtIn};
}

function parseImage(raw: unknown): Buffer {
  if (typeof raw !== "string" || raw === "" || !isValidBase64(raw)) throw bad("setup-image-invalid");
  if (base64DecodedBytes(raw) > MAX_SETUP_IMAGE_BYTES) throw bad("setup-image-too-large");
  if (!isAllowedImageContent(raw)) throw bad("setup-image-invalid");
  return Buffer.from(raw, "base64");
}

function parseWallpaper(raw: unknown): SetupInput["wallpaper"] {
  const kind = (raw as {kind?: unknown} | null)?.kind;
  if (kind === "prism") return {kind, wallId: operationId(exactKeys(raw, ["kind", "wallId"]).wallId)};
  if (kind === "other") return {kind, label: boundedText(exactKeys(raw, ["kind", "label"]).label, 60)};
  throw bad("setup-wallpaper-invalid");
}

/** `setupId` fixes the caller's own rejected setup. Then a missing screenshot keeps the stored one. */
export function parseSubmitInput(raw: unknown): SetupInput {
  const input = exactKeys(raw, ["setupId", "platform", "name", "note", "styles", "wallpaper", "launcher", "icons",
    "widgets", "homeBase64", "lockBase64"], ["platform", "name", "styles", "wallpaper", "widgets"]);
  const platform = input.platform as SetupPlatform;
  if (!SETUP_PLATFORMS.includes(platform)) throw bad("setup-platform-invalid");
  const name = boundedText(input.name, MAX_SETUP_NAME);
  if (textWords(name).length === 0) throw bad("setup-name-required");
  const styles = input.styles;
  if (!Array.isArray(styles) || styles.length === 0 || new Set(styles).size !== styles.length ||
    styles.length > MAX_SETUP_STYLES || styles.some((style) => !SETUP_STYLES.includes(style))) {
    throw bad("setup-styles-invalid");
  }
  if (!Array.isArray(input.widgets) || input.widgets.length > MAX_SETUP_WIDGETS) throw bad("setup-part-invalid");
  const launcher = input.launcher === undefined ? "" : boundedText(input.launcher, MAX_SETUP_PART);
  // An iPhone has one launcher, so a name there is a mistake or a spoofed request.
  if (launcher && (platform === "ios" || !partSlug(launcher))) throw bad("setup-part-invalid");
  const setupId = input.setupId === undefined ? "" : wallDocumentId(input.setupId);
  if (input.homeBase64 === undefined && !setupId) throw bad("setup-image-required");
  return {
    setupId, platform, name, styles: styles as string[], launcher,
    note: input.note === undefined ? "" : boundedText(input.note, MAX_SETUP_NOTE),
    wallpaper: parseWallpaper(input.wallpaper),
    icons: input.icons === undefined || input.icons === null ? null : parsePart(input.icons),
    widgets: input.widgets.map(parsePart),
    home: input.homeBase64 === undefined ? null : parseImage(input.homeBase64),
    // Null removes a lock screen from a setup that is being fixed.
    lock: input.lockBase64 === undefined ? undefined : input.lockBase64 === null ? null : parseImage(input.lockBase64),
  };
}

/**
 * What a list can filter on. One array field serves every filter with one index, because Firestore allows one
 * `array-contains` per query. Each value is also stored for its own platform, so "Dark on iPhone" is one lookup.
 */
export function setupFacets(setup: {platform: string; styles: string[]; launcher: string; icons: SetupPart | null;
  widgets: SetupPart[]; colors: string[]; name: string; creatorName: string; wallpaper: SetupWallpaper}): string[] {
  const words = [setup.name, setup.creatorName, setup.launcher, setup.icons?.name ?? "",
    ...setup.widgets.map((widget) => widget.name)].flatMap(textWords);
  const values = [
    ...setup.styles.map((style) => `style:${style}`),
    ...setup.colors.map((color) => `color:${color}`),
    ...(setup.icons ? [`icons:${partSlug(setup.icons.name)}`] : []),
    ...[setup.launcher, ...setup.widgets.map((widget) => widget.name)].filter(Boolean).map((app) => `app:${partSlug(app)}`),
    ...(setup.wallpaper.kind === "prism" ? [`wall:${setup.wallpaper.wallId}`] : []),
    ...words.map((word) => `word:${word}`),
  ];
  const unique = [...new Set(values)];
  return [...unique, `platform:${setup.platform}`, ...unique.map((value) => `${setup.platform}/${value}`)];
}

async function renderScreen(bytes: Buffer): Promise<{full: Buffer; thumb: Buffer; fullSize: [number, number]; thumbSize: [number, number]}> {
  const {default: sharp} = await import("sharp");
  const meta = await sharp(bytes).metadata().catch(() => {
    throw bad("setup-image-invalid");
  });
  const turned = (meta.orientation ?? 1) >= 5;
  const width = (turned ? meta.height : meta.width) ?? 0;
  const height = (turned ? meta.width : meta.height) ?? 0;
  const ratio = width > 0 ? height / width : 0;
  if (ratio < SETUP_ASPECT.min || ratio > SETUP_ASPECT.max) throw bad("setup-image-not-phone");
  if (width < SETUP_MIN_WIDTH) throw bad("setup-image-too-small");
  try {
    // Re-encoding drops the metadata, which can hold a place and a device name.
    const render = (target: number, quality: number) => sharp(bytes).rotate()
      .resize({width: Math.min(target, width)}).jpeg({quality, mozjpeg: true}).toBuffer({resolveWithObject: true});
    const [full, thumb] = await Promise.all([render(SETUP_FULL_WIDTH, 86), render(SETUP_THUMB_WIDTH, 80)]);
    return {full: full.data, thumb: thumb.data, fullSize: [full.info.width, full.info.height],
      thumbSize: [thumb.info.width, thumb.info.height]};
  } catch {
    throw bad("setup-image-invalid");
  }
}

const sha256 = (value: string | Buffer) => createHash("sha256").update(value).digest("hex");
const SETUP_OBJECT = /^previews\/setup-[a-f0-9]{64}\.jpg$/;

/** The id is random and secret until approval, so nobody can guess the address of a screenshot in review. */
function storedImage(setupId: string, token: string, body: Buffer, [width, height]: [number, number]): SetupImage {
  const base = r2Env("R2_PREVIEW_BASE_URL");
  if (!base) throw new HttpsError("unavailable", "setup-store-failed");
  const object = `previews/setup-${sha256(`${setupId}\0${token}\0${sha256(body)}`)}.jpg`;
  return {object, url: `${base.replace(/\/$/, "")}/${object}`, width, height};
}

/** The preview objects a setup names, including those of an upload that did not finish. */
export function setupObjects(data: admin.firestore.DocumentData | undefined): string[] {
  const named = [data?.home?.full, data?.home?.thumb, data?.lock?.full, data?.lock?.thumb].map((image) => str(image?.object));
  const waiting = Array.isArray(data?.pendingObjects) ? data.pendingObjects.map(str) : [];
  return [...new Set([...named, ...waiting])].filter((object) => SETUP_OBJECT.test(object));
}

async function deleteObjects(objects: string[]): Promise<void> {
  if (objects.length === 0) return;
  const storage = new R2Storage();
  await Promise.all(objects.map((object) => storage.delete("preview", object)));
}

async function storeObjects(objects: Array<[string, Buffer]>): Promise<void> {
  const storage = new R2Storage();
  // Every PUT settles before a failure is thrown, so none can finish after the clean-up and leave a file nobody names.
  const results = await Promise.allSettled(objects.map(async ([object, body]) => {
    const digest = sha256(body);
    if (await storage.put("preview", object, body, {sha256: digest}, "image/jpeg")) return;
    const head = await storage.head("preview", object);
    if (head?.sha256 !== digest) throw new HttpsError("unavailable", "setup-store-failed");
  }));
  const failed = results.find((result) => result.status === "rejected");
  if (failed) throw failed.reason;
}

/**
 * Deletes screenshots that a fix replaced. The setup names them in `pendingObjects` until they are gone, so a failed
 * delete is tried again before approval, on withdrawal and on account deletion.
 */
async function deleteReplaced(ref: admin.firestore.DocumentReference): Promise<void> {
  const leftOf = (data: admin.firestore.DocumentData | undefined) => {
    // An upload in progress owns the list.
    if (!data || data.uploadToken || data.state === "uploading") return [];
    const shown = new Set(setupObjects({...data, pendingObjects: []}));
    return setupObjects({pendingObjects: data.pendingObjects}).filter((object) => !shown.has(object));
  };
  const objects = leftOf((await ref.get()).data());
  if (objects.length === 0) return;
  await deleteObjects(objects);
  await db.runTransaction(async (tx) => {
    const left = leftOf((await tx.get(ref)).data());
    if (left.length > 0 && left.every((object) => objects.includes(object))) {
      tx.update(ref, {pendingObjects: admin.firestore.FieldValue.delete()});
    }
  });
}

/** The wallpaper's name, artist and picture come from the public wall, never from the request. */
async function resolveWallpaper(input: SetupInput["wallpaper"]): Promise<SetupWallpaper> {
  if (input.kind === "other") return input;
  const wall = (await db.collection("walls").where("id", "==", input.wallId).where("review", "==", true).limit(1).get())
    .docs[0]?.data();
  if (!wall) throw new HttpsError("not-found", "setup-wallpaper-missing");
  return {kind: "prism", wallId: input.wallId, title: str(wall.title), by: str(wall.by), thumb: str(wall.wallpaper_thumb)};
}

const isStale = (data: admin.firestore.DocumentData, nowMs: number) => data.state === "uploading" &&
  !(data.leaseUntil instanceof admin.firestore.Timestamp && data.leaseUntil.toMillis() > nowMs);

/** Deletes the files first, so a failure leaves the doc and the next try finds them again. */
async function removeSetup(
  ref: admin.firestore.DocumentReference,
  expected?: (data: admin.firestore.DocumentData) => boolean,
): Promise<void> {
  for (;;) {
    const claimed = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const data = snap.data();
      if (!data || (expected && !expected(data))) return null;
      if (data.uploadToken) tx.update(ref, {uploadToken: admin.firestore.FieldValue.delete()});
      return {objects: setupObjects(data), hadToken: Boolean(data.uploadToken), updateTime: snap.updateTime};
    });
    if (!claimed) return;
    await deleteObjects(claimed.objects);
    const removed = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const data = snap.data();
      if (!data || (expected && !expected(data))) return true;
      const sameVersion = !claimed.hadToken && Boolean(claimed.updateTime && snap.updateTime?.isEqual(claimed.updateTime));
      const allDeleted = !data.uploadToken && setupObjects(data).every((object) => claimed.objects.includes(object));
      if (!sameVersion && !allDeleted) return false;
      tx.delete(ref);
      return true;
    });
    if (removed) return;
  }
}

export async function submitSetup(uid: string, raw: unknown, nowMs = Date.now()): Promise<{setupId: string; state: "pending"}> {
  const input = parseSubmitInput(raw);
  const ref = input.setupId ? setupRef(input.setupId) : db.collection(HOME_SETUPS).doc();
  if (input.setupId) {
    const current = (await ref.get()).data();
    if (!current || current.creatorUid !== uid) throw new HttpsError("not-found", "setup-missing");
    if (current.state !== "rejected") throw new HttpsError("failed-precondition", "setup-not-editable");
  }
  // Checked before the images are decoded, so a caller over the limit costs nothing.
  const waiting = (await db.collection(HOME_SETUPS).where("creatorUid", "==", uid)
    .where("state", "in", ["uploading", "pending"]).get()).docs;
  const stale = waiting.filter((doc) => isStale(doc.data(), nowMs));
  if (waiting.length - stale.length >= MAX_WAITING_SETUPS) throw new HttpsError("resource-exhausted", "setup-too-many-waiting");
  const wallpaper = await resolveWallpaper(input.wallpaper);
  await reserveUploadSlot(uid, false, nowMs);
  for (const doc of stale) await removeSetup(doc.ref, (data) => isStale(data, nowMs));

  const uploadToken = randomUUID();
  const [home, lock] = await Promise.all([input.home, input.lock].map((bytes) => bytes ? renderScreen(bytes) : null));
  const screenOf = (rendered: NonNullable<typeof home>): SetupScreen => ({
    full: storedImage(ref.id, uploadToken, rendered.full, rendered.fullSize),
    thumb: storedImage(ref.id, uploadToken, rendered.thumb, rendered.thumbSize)});
  const homeScreen = home && screenOf(home);
  const lockScreen = lock && screenOf(lock);
  const uploads: Array<[string, Buffer]> = [
    ...(home && homeScreen ? [[homeScreen.full.object, home.full], [homeScreen.thumb.object, home.thumb]] as Array<[string, Buffer]> : []),
    ...(lock && lockScreen ? [[lockScreen.full.object, lock.full], [lockScreen.thumb.object, lock.thumb]] as Array<[string, Buffer]> : []),
  ];
  const colors = home ? await dominantPaletteColors(home.thumb).catch(() => [] as string[]) : null;
  const uploadedObjects = uploads.map(([object]) => object);
  const lease = {leaseUntil: admin.firestore.Timestamp.fromMillis(nowMs + SETUP_UPLOAD_LEASE_MS),
    pendingObjects: uploadedObjects, uploadToken};
  const waitingQuery = db.collection(HOME_SETUPS).where("creatorUid", "==", uid)
    .where("state", "in", ["uploading", "pending"]);

  // The doc names every file before it is stored, so a crash or an account deletion can still find them.
  await db.runTransaction(async (tx) => {
    await openAccount(tx, uid);
    if (!input.setupId) {
      const liveWaiting = (await tx.get(waitingQuery)).docs.filter((doc) => !isStale(doc.data(), nowMs));
      if (liveWaiting.length >= MAX_WAITING_SETUPS) throw new HttpsError("resource-exhausted", "setup-too-many-waiting");
      tx.create(ref, {creatorUid: uid, state: "uploading", ...lease, createdAt: now(), updatedAt: now()});
      return;
    }
    const current = (await tx.get(ref)).data();
    if (current?.state !== "rejected" || current.creatorUid !== uid) throw new HttpsError("failed-precondition", "setup-not-editable");
    // An earlier fix that crashed left its files in this list. They stay named until this one replaces them.
    tx.update(ref, {...lease, pendingObjects: [...new Set([...setupObjects({pendingObjects: current.pendingObjects}),
      ...uploadedObjects])], updatedAt: now()});
  });

  try {
    await storeObjects(uploads);
    const profile = (await db.collection("profiles").doc(uid).get()).data();
    await db.runTransaction(async (tx) => {
      const user = await openAccount(tx, uid);
      const current = (await tx.get(ref)).data();
      if (!current || current.creatorUid !== uid || current.state !== (input.setupId ? "rejected" : "uploading") ||
        current.uploadToken !== uploadToken) {
        throw new HttpsError("aborted", "setup-withdrawn");
      }
      if (input.setupId) {
        const liveWaiting = (await tx.get(waitingQuery)).docs.filter((doc) => !isStale(doc.data(), nowMs));
        if (liveWaiting.length >= MAX_WAITING_SETUPS) throw new HttpsError("resource-exhausted", "setup-too-many-waiting");
      }
      const creatorName = str(profile?.name) || str(user.name);
      const setup = {
        platform: input.platform, name: input.name, note: input.note, styles: input.styles, wallpaper,
        launcher: input.launcher, icons: input.icons, widgets: input.widgets,
        home: homeScreen ?? current.home,
        lock: input.lock === undefined ? current.lock ?? null : lockScreen,
        colors: colors ?? (Array.isArray(current.colors) ? current.colors as string[] : []),
        creatorName, creatorPhoto: str(profile?.profilePhoto) || str(user.profilePhoto),
      };
      const kept = new Set(setupObjects(setup));
      const replaced = setupObjects(current).filter((object) => !kept.has(object));
      const saveCount = typeof current.saveCount === "number" ? current.saveCount : 0;
      tx.set(ref, {...setup, facets: setupFacets(setup), creatorUid: uid, state: "pending", saveCount,
        ...(replaced.length > 0 ? {pendingObjects: replaced} : {}),
        createdAt: current.createdAt ?? now(), submittedAt: now(), updatedAt: now()});
    });
  } catch (error) {
    await cleanFailedUpload(ref, input.setupId !== "", uploadedObjects, uploadToken).catch((err) =>
      logger.warn("homeSetups: could not clean a failed upload.", {id: ref.id, err}));
    throw error instanceof HttpsError ? error : new HttpsError("unavailable", "setup-store-failed");
  }
  await deleteReplaced(ref).catch((err) => logger.warn("homeSetups: old screenshots were kept.", {id: ref.id, err}));
  return {setupId: ref.id, state: "pending"};
}

/** A failed new setup goes away. A failed fix goes back to the rejected setup with its old screenshots. */
async function cleanFailedUpload(
  ref: admin.firestore.DocumentReference,
  fixing: boolean,
  uploadedObjects: string[],
  uploadToken: string,
): Promise<void> {
  const data = (await ref.get()).data();
  if (!data) {
    await deleteObjects(uploadedObjects);
    return;
  }
  if (!fixing) {
    await deleteObjects([...new Set([...setupObjects(data), ...uploadedObjects])]);
    await ref.delete();
    return;
  }
  const kept = new Set(setupObjects({...data, pendingObjects: []}));
  if (data.uploadToken !== uploadToken) {
    // A newer fix can name these files in `pendingObjects`, but it may have deleted them before they were stored.
    await deleteObjects(uploadedObjects.filter((object) => !kept.has(object)));
    return;
  }
  await deleteObjects([...new Set([...setupObjects(data), ...uploadedObjects])].filter((object) => !kept.has(object)));
  await db.runTransaction(async (tx) => {
    const current = (await tx.get(ref)).data();
    if (!current || current.uploadToken !== uploadToken) return;
    tx.update(ref, {pendingObjects: admin.firestore.FieldValue.delete(), leaseUntil: admin.firestore.FieldValue.delete(),
      uploadToken: admin.firestore.FieldValue.delete()});
  });
}

export const submitHomeSetup = onCall({region: CALLABLE_REGIONS, cors: true, secrets: r2Secrets, memory: "1GiB",
  timeoutSeconds: 120}, async (request: CallableRequest<unknown>) => submitSetup(signedIn(request), request.data));

/** The owner removes their setup in any state, with its files. People who saved it lose it from their list. */
export const withdrawHomeSetup = onCall({region: CALLABLE_REGIONS, cors: true, secrets: r2Secrets},
  async (request: CallableRequest<unknown>) => {
    const uid = signedIn(request);
    const ref = setupRef(wallDocumentId(exactKeys(request.data, ["setupId"]).setupId));
    const data = (await ref.get()).data();
    // Already gone means an earlier call finished.
    if (!data) return {ok: true};
    if (data.creatorUid !== uid) throw new HttpsError("permission-denied", "setup-not-owner");
    await removeSetup(ref);
    return {ok: true};
  });

/** Sets the caller's save to `saved`. A repeat is a no-op, so a retried call never counts twice. */
export async function setSetupSaved(uid: string, setupId: string, saved: boolean, nowMs = Date.now()):
  Promise<{saved: boolean; saveCount: number}> {
  const ref = setupRef(setupId);
  const mark = savedRef(uid, setupId);
  const day = utcDateString(new Date(nowMs));
  const rateRef = db.collection(SETUP_SAVE_RATE_DAILY).doc(`${uid}_${day}`);
  return db.runTransaction(async (tx) => {
    const [setup, existing, rate] = await Promise.all([tx.get(ref), tx.get(mark), tx.get(rateRef)]);
    await openAccount(tx, uid);
    const data = setup.data();
    // A setup that is gone can still be taken off the list.
    if (data?.state !== "approved") {
      if (saved) throw new HttpsError("not-found", "setup-missing");
      if (!existing.exists) return {saved: false, saveCount: 0};
      tx.delete(mark);
      // A held or rejected setup keeps its count for the next approval, so the count has to follow.
      if (!data) return {saved: false, saveCount: 0};
      const left = Math.max(0, (typeof data.saveCount === "number" ? data.saveCount : 0) - 1);
      tx.update(ref, {saveCount: left});
      return {saved: false, saveCount: left};
    }
    const count = typeof data.saveCount === "number" ? data.saveCount : 0;
    if (existing.exists === saved) return {saved, saveCount: count};
    const used = readDailyCount(rate, day);
    if (used >= MAX_SAVE_CHANGES_PER_DAY) throw new HttpsError("resource-exhausted", "daily-limit");
    const next = Math.max(0, count + (saved ? 1 : -1));
    if (saved) tx.create(mark, {setupId, savedAt: admin.firestore.Timestamp.fromMillis(nowMs)});
    else tx.delete(mark);
    tx.update(ref, {saveCount: next});
    tx.set(rateRef, {day, count: used + 1, uid});
    return {saved, saveCount: next};
  });
}

export const setHomeSetupSaved = onCall({region: CALLABLE_REGIONS, cors: true}, async (request: CallableRequest<unknown>) => {
  const uid = signedIn(request);
  const input = exactKeys(request.data, ["setupId", "saved"]);
  if (typeof input.saved !== "boolean") throw bad("Invalid fields.");
  return setSetupSaved(uid, wallDocumentId(input.setupId), input.saved);
});

function parseReviewInput(raw: unknown) {
  const input = exactKeys(raw, ["setupId", "decision", "reason"], ["setupId", "decision"]);
  const setupId = wallDocumentId(input.setupId);
  if (input.decision === "approve") return {setupId, approve: true as const};
  if (input.decision !== "reject") throw bad("Invalid decision.");
  const reason = boundedDisplayText(input.reason, 500);
  if (!reason) throw bad("A reason is required.");
  return {setupId, approve: false as const, reason};
}

async function notifyCreator(setup: admin.firestore.DocumentData, id: string, reason: string | null): Promise<void> {
  const uid = str(setup.creatorUid);
  const user = (await db.collection("usersv2").doc(uid).get()).data();
  const email = str(user?.email);
  const setupName = str(setup.name);
  await sendToUser({
    ...notificationCopyPayload(reason === null ? {kind: "setupApproved", setupName} : {kind: "setupRejected", setupName, reason}),
    data: {route: "my_setups", setup_id: id, notification_kind: reason === null ? "setup_approved" : "setup_rejected"},
    modifier: email,
    channelId: "posts",
    scoreKind: "post",
    collapseKey: `setup_${id}`,
  }, {uid, email, loggedOut: isLoggedOut(user), legacyToken: user?.fcmToken});
}

/** Approves or rejects a waiting setup. A reject also takes an approved setup down, for example after a report. */
export const reviewHomeSetup = onCall({...ADMIN_CALLABLE, region: CALLABLE_REGIONS, cors: true, secrets: r2Secrets},
  async (request: CallableRequest<unknown>) => {
    if (!request.auth?.uid || !(await isAdminCaller(request.auth))) {
      throw new HttpsError("permission-denied", "Only admins can review setups.");
    }
    const adminUid = request.auth.uid;
    const input = parseReviewInput(request.data);
    const ref = setupRef(input.setupId);
    const target: SetupState = input.approve ? "approved" : "rejected";
    // An approved setup is public, so it must not name a screenshot that was replaced and still exists.
    if (input.approve) await deleteReplaced(ref);
    const {setup, changed} = await db.runTransaction(async (tx) => {
      const setup = (await tx.get(ref)).data();
      if (setup?.state === target) return {setup, changed: false};
      if (!setup || !(setup.state === "pending" || setup.state === "approved" && !input.approve)) {
        throw new HttpsError("failed-precondition", "setup-not-pending");
      }
      if (input.approve && setup.pendingObjects) throw new HttpsError("aborted", "setup-changed");
      const decided = {state: target, decidedAt: now(), updatedAt: now(),
        decidedBy: admin.firestore.FieldValue.delete(), heldForReview: admin.firestore.FieldValue.delete()};
      tx.update(ref, input.approve ? {...decided, approvedAt: now(), reason: admin.firestore.FieldValue.delete()} :
        {...decided, reason: input.reason, approvedAt: admin.firestore.FieldValue.delete()});
      return {setup, changed: true};
    });
    if (changed) {
      logger.info("homeSetups: reviewed.", {id: ref.id, state: target, adminUid});
      await notifyCreator(setup, ref.id, input.approve ? null : input.reason).catch((err) =>
        logger.warn("homeSetups: creator notification failed.", {id: ref.id, err}));
    }
    return {state: target};
  });

/** Takes an approved setup back to review after reports. Returns true when this call held it. */
export async function holdSetup(setupId: string): Promise<boolean> {
  const ref = setupRef(setupId);
  return db.runTransaction(async (tx) => {
    if ((await tx.get(ref)).data()?.state !== "approved") return false;
    tx.update(ref, {state: "pending", heldForReview: true, approvedAt: admin.firestore.FieldValue.delete(), updatedAt: now()});
    return true;
  });
}

/** The creator's new name and photo on their setups. Returns the count of docs written. */
export async function syncSetupAuthor(uid: string, owner: {by: string; userPhoto: string}): Promise<number> {
  const docs = (await db.collection(HOME_SETUPS).where("creatorUid", "==", uid).get()).docs;
  let written = 0;
  for (const {ref} of docs) {
    // Read again with the write, so a fix that lands in between keeps the facets of its own parts.
    const changed = await db.runTransaction(async (tx) => {
      const data = (await tx.get(ref)).data();
      if (!data || data.state === "uploading") return false;
      const creatorName = owner.by || str(data.creatorName);
      const creatorPhoto = owner.userPhoto || str(data.creatorPhoto);
      if (creatorName === data.creatorName && creatorPhoto === data.creatorPhoto) return false;
      tx.update(ref, {creatorName, creatorPhoto,
        facets: setupFacets({...data, creatorName} as Parameters<typeof setupFacets>[0])});
      return true;
    });
    if (changed) written++;
  }
  return written;
}

/** A deleted account keeps no setup: a screenshot of a home screen is personal, unlike an uploaded wallpaper. */
export async function removeHomeSetupsForAccount(uid: string): Promise<void> {
  // Runs after the deletion barrier closes, so no new submit can commit for this account.
  for (const doc of (await db.collection(HOME_SETUPS).where("creatorUid", "==", uid).get()).docs) {
    const data = (await doc.ref.get()).data();
    if (!data) continue;
    await deleteObjects(setupObjects(data));
    await doc.ref.delete();
  }
  const saved = await db.collection("usersv2").doc(uid).collection(SAVED_SETUPS).get();
  for (const mark of saved.docs) {
    await db.runTransaction(async (tx) => {
      const [setup, existing] = await Promise.all([tx.get(setupRef(mark.id)), tx.get(mark.ref)]);
      if (!existing.exists) return;
      const count = setup.data()?.saveCount;
      if (typeof count === "number") tx.update(setup.ref, {saveCount: Math.max(0, count - 1)});
      tx.delete(mark.ref);
    });
  }
}
