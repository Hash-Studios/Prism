import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {accountUid} from "./callerAccount";
import {ADMIN_CALLABLE, db, int, str, US_REGION} from "./common";
import {isAdminCaller} from "./adminConfig";
import {isValidRequestId} from "./coinsCallables";
import {weekBounds, weekKey} from "./economy";
import {notificationCopyPayload} from "./notificationCatalog";
import {sendNotification, type NotificationPayload} from "./notificationHelper";
import {R2Storage, r2Env, r2Secrets} from "./r2Storage";
import {isStreakAlive, localDateKeyFromUtc, resolveTimezoneOffset, storedTimezoneOffset} from "./streak";

/*
 * Prism Place: one shared pixel canvas a week. Firestore shape:
 *   placeCanvases/{weekKey}                   meta: status open | frozen, startsAt, endsAt, and after the freeze the
 *                                             final pixels, the wall urls and the credit counts. Anyone may read.
 *   placeCanvases/{weekKey}/chunks/{0..14}    one band of 13 rows: `base` (1,170 palette letters) and `d`, the
 *                                             pixels placed since the last compaction, keyed by offset. Anyone may read.
 *   placeCanvases/{weekKey}/owners/{0..14}    `o`: offset -> uid of the last placer. Server only.
 *   placeCanvases/{weekKey}/snapshots/{hour}_{chunk}  hourly copy of a compacted chunk and its owners. Server only.
 *   placeUsers/{weekKey}_{uid}                one placer's cooldown and last request. The owner may read it.
 *   placeBans/{uid}                           an admin-written ban from Place. Server only.
 * A placement writes `d.{offset}` and `o.{offset}` without reading the chunk, so placements never contend on the band
 * they draw in. Only the placer's own doc is read and written, which keeps the cooldown exact under retries.
 */

export const PLACE_WIDTH = 90;
export const PLACE_HEIGHT = 195;
export const PLACE_BAND_ROWS = 13;
export const PLACE_CHUNKS = PLACE_HEIGHT / PLACE_BAND_ROWS;
export const PLACE_CHUNK_PIXELS = PLACE_WIDTH * PLACE_BAND_ROWS;
/** The final wall is the canvas at 16x, nearest neighbour: 1440 x 3120, a 19.5:9 QHD+ phone screen. */
export const PLACE_WALL_SCALE = 16;
export const PLACE_THUMB_SCALE = 4;
/** 24 colours, stored as the letters `a` to `x`. Index 0 is the blank canvas. Mirrored in place_canvas.dart. */
export const PLACE_PALETTE = [
  "#FFFFFF", "#D4D7DD", "#8A8F98", "#3F434A", "#111214", "#6B3E2E", "#B9773E", "#FFD8B1",
  "#E5243B", "#FF6B6B", "#FF8A00", "#FFC93C", "#FFF3A3", "#9BE15D", "#2DB34A", "#0B6E4F",
  "#2EC4B6", "#7FDBFF", "#1E88E5", "#243B8F", "#7B61FF", "#B04BD6", "#FF6FB5", "#FFB3D9",
] as const;
export const PLACE_BASE_COOLDOWN_MS = 180_000;
export const PLACE_MIN_ACCOUNT_AGE_MS = 24 * 60 * 60 * 1000;
export const PLACE_ROLLBACK_MAX_HOURS = 48;
const PLACE_PUSH_GAP_MS = 6 * 24 * 60 * 60 * 1000;
const HOUR_MS = 3_600_000;
const FLAG_CACHE_MS = 60_000;
const BLANK = "a";
const WEEK_KEY = /^\d{4}-W\d{2}$/;

const CANVASES = "placeCanvases";
const USERS = "placeUsers";
const BANS = "placeBans";

export type PlaceRefusal =
  | "place_disabled" | "place_guest" | "place_too_new" | "place_banned" | "place_closed" | "place_cooldown";
export type PlaceResponse =
  | {ok: true; nextAtMs: number; cooldownMs: number; x: number; y: number; colour: number; duplicate: boolean}
  | {ok: false; reason: PlaceRefusal; nextAtMs?: number};

/**
 * The wait after a placement. Coins, Pro, purchases and ads never shorten it: a pixel cannot be bought. Only the daily
 * streak does, by 15 s at 7 days and by 30 s at 30 days, so a 30 day streak places at most 1.2 times as often.
 */
export function placeCooldownMs(streakDays: number): number {
  if (streakDays >= 30) return PLACE_BASE_COOLDOWN_MS - 30_000;
  if (streakDays >= 7) return PLACE_BASE_COOLDOWN_MS - 15_000;
  return PLACE_BASE_COOLDOWN_MS;
}

export const colourLetter = (index: number): string => String.fromCharCode(97 + index);
const isLetter = (value: unknown): value is string =>
  typeof value === "string" && value.length === 1 && value >= "a" && value <= colourLetter(PLACE_PALETTE.length - 1);
export const letterIndex = (letter: string): number => isLetter(letter) ? letter.charCodeAt(0) - 97 : 0;

export function pixelSlot(x: number, y: number): {chunk: number; offset: number} {
  return {chunk: Math.floor(y / PLACE_BAND_ROWS), offset: (y % PLACE_BAND_ROWS) * PLACE_WIDTH + x};
}

/** `base` with the overlay `d` applied. A short or missing base is blank. */
export function compactChunk(base: unknown, overlay: unknown): string {
  const raw = typeof base === "string" ? base : "";
  const pixels = Array.from({length: PLACE_CHUNK_PIXELS}, (_, i) => isLetter(raw[i]) ? raw[i] : BLANK);
  if (overlay && typeof overlay === "object") {
    for (const [key, value] of Object.entries(overlay as Record<string, unknown>)) {
      const offset = Number(key);
      if (Number.isInteger(offset) && offset >= 0 && offset < PLACE_CHUNK_PIXELS && isLetter(value)) pixels[offset] = value;
    }
  }
  return pixels.join("");
}

export function hourKey(ms: number): string {
  return new Date(ms).toISOString().slice(0, 13).replace(/[-T]/g, "");
}

function intIn(value: unknown, min: number, max: number, name: string): number {
  if (typeof value !== "number" || !Number.isInteger(value) || value < min || value > max) {
    throw new HttpsError("invalid-argument", `${name} is invalid.`);
  }
  return value;
}

function weekKeyArg(value: unknown): string {
  if (typeof value !== "string" || !WEEK_KEY.test(value)) throw new HttpsError("invalid-argument", "weekKey is invalid.");
  return value;
}

const canvasRef = (key: string) => db.collection(CANVASES).doc(key);
const chunkRef = (key: string, chunk: number) => canvasRef(key).collection("chunks").doc(String(chunk));
const ownersRef = (key: string, chunk: number) => canvasRef(key).collection("owners").doc(String(chunk));
const snapshotRef = (key: string, hour: string, chunk: number) =>
  canvasRef(key).collection("snapshots").doc(`${hour}_${chunk}`);

let flagCache: {at: number; key: string; value: Promise<boolean>} | undefined;

function remoteFlag(key: string): Promise<boolean> {
  if (flagCache && flagCache.key === key && Date.now() - flagCache.at <= FLAG_CACHE_MS) return flagCache.value;
  const value = admin.remoteConfig().getTemplate().then((template) => {
    const raw = (template.parameters?.[key]?.defaultValue as {value?: string} | undefined)?.value;
    return ["true", "1"].includes(str(raw).toLowerCase());
  }, (err: unknown) => {
    logger.warn("place: could not read a Remote Config flag; treating it as off.", {key, err});
    return false;
  });
  flagCache = {at: Date.now(), key, value};
  return value;
}

/** Overridable in tests. */
export const placeIo = {
  /** Remote Config `prism_place_enabled`. Missing or unreadable means off. */
  enabled: (): Promise<boolean> => remoteFlag("prism_place_enabled"),
  /** Remote Config `prism_place_push_enabled`. Missing or unreadable means off. */
  pushEnabled: (): Promise<boolean> => remoteFlag("prism_place_push_enabled"),
  async account(uid: string): Promise<{createdMs: number; member: boolean}> {
    const user = await admin.auth().getUser(uid);
    return {
      createdMs: Date.parse(user.metadata.creationTime),
      member: user.emailVerified === true && !user.disabled &&
        user.providerData.some((provider) => !!provider.providerId && provider.providerId !== "anonymous"),
    };
  },
  /** Stores a public image and returns its url. */
  async upload(object: string, bytes: Buffer): Promise<string> {
    const base = r2Env("R2_PREVIEW_BASE_URL")?.replace(/\/$/, "");
    if (!base) throw new Error("place: R2_PREVIEW_BASE_URL is not set.");
    await new R2Storage().put("preview", object, bytes, {}, "image/png");
    return `${base}/${object}`;
  },
  notify: (payload: NotificationPayload): Promise<boolean> => sendNotification(payload),
};

function signedInUid(request: CallableRequest<unknown>): string {
  const uid = accountUid(request.auth)?.trim() ?? "";
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to use Prism Place.");
  return uid;
}

function field(data: unknown, name: string): unknown {
  return data && typeof data === "object" ? (data as Record<string, unknown>)[name] : undefined;
}

/** How many of a placer's latest request ids are remembered, so a delayed retry of an older request is still a duplicate. */
const PLACE_RECENT_REQUESTS = 20;

interface PlaceRequestEntry {id: string; x: number; y: number; colour: number; nextAtMs: number; cooldownMs: number}

function recentRequests(me: admin.firestore.DocumentData | undefined): PlaceRequestEntry[] {
  const list: unknown = me?.recent;
  return Array.isArray(list) ? list.filter((e): e is PlaceRequestEntry => !!e && typeof e.id === "string") : [];
}

const isOpenAt = (canvas: admin.firestore.DocumentData | undefined, nowMs: number): boolean =>
  canvas?.status === "open" && int(canvas.startsAt, 0) <= nowMs && nowMs < int(canvas.endsAt, 0);

function isAbortedError(err: unknown): boolean {
  const code = (err as {code?: unknown} | null)?.code;
  return code === 10 || code === "aborted" || code === "ABORTED";
}

function replayResult(me: admin.firestore.DocumentData | undefined, requestId: string,
  x: number, y: number, colour: number, nowMs: number): PlaceResponse | null {
  const seen = recentRequests(me).find((entry) => entry.id === requestId);
  if (!seen) return null;
  if (seen.x !== x || seen.y !== y || seen.colour !== colour) {
    throw new HttpsError("already-exists", "requestId was used for another pixel.");
  }
  return {ok: true, nextAtMs: int(seen.nextAtMs, nowMs), cooldownMs: int(seen.cooldownMs, PLACE_BASE_COOLDOWN_MS),
    x, y, colour, duplicate: true};
}

/** The streak that counts for the cooldown: the stored count only while the streak is still alive today. */
function liveStreakDays(coinState: Record<string, unknown>, nowMs: number): number {
  const count = int(coinState.streakCount, 0);
  if (count <= 0) return 0;
  const offset = resolveTimezoneOffset(
    storedTimezoneOffset(coinState, "streakClaimTimezoneOffsetMinutes"),
    int(coinState.streakTimezoneOffsetMinutes, 330));
  const today = localDateKeyFromUtc(new Date(nowMs), offset);
  const freezes = Math.max(0, Math.min(2, int(coinState.streakFreezes, 0)));
  return isStreakAlive(str(coinState.lastDailyClaimDate), today, freezes) ? count : 0;
}

export async function placePixelFor(uid: string, data: unknown): Promise<PlaceResponse> {
  const x = intIn(field(data, "x"), 0, PLACE_WIDTH - 1, "x");
  const y = intIn(field(data, "y"), 0, PLACE_HEIGHT - 1, "y");
  const colour = intIn(field(data, "colour"), 0, PLACE_PALETTE.length - 1, "colour");
  const requestId = field(data, "requestId");
  if (!isValidRequestId(requestId)) throw new HttpsError("invalid-argument", "requestId is invalid.");
  const requestedWeek = field(data, "weekKey") === undefined ? undefined : weekKeyArg(field(data, "weekKey"));
  if (!(await placeIo.enabled())) return {ok: false, reason: "place_disabled"};

  const account = await placeIo.account(uid);
  if (!account.member) return {ok: false, reason: "place_guest"};
  if (!Number.isFinite(account.createdMs) || Date.now() - account.createdMs < PLACE_MIN_ACCOUNT_AGE_MS) {
    return {ok: false, reason: "place_too_new"};
  }

  const key = weekKey(Date.now());
  if (requestedWeek !== undefined && requestedWeek !== key) {
    // The client drew on another week's canvas: answer a retry of a placement that landed, never write to this week.
    const old = (await db.collection(USERS).doc(`${requestedWeek}_${uid}`).get()).data();
    return replayResult(old, requestId, x, y, colour, Date.now()) ?? {ok: false, reason: "place_closed"};
  }
  const {chunk, offset} = pixelSlot(x, y);
  const meRef = db.collection(USERS).doc(`${key}_${uid}`);
  let response: PlaceResponse = {ok: false, reason: "place_closed"};
  try {
    await db.runTransaction(async (tx) => {
      const [canvasSnap, meSnap, userSnap, banSnap, barrierSnap] = await tx.getAll(
        canvasRef(key), meRef, db.collection("usersv2").doc(uid), db.collection(BANS).doc(uid),
        db.collection("creatorDeletionState").doc(uid));
      const nowMs = Date.now();
      const me = meSnap.data();
      const replayed = replayResult(me, requestId, x, y, colour, nowMs);
      if (replayed) {
        response = replayed;
        return;
      }
      const user = userSnap.data();
      if (!user || user.deleted === true || barrierSnap.data()?.closed === true) {
        response = {ok: false, reason: "place_guest"};
        return;
      }
      if (banSnap.exists) {
        response = {ok: false, reason: "place_banned"};
        return;
      }
      if (!isOpenAt(canvasSnap.data(), nowMs)) {
        response = {ok: false, reason: "place_closed"};
        return;
      }
      const nextAt = int(me?.nextAtMs, 0);
      if (nowMs < nextAt) {
        response = {ok: false, reason: "place_cooldown", nextAtMs: nextAt};
        return;
      }
      const coinState = user.coinState && typeof user.coinState === "object" ? user.coinState : {};
      const cooldownMs = placeCooldownMs(liveStreakDays(coinState, nowMs));
      const nextAtMs = nowMs + cooldownMs;
      tx.set(chunkRef(key, chunk), {d: {[String(offset)]: colourLetter(colour)}}, {merge: true});
      tx.set(ownersRef(key, chunk), {o: {[String(offset)]: uid}}, {merge: true});
      const recent = [...recentRequests(me), {id: requestId, x, y, colour, nextAtMs, cooldownMs}].slice(-PLACE_RECENT_REQUESTS);
      tx.set(meRef, {
        uid, weekKey: key, count: int(me?.count, 0) + 1, nextAtMs, cooldownMs, lastRequestId: requestId,
        last: {x, y, colour, atMs: nowMs}, recent, firstAtMs: int(me?.firstAtMs, nowMs),
      });
      response = {ok: true, nextAtMs, cooldownMs, x, y, colour, duplicate: false};
    });
  } catch (err: unknown) {
    if (!isAbortedError(err)) throw err;
    const nowMs = Date.now();
    const me = (await meRef.get()).data();
    const replayed = replayResult(me, requestId, x, y, colour, nowMs);
    if (replayed) return replayed;
    const nextAt = int(me?.nextAtMs, 0);
    if (nowMs < nextAt) return {ok: false, reason: "place_cooldown", nextAtMs: nextAt};
    throw new HttpsError("aborted", "Too many concurrent placements. Try again.");
  }
  return response;
}

export const placePixel = onCall({region: US_REGION, cors: true},
  (request: CallableRequest<unknown>) => placePixelFor(signedInUid(request), request.data));

/** Folds each chunk's overlay into its base and copies the result, with its owners, to this hour's snapshot. */
export async function compactCanvas(key: string, nowMs: number, clock: () => number = Date.now): Promise<void> {
  const hour = hourKey(nowMs);
  for (let chunk = 0; chunk < PLACE_CHUNKS; chunk += 1) {
    await db.runTransaction(async (tx) => {
      const [chunkSnap, ownersSnap] = await tx.getAll(chunkRef(key, chunk), ownersRef(key, chunk));
      const data = chunkSnap.data() ?? {};
      // Taken after the read, on every retry: no placement in this snapshot is newer than its atMs. Production uses the
      // real clock; only tests and the QA tool pass a clock to back-date a snapshot.
      const atMs = clock();
      const base = compactChunk(data.base, data.d);
      tx.set(chunkRef(key, chunk), {base, d: {}});
      tx.set(snapshotRef(key, hour, chunk), {base, owners: ownersSnap.data()?.o ?? {}, atMs});
    });
  }
}

/** The 17,550 palette letters of the canvas, top row first. */
export async function readCanvasPixels(key: string): Promise<string> {
  const snaps = await db.getAll(...Array.from({length: PLACE_CHUNKS}, (_, chunk) => chunkRef(key, chunk)));
  return snaps.map((snap) => compactChunk(snap.data()?.base, snap.data()?.d)).join("");
}

/** A PNG of `pixels` at `scale` with nearest-neighbour scaling, so every canvas pixel is a sharp square. */
export async function renderCanvas(pixels: string, scale: number): Promise<Buffer> {
  const {default: sharp} = await import("sharp");
  const raw = Buffer.alloc(PLACE_WIDTH * PLACE_HEIGHT * 3);
  for (let i = 0; i < PLACE_WIDTH * PLACE_HEIGHT; i += 1) {
    const hex = PLACE_PALETTE[letterIndex(pixels[i] ?? BLANK)];
    raw[i * 3] = parseInt(hex.slice(1, 3), 16);
    raw[i * 3 + 1] = parseInt(hex.slice(3, 5), 16);
    raw[i * 3 + 2] = parseInt(hex.slice(5, 7), 16);
  }
  return sharp(raw, {raw: {width: PLACE_WIDTH, height: PLACE_HEIGHT, channels: 3}})
    .resize(PLACE_WIDTH * scale, PLACE_HEIGHT * scale, {kernel: "nearest"})
    .png({palette: true, colours: PLACE_PALETTE.length, compressionLevel: 9})
    .toBuffer();
}

/**
 * Freezes a canvas whose week ended: a last compaction, the render, the upload, then one write that sets the final
 * pixels, the urls and the credit counts. A retry repeats only what did not finish; the uploads overwrite themselves.
 */
export async function freezeCanvas(key: string, nowMs: number): Promise<boolean> {
  const meta = (await canvasRef(key).get()).data();
  if (meta?.status !== "open" || nowMs < int(meta.endsAt, 0)) return false;
  await compactCanvas(key, nowMs);
  const pixels = await readCanvasPixels(key);
  const [wall, thumb] = await Promise.all([renderCanvas(pixels, PLACE_WALL_SCALE), renderCanvas(pixels, PLACE_THUMB_SCALE)]);
  const [wallUrl, thumbUrl] = await Promise.all([
    placeIo.upload(`place/${key}/wall.png`, wall),
    placeIo.upload(`place/${key}/thumb.png`, thumb),
  ]);
  const placers = db.collection(USERS).where("weekKey", "==", key);
  const totalsQuery = placers.aggregate({
    contributors: admin.firestore.AggregateField.count(),
    placements: admin.firestore.AggregateField.sum("count"),
  });
  let totals: {contributors: number; placements: number | null} = {contributors: 0, placements: 0};
  const frozen = await db.runTransaction(async (tx) => {
    // Read the canvas and the counts again inside the transaction: a placement or rollback that committed after the
    // render above must not be missing from the frozen pixels or the credit counts.
    const [currentSnap, ...chunkSnaps] = await tx.getAll(canvasRef(key),
      ...Array.from({length: PLACE_CHUNKS}, (_, chunk) => chunkRef(key, chunk)));
    totals = (await tx.get(totalsQuery)).data();
    if (currentSnap.data()?.status !== "open") return false;
    if (chunkSnaps.map((snap) => compactChunk(snap.data()?.base, snap.data()?.d)).join("") !== pixels) {
      logger.warn("place: canvas changed while freezing; the next tick renders it again.", {weekKey: key});
      return false;
    }
    tx.update(canvasRef(key), {
      status: "frozen", frozenAtMs: nowMs, final: pixels, wallUrl, thumbUrl,
      wallWidth: PLACE_WIDTH * PLACE_WALL_SCALE, wallHeight: PLACE_HEIGHT * PLACE_WALL_SCALE,
      contributors: int(totals.contributors, 0), placements: int(totals.placements, 0),
      snapshotsPending: true,
    });
    return true;
  });
  if (frozen) {
    logger.info("place: frozen", {weekKey: key, contributors: totals.contributors});
    await purgeFrozenSnapshots(key);
  }
  return frozen;
}

/**
 * Deletes a frozen or removed canvas's hourly snapshots: they hold owner uids and are only needed for rollbacks, which
 * only an open canvas allows. Never throws. A failure is logged and the next tick tries again, so it is safe to call on
 * every tick.
 */
export async function purgeFrozenSnapshots(key: string): Promise<void> {
  try {
    const meta = (await canvasRef(key).get()).data();
    // A takedown sets `removed`. Its pending flag must still clear, or the canvas holds a backlog slot forever.
    if (meta?.status !== "frozen" && meta?.status !== "removed") return;
    const snapshots = canvasRef(key).collection("snapshots");
    if (!(await snapshots.limit(1).get()).empty) await db.recursiveDelete(snapshots);
    // Cleared only after the delete finished, so a failed purge stays pending for any later tick.
    if (meta.snapshotsPending) await canvasRef(key).update({snapshotsPending: admin.firestore.FieldValue.delete()});
  } catch (err: unknown) {
    logger.warn("place: could not delete the snapshots of a frozen canvas; the next tick retries.", {weekKey: key, err});
  }
}

/** Sends the "final wall is out" push once per canvas, at most once in 6 days, and only with the push flag on. */
export async function sendPlacePush(key: string, nowMs: number): Promise<boolean> {
  if (!(await placeIo.pushEnabled())) return false;
  const lastRef = db.doc("placeState/push");
  const claimed = await db.runTransaction(async (tx): Promise<{contributors: number; thumbUrl: string} | null> => {
    const [canvasSnap, lastSnap] = await tx.getAll(canvasRef(key), lastRef);
    const canvas = canvasSnap.data();
    const last = lastSnap.data();
    if (canvas?.status !== "frozen" || int(canvas.contributors, 0) < 1 ||
      canvas.pushSentAtMs || canvas.pushClaimAtMs) return null;
    if (nowMs - int(last?.atMs, 0) < PLACE_PUSH_GAP_MS || int(last?.claimAtMs, 0) > nowMs - HOUR_MS) return null;
    tx.update(canvasRef(key), {pushClaimAtMs: nowMs});
    tx.set(lastRef, {claimAtMs: nowMs, claimWeekKey: key}, {merge: true});
    // Read here, in the same transaction: a second read after the claim could fail and leave the claim stuck forever.
    return {contributors: int(canvas.contributors, 0), thumbUrl: str(canvas.thumbUrl)};
  });
  if (!claimed) return false;
  const delivered = await placeIo.notify({
    ...notificationCopyPayload({kind: "placeWallReady", contributors: claimed.contributors}),
    data: {route: "place", week_key: key},
    imageUrl: claimed.thumbUrl || undefined,
    modifier: "all",
    channelId: "drops",
    fcmTarget: {topic: "drops"},
    collapseKey: `place_${key}`,
    docId: `place_${key}`,
    scoreKind: "drop",
  }).catch((err: unknown) => {
    logger.error("place: push failed", {weekKey: key, err});
    return false;
  });
  if (!delivered) {
    // notify reports false when every FCM send threw. A send that timed out may still have reached FCM, so the canvas
    // keeps its claim and this push is never tried again: a lost push beats a duplicate to every user. Only the global
    // claim is freed, so later weeks can still send.
    await db.runTransaction(async (tx) => {
      const last = (await tx.get(lastRef)).data();
      tx.update(canvasRef(key), {pushFailedAtMs: nowMs});
      if (last?.claimWeekKey === key) {
        tx.update(lastRef, {
          claimAtMs: admin.firestore.FieldValue.delete(),
          claimWeekKey: admin.firestore.FieldValue.delete(),
        });
      }
    });
    return false;
  }
  // One batch, so a half-written finish cannot make a later tick send again. The canvas claim never expires: a push
  // that went out must not repeat. Only the global claim above times out, so one stuck canvas cannot block later weeks.
  await db.batch().update(canvasRef(key), {pushSentAtMs: nowMs}).set(lastRef, {atMs: nowMs, weekKey: key}).commit();
  return true;
}

/** Older frozen canvases with snapshots still waiting to be deleted that one tick retries. */
const PLACE_PURGE_BACKLOG = 5;

/** Hourly: freeze ended canvases, open this week's canvas while the flag is on, then compact and snapshot it. */
export async function runPlaceTick(nowMs: number): Promise<void> {
  const {start, end} = weekBounds(nowMs);
  const key = weekKey(nowMs);
  let failed: unknown;
  for (const candidate of [weekKey(start - 1), key]) {
    // The push runs on every tick, not only the one that froze: a failed send or a flag turned on later is retried.
    // A failure on last week must not stop this week's canvas from opening, so it is rethrown at the end.
    try {
      await freezeCanvas(candidate, nowMs);
      // Retries a purge that failed when the canvas froze. A frozen canvas keeps no snapshots. It runs before the
      // push, so a push that throws on every tick cannot keep the snapshots alive.
      await purgeFrozenSnapshots(candidate);
      await sendPlacePush(candidate, nowMs);
    } catch (err: unknown) {
      logger.error("place: freeze or push failed", {weekKey: candidate, err});
      failed ??= err;
    }
  }
  // A purge that kept failing for more than the two weeks above stays pending on its canvas, so retry those too.
  try {
    const pending = await db.collection(CANVASES).where("snapshotsPending", "==", true).limit(PLACE_PURGE_BACKLOG).get();
    for (const doc of pending.docs) await purgeFrozenSnapshots(doc.id);
  } catch (err: unknown) {
    logger.error("place: could not read the pending snapshot purges", {err});
    failed ??= err;
  }
  if (await placeIo.enabled()) {
    await db.runTransaction(async (tx) => {
      if ((await tx.get(canvasRef(key))).exists) return;
      tx.create(canvasRef(key), {
        weekKey: key, status: "open", startsAt: nowMs, endsAt: end, width: PLACE_WIDTH, height: PLACE_HEIGHT,
        createdAtMs: nowMs,
      });
    });
  }
  if (isOpenAt((await canvasRef(key).get()).data(), nowMs)) await compactCanvas(key, nowMs);
  if (failed !== undefined) throw failed;
}

export const placeTick = onSchedule(
  // us-central1, next to the nam5 database; the app calls the Place callables there too.
  {schedule: "5 * * * *", region: US_REGION, timeZone: "UTC", retryCount: 1, timeoutSeconds: 300, cpu: "gcf_gen1",
    memory: "512MiB", secrets: r2Secrets},
  async () => {
    await runPlaceTick(Date.now());
  },
);

export interface PlaceArea {x0: number; y0: number; x1: number; y1: number}

/**
 * Puts every pixel in `area` (inclusive) back to the newest snapshot at least `hoursAgo` old, owners included, in one
 * transaction. With no snapshot that old the area goes blank. Only an open canvas rolls back.
 */
export async function rollbackArea(key: string, area: PlaceArea, hoursAgo: number, by: string, nowMs: number):
  Promise<{changed: number; snapshotHour: string | null}> {
  const first = Math.floor(area.y0 / PLACE_BAND_ROWS);
  const last = Math.floor(area.y1 / PLACE_BAND_ROWS);
  const chunks = Array.from({length: last - first + 1}, (_, i) => first + i);
  const targetMs = nowMs - hoursAgo * HOUR_MS;
  // The tick can miss an hour, so look back up to 6 hours past the target.
  let snapshotHour: string | null = null;
  for (let back = 0; back <= 6 && snapshotHour === null; back += 1) {
    const hour = hourKey(targetMs - back * HOUR_MS);
    // A tick that died mid-compaction leaves some chunks of an hour without a snapshot; only a complete hour counts.
    const found = await Promise.all(chunks.map((chunk) => snapshotRef(key, hour, chunk).get()));
    if (found.every((snap) => snap.exists && int(snap.data()?.atMs, targetMs + 1) <= targetMs)) snapshotHour = hour;
  }
  let changed = 0;
  await db.runTransaction(async (tx) => {
    changed = 0;
    const canvas = (await tx.get(canvasRef(key))).data();
    if (!isOpenAt(canvas, nowMs)) throw new HttpsError("failed-precondition", "The canvas is not open.");
    if (snapshotHour === null && int(canvas?.startsAt, 0) <= targetMs) {
      throw new HttpsError("failed-precondition", "No snapshot is that old.");
    }
    const reads = await Promise.all(chunks.map((chunk) => tx.getAll(chunkRef(key, chunk), ownersRef(key, chunk),
      ...(snapshotHour ? [snapshotRef(key, snapshotHour, chunk)] : []))));
    chunks.forEach((chunk, i) => {
      const [chunkSnap, ownersSnap, snap] = reads[i];
      if (snapshotHour && (!snap?.exists || int(snap.data()?.atMs, targetMs + 1) > targetMs)) {
        throw new HttpsError("failed-precondition", "The snapshot is incomplete.");
      }
      const pixels = compactChunk(chunkSnap.data()?.base, chunkSnap.data()?.d).split("");
      const before = compactChunk(snap?.data()?.base, null);
      const owners: Record<string, string> = {...(ownersSnap.data()?.o ?? {})};
      const oldOwners: Record<string, string> = snap?.data()?.owners ?? {};
      for (let y = Math.max(area.y0, chunk * PLACE_BAND_ROWS); y <= Math.min(area.y1, (chunk + 1) * PLACE_BAND_ROWS - 1); y += 1) {
        for (let x = area.x0; x <= area.x1; x += 1) {
          const offset = pixelSlot(x, y).offset;
          if (pixels[offset] !== before[offset]) changed += 1;
          pixels[offset] = before[offset];
          if (oldOwners[offset]) owners[offset] = oldOwners[offset];
          else delete owners[offset];
        }
      }
      tx.set(chunkRef(key, chunk), {base: pixels.join(""), d: {}});
      tx.set(ownersRef(key, chunk), {o: owners});
    });
    tx.create(db.collection("placeRollbacks").doc(), {weekKey: key, area, hoursAgo, snapshotHour, by, atMs: nowMs, changed});
  });
  logger.info("place: rolled back", {weekKey: key, area, hoursAgo, snapshotHour, changed});
  return {changed, snapshotHour};
}

export const rollbackPlaceArea = onCall({...ADMIN_CALLABLE, region: US_REGION, cors: true},
  async (request: CallableRequest<unknown>) => {
    const uid = signedInUid(request);
    if (!(await isAdminCaller(request.auth))) throw new HttpsError("permission-denied", "Admins only.");
    const data = request.data;
    const key = weekKeyArg(field(data, "weekKey"));
    const x0 = intIn(field(data, "x0"), 0, PLACE_WIDTH - 1, "x0");
    const x1 = intIn(field(data, "x1"), x0, PLACE_WIDTH - 1, "x1");
    const y0 = intIn(field(data, "y0"), 0, PLACE_HEIGHT - 1, "y0");
    const y1 = intIn(field(data, "y1"), y0, PLACE_HEIGHT - 1, "y1");
    const hoursAgo = intIn(field(data, "hoursAgo"), 1, PLACE_ROLLBACK_MAX_HOURS, "hoursAgo");
    return rollbackArea(key, {x0, y0, x1, y1}, hoursAgo, uid, Date.now());
  });

/** A canvas is scrubbed again until a pass finds nothing. More passes than this means rollbacks keep racing: fail. */
const PLACE_SCRUB_PASSES = 3;
/** Snapshot scrub transactions in flight at once. Each is about two round trips to the database. */
const PLACE_SCRUB_PARALLEL = 50;

/**
 * Account deletion: removes the uid from every canvas's owners docs and snapshots, so the pixels keep their colours but
 * no owner. Safe to run again. Cost for a uid that placed nothing: one read per canvas, 15 owner reads per canvas in
 * one call, plus every snapshot doc that exists (frozen canvases keep none; an open week holds up to 24 x 7 x 15).
 * A canvas that held the uid is read once more. Writes only the docs that hold the uid.
 */
export async function removePlaceOwnership(uid: string): Promise<void> {
  if (!uid) return;
  const canvases = await db.collection(CANVASES).select().get();
  for (const canvas of canvases.docs) {
    // A rollback between the owners scrub and the snapshot scrub copies the uid from a snapshot back to the owners.
    // So a canvas is done only when a whole pass finds the uid nowhere.
    let passes = 0;
    while (await scrubPlaceCanvas(canvas.id, uid)) {
      passes += 1;
      if (passes >= PLACE_SCRUB_PASSES) throw new Error(`place: canvas ${canvas.id} kept changing during an account deletion.`);
    }
  }
}

/** One pass over a canvas's owners docs, then its snapshots. True when the uid was found, so the caller checks again. */
async function scrubPlaceCanvas(key: string, uid: string): Promise<boolean> {
  const held = (map: unknown): string[] =>
    Object.entries((map ?? {}) as Record<string, unknown>).filter(([, owner]) => owner === uid).map(([offset]) => offset);
  const removal = (fieldName: string, offsets: string[]): Record<string, unknown> =>
    Object.fromEntries(offsets.map((offset) => [`${fieldName}.${offset}`, admin.firestore.FieldValue.delete()]));
  let found = false;
  // The deletion barrier stops new placements by this uid, so a plain read finds the docs to scrub. Each of those is
  // scrubbed in a transaction: owners change with every placement, and a pixel someone else just took keeps its new
  // owner. This runs before the snapshots are listed, so a compaction that copied the old owners commits first and its
  // snapshot is in the list below.
  const owners = await db.getAll(...Array.from({length: PLACE_CHUNKS}, (_, chunk) => ownersRef(key, chunk)));
  for (const plain of owners) {
    if (!held(plain.data()?.o).length) continue;
    found = true;
    await db.runTransaction(async (tx) => {
      const offsets = held((await tx.get(plain.ref)).data()?.o);
      if (offsets.length) tx.update(plain.ref, removal("o", offsets));
    });
  }
  const snapshots = canvasRef(key).collection("snapshots");
  let cursor: admin.firestore.QueryDocumentSnapshot | undefined;
  for (;;) {
    const base = snapshots.orderBy(admin.firestore.FieldPath.documentId()).select("owners").limit(300);
    const page = await (cursor ? base.startAfter(cursor) : base).get();
    const holding = page.docs.filter((snap) => held(snap.data().owners).length);
    if (holding.length) found = true;
    // Read again inside a transaction: a compaction that rewrote this snapshot after the listing may have put another
    // user at the same offset. A snapshot deleted at a freeze meanwhile reads empty and is skipped. The snapshots are
    // separate docs, so they run in parallel: one by one, a week of them would outlast the deleteAccount timeout.
    for (let i = 0; i < holding.length; i += PLACE_SCRUB_PARALLEL) {
      await Promise.all(holding.slice(i, i + PLACE_SCRUB_PARALLEL).map((snap) => db.runTransaction(async (tx) => {
        const offsets = held((await tx.get(snap.ref)).data()?.owners);
        if (offsets.length) tx.update(snap.ref, removal("owners", offsets));
      })));
    }
    if (page.size < 300) break;
    cursor = page.docs[page.size - 1];
  }
  return found;
}

/** The pixel indices (y * 90 + x) that still hold the caller's colour on a frozen canvas. */
export async function myFinalPixels(key: string, uid: string): Promise<number[]> {
  const canvas = (await canvasRef(key).get()).data();
  if (canvas?.status !== "frozen") throw new HttpsError("failed-precondition", "The canvas is not frozen yet.");
  const snaps = await db.getAll(...Array.from({length: PLACE_CHUNKS}, (_, chunk) => ownersRef(key, chunk)));
  return snaps.flatMap((snap, chunk) => Object.entries(snap.data()?.o ?? {})
    .filter(([, owner]) => owner === uid)
    .map(([offset]) => chunk * PLACE_CHUNK_PIXELS + Number(offset)))
    .sort((a, b) => a - b);
}

export const findMyPlacePixels = onCall({region: US_REGION, cors: true},
  async (request: CallableRequest<unknown>) => {
    const uid = signedInUid(request);
    return {pixels: await myFinalPixels(weekKeyArg(field(request.data, "weekKey")), uid)};
  });
