import * as admin from "firebase-admin";
import {FieldPath, FieldValue, Timestamp} from "firebase-admin/firestore";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {logger} from "firebase-functions/v2";
import {accountUid} from "./callerAccount";
import {db, CALLABLE_REGIONS, REGION, str} from "./common";
import {normalizeId} from "./viewStats";
import {notificationCopyPayload} from "./notificationCatalog";
import {activeOwner, atOrAfter, canonicalWall, count, hash, historyRef, incarnation, isoWeek, METRICS,
  readWallIdentities, weekStart, weekWindows, type Counts, type History, type Metric} from "./creatorStatsHistory";

const MAX_WALLS = 500;
const CACHE_MS = 5 * 60000;
const WEEKLY_CONCURRENCY = 10;
// Daily tracking went live on 2026-11-01. From the next ISO week on, a week with no recorded event is a real 0.
const TRACKING_FROM = "2026-11-02T00:00:00.000Z";
type Week = ReturnType<typeof weekWindows>[number] & {metrics: Counts};
type WallStats = {wallId: string; title: string; thumbnailUrl: string; totals: Counts; weeks: Week[]};
type Coverage = {weeklyFrom: string | null; totalBasis: "recordedLifetime" | "currentMembership" | "since"; totalFrom: string | null};
type TipTally = {count: number; coins: number};
type Tips = TipTally & {weeks: Array<{week: string; start: string} & TipTally>; walls: Array<{wallId: string} & TipTally>};
export type CreatorStats = {
  schemaVersion: 1; generatedAt: string; asOf: string; timezone: "UTC";
  approvedWallCount: number; totals: Counts; coverage: Record<Metric, Coverage>; weeks: Week[]; walls: WallStats[];
  tips: Tips;
  sales: Tips;
};
export type MetricTuple = [
  number | null,
  number | null,
  number | null,
  number | null,
  number | null,
  number | null,
  number | null,
];
export type WallStatsV2 = {
  wallId: string;
  title: string;
  thumbnailUrl: string;
  totals: MetricTuple;
  weeks: MetricTuple[];
};
export type TipsV2 = TipTally & {
  weeks: Array<[number, number]>;
  walls: Array<[string, number, number]>;
};
export type CreatorStatsV2 = {
  schemaVersion: 2;
  generatedAt: string;
  asOf: string;
  timezone: "UTC";
  metricOrder: readonly Metric[];
  weekIds: string[];
  weekStarts: string[];
  approvedWallCount: number;
  totals: MetricTuple;
  coverage: Record<Metric, Coverage>;
  weeks: MetricTuple[];
  walls: WallStatsV2[];
  nextCursor: string | null;
  tips: TipsV2;
  sales: TipsV2;
};
export type CreatorStatsNotModified = {
  schemaVersion: 2;
  notModified: true;
  asOf: string;
};
export type CreatorStatsV2Request = {schemaVersion: 2; limit?: number; cursor?: string; ifAsOf?: string};
type ParsedCreatorStatsRequest =
  | {schemaVersion: 1}
  | {schemaVersion: 2; limit: number; afterWallId?: string; ifAsOf?: string};
type CachedWall = {at: number; row: WallStats; from: string | null};
const counts = (value: (metric: Metric) => number | null): Counts => Object.fromEntries(
  METRICS.map((metric) => [metric, value(metric)]),
) as Counts;
const toMetricTuple = (row: Counts): MetricTuple =>
  METRICS.map((metric) => row[metric]) as MetricTuple;
const encodeCursor = (afterWallId: string): string =>
  Buffer.from(JSON.stringify({v: 2, afterWallId}), "utf8").toString("base64url");
function decodeCursor(raw: unknown): string {
  if (typeof raw !== "string" || raw.length < 1 || raw.length > 512 || !/^[A-Za-z0-9_-]+$/.test(raw)) {
    throw new HttpsError("invalid-argument", "Invalid cursor.");
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(Buffer.from(raw, "base64url").toString("utf8"));
  } catch {
    throw new HttpsError("invalid-argument", "Invalid cursor.");
  }
  if (!parsed || typeof parsed !== "object" || Object.getPrototypeOf(parsed) !== Object.prototype) {
    throw new HttpsError("invalid-argument", "Invalid cursor.");
  }
  const obj = parsed as Record<string, unknown>;
  const keys = Object.keys(obj);
  if (keys.length !== 2 || obj.v !== 2 || typeof obj.afterWallId !== "string" ||
    obj.afterWallId.length < 1 || obj.afterWallId.length > 200 || encodeCursor(obj.afterWallId) !== raw) {
    throw new HttpsError("invalid-argument", "Invalid cursor.");
  }
  return obj.afterWallId;
}
function parseCreatorStatsRequest(input: unknown): ParsedCreatorStatsRequest {
  if (!input || typeof input !== "object" || Object.getPrototypeOf(input) !== Object.prototype) {
    throw new HttpsError("invalid-argument", "Invalid getCreatorStats request.");
  }
  const obj = input as Record<string, unknown>;
  const keys = Object.keys(obj);
  if (keys.length === 0) return {schemaVersion: 1};
  const allowed = new Set(["schemaVersion", "limit", "cursor", "ifAsOf"]);
  if (keys.some((key) => !allowed.has(key)) || obj.schemaVersion !== 2) {
    throw new HttpsError("invalid-argument", "getCreatorStats accepts {} or {schemaVersion: 2, limit?, cursor?, ifAsOf?}.");
  }
  let limit = MAX_WALLS;
  if ("limit" in obj && obj.limit !== undefined) {
    if (typeof obj.limit !== "number" || !Number.isSafeInteger(obj.limit) || obj.limit < 1 || obj.limit > MAX_WALLS) {
      throw new HttpsError("invalid-argument", `limit must be an integer between 1 and ${MAX_WALLS}.`);
    }
    limit = obj.limit;
  }
  const afterWallId = "cursor" in obj && obj.cursor !== undefined ? decodeCursor(obj.cursor) : undefined;
  let ifAsOf: string | undefined;
  if ("ifAsOf" in obj && obj.ifAsOf !== undefined) {
    if (typeof obj.ifAsOf !== "string" || obj.ifAsOf.length < 10 || obj.ifAsOf.length > 64 ||
      !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?Z$/.test(obj.ifAsOf)) {
      throw new HttpsError("invalid-argument", "ifAsOf must be a valid ISO-8601 UTC timestamp.");
    }
    const parsedMs = Date.parse(obj.ifAsOf);
    if (!Number.isFinite(parsedMs)) {
      throw new HttpsError("invalid-argument", "ifAsOf must be a valid ISO-8601 UTC timestamp.");
    }
    ifAsOf = new Date(parsedMs).toISOString();
  }
  return {schemaVersion: 2, limit, afterWallId, ifAsOf};
}
function compactTips(tips: Tips): TipsV2 {
  return {
    count: tips.count,
    coins: tips.coins,
    weeks: tips.weeks.map((week) => [week.count, week.coins]),
    walls: tips.walls.map((wall) => [wall.wallId, wall.count, wall.coins]),
  };
}
const capacity = () => new HttpsError("resource-exhausted", "Creator stats capacity exceeded. Contact support.");
function sum(rows: Counts[]): Counts {
  return counts((metric) => {
    if (rows.some((row) => row[metric] === null)) return null;
    const total = rows.reduce((value, row) => value + (row[metric] ?? 0), 0);
    if (!Number.isSafeInteger(total)) throw capacity();
    return total;
  });
}
/** Tips from `creatorTips/{uid}`, or sales from `creatorSales/{uid}`, cut to the stats weeks and the approved walls. */
function tipsOf(raw: admin.firestore.DocumentData | undefined, now: number, wallIds: string[]): Tips {
  const tally = (value: unknown): TipTally => {
    const row = (typeof value === "object" && value !== null ? value : {}) as Record<string, unknown>;
    return {count: count(row.count), coins: count(row.coins)};
  };
  const map = (value: unknown) => (typeof value === "object" && value !== null ? value : {}) as Record<string, unknown>;
  const weeks = map(raw?.weeks);
  const walls = map(raw?.walls);
  return {
    ...tally(raw),
    weeks: weekWindows(now).map(({week, start}) => ({week, start, ...tally(weeks[week])})),
    walls: wallIds.filter((id) => walls[id] !== undefined).map((wallId) => ({wallId, ...tally(walls[wallId])})),
  };
}
async function wallStats(tx: admin.firestore.Transaction, wall: admin.firestore.QueryDocumentSnapshot, uid: string, now: number,
  identities: Awaited<ReturnType<typeof readWallIdentities>>) {
  const data = wall.data();
  let statsId = "";
  try {
    statsId = normalizeId(data.id);
  } catch {/* Legacy walls can have no stats ID. */}
  const canonical = statsId ? canonicalWall(identities, statsId) : undefined;
  const unique = canonical?.ref.path === wall.ref.path;
  const key = hash(JSON.stringify([uid, wall.ref.path, incarnation(wall), data.id ?? null,
    data.title ?? null, data.wallpaper_thumb ?? null, data.remixCount === undefined ? 0 : data.remixCount, unique]));
  const ref = db.collection("creatorStatsCache").doc(key);
  const cached = (await tx.get(ref)).data() as CachedWall | undefined;
  if (cached && cached.at <= now && now - cached.at < CACHE_MS && isoWeek(cached.at) === isoWeek(now)) {
    return {ref, cache: cached, write: false};
  }
  const raw = (await tx.get(historyRef(wall))).data() as History | undefined;
  const history = raw?.creatorUid === uid && raw.wallPath === wall.ref.path && raw.incarnation === incarnation(wall) ? raw : undefined;
  const statsSnap = unique ? await tx.get(db.doc(`wallpaper_stats/${statsId}`)) : undefined;
  // No stats doc means nothing was ever recorded. A doc older than the wall belongs to an earlier wall, so it is unknown.
  const stats = statsSnap && !statsSnap.exists ? {} :
    statsSnap?.createTime && wall.createTime && atOrAfter(statsSnap.createTime, wall.createTime) ? statsSnap.data() : undefined;
  const fields = {views: "views", saves: "favs", sets: "sets", downloads: "downloads", shares: "shares"} as const;
  const totals = counts((metric) => {
    // A counter that was never written is 0. Only a value that is present and invalid is unknown.
    if (metric === "remixes") {
      return data.remixCount === undefined ? 0 : typeof data.remixCount === "number" &&
      Number.isSafeInteger(data.remixCount) && data.remixCount >= 0 ? data.remixCount : null;
    }
    if (metric === "folderAdds") {
      const recorded = history?.folderAdds;
      return recorded === undefined ? 0 : typeof recorded === "number" && Number.isSafeInteger(recorded) && recorded >= 0 ?
        recorded : null;
    }
    if (!unique || !stats) return null;
    const raw = stats[fields[metric]];
    if (raw === undefined) return 0;
    const value = typeof raw === "string" && /^\d+$/.test(raw) ? Number(raw) : raw;
    return typeof value === "number" && Number.isSafeInteger(value) && value >= 0 ? value : null;
  });
  const weeks = weekWindows(now).map((window) => ({...window, metrics: counts((metric) => {
    const recorded = history?.weeks[window.week]?.[metric];
    if (recorded !== undefined) {
      return typeof recorded === "number" && Number.isSafeInteger(recorded) && recorded >= 0 ? recorded : null;
    }
    return history && window.start >= history.from || window.start >= TRACKING_FROM ? 0 : null;
  })}));
  const row: WallStats = {wallId: wall.id, title: str(data.title), thumbnailUrl: str(data.wallpaper_thumb), totals, weeks};
  const cache: CachedWall = {at: now, row, from: history?.from ?? null};
  if (Buffer.byteLength(JSON.stringify(cache)) > 12000) throw capacity();
  return {ref, cache, write: true};
}
export async function readCreatorStats(
  uid: string,
  input: CreatorStatsV2Request & {ifAsOf: string},
  now?: number,
): Promise<CreatorStatsV2 | CreatorStatsNotModified>;
export async function readCreatorStats(
  uid: string,
  input: Omit<CreatorStatsV2Request, "ifAsOf"> & {ifAsOf?: undefined},
  now?: number,
): Promise<CreatorStatsV2>;
export async function readCreatorStats(uid: string, input: Record<string, never>, now?: number): Promise<CreatorStats>;
export async function readCreatorStats(
  uid: string,
  input: unknown,
  now?: number,
): Promise<CreatorStats | CreatorStatsV2 | CreatorStatsNotModified>;
export async function readCreatorStats(
  uid: string,
  input: unknown,
  now = Date.now(),
): Promise<CreatorStats | CreatorStatsV2 | CreatorStatsNotModified> {
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to view creator stats.");
  const req = parseCreatorStatsRequest(input);
  return db.runTransaction(async (tx) => {
    if (!await activeOwner(tx, uid)) throw new HttpsError("failed-precondition", "The creator account is unavailable.");
    const walls = await tx.get(db.collection("walls").where("creatorUid", "==", uid).where("review", "==", true).limit(MAX_WALLS + 1));
    if (walls.size > MAX_WALLS) throw capacity();
    const [tipsSnap, salesSnap] = await Promise.all([tx.get(db.doc(`creatorTips/${uid}`)), tx.get(db.doc(`creatorSales/${uid}`))]);
    // The stored spelling too, so a wall with an old spelling still finds itself. The normalized ID finds the wall it copies.
    const identities = await readWallIdentities(tx, walls.docs.flatMap((wall) => {
      const {id} = wall.data();
      try {
        return [normalizeId(id), id as string];
      } catch {
        return []; // Legacy walls can have no stats ID.
      }
    }));
    const results: Awaited<ReturnType<typeof wallStats>>[] = [];
    for (let i = 0; i < walls.size; i += 10) {
      results.push(...await Promise.all(walls.docs.slice(i, i + 10).map((wall) => wallStats(tx, wall, uid, now, identities))));
    }
    const rows = results.map(({cache}) => cache.row);
    const froms = results.map(({cache}) => cache.from);
    const from = froms.length && froms.every((value): value is string => value !== null) ? froms.sort().slice(-1)[0] : null;
    const coverage = Object.fromEntries(METRICS.map((metric) => [metric, {
      weeklyFrom: from, totalBasis: metric === "saves" || metric === "remixes" ? "currentMembership" :
        metric === "folderAdds" ? "since" : "recordedLifetime", totalFrom: metric === "folderAdds" && from ? froms[0] : null,
    }])) as Record<Metric, Coverage>;
    const windows = weekWindows(now);
    const generatedAt = new Date(now).toISOString();
    const asOfMs = Math.min(now, ...results.map(({cache}) => cache.at));
    const asOf = new Date(asOfMs).toISOString();
    const tipsUpdatedAfterAsOf =
      tipsSnap.exists && tipsSnap.updateTime !== undefined && tipsSnap.updateTime.toMillis() > asOfMs;
    const salesUpdatedAfterAsOf =
      salesSnap.exists && salesSnap.updateTime !== undefined && salesSnap.updateTime.toMillis() > asOfMs;
    if (
      req.schemaVersion === 2 &&
      req.ifAsOf !== undefined &&
      req.afterWallId === undefined &&
      results.length > 0 &&
      results.every((result) => !result.write) &&
      !tipsUpdatedAfterAsOf &&
      !salesUpdatedAfterAsOf &&
      req.ifAsOf === asOf
    ) {
      return {schemaVersion: 2, notModified: true, asOf};
    }
    const accountTotals = sum(rows.map((row) => row.totals));
    const accountWeeks = windows.map((window, i) => ({...window, metrics: sum(rows.map((row) => row.weeks[i].metrics))}));

    let response: CreatorStats | CreatorStatsV2;
    if (req.schemaVersion === 1) {
      response = {schemaVersion: 1, generatedAt, asOf, timezone: "UTC",
        approvedWallCount: rows.length, totals: accountTotals, coverage,
        weeks: accountWeeks, walls: rows,
        tips: tipsOf(tipsSnap.data(), now, rows.map((row) => row.wallId)),
        sales: tipsOf(salesSnap.data(), now, rows.map((row) => row.wallId))};
    } else {
      const sortedRows = [...rows].sort((a, b) => (a.wallId < b.wallId ? -1 : a.wallId > b.wallId ? 1 : 0));
      const afterWallId = req.afterWallId;
      const filteredRows = afterWallId === undefined ? sortedRows :
        sortedRows.filter((row) => row.wallId > afterWallId);
      const pageRows = filteredRows.slice(0, req.limit);
      const hasMore = filteredRows.length > req.limit;
      const nextCursor = hasMore && pageRows.length > 0 ? encodeCursor(pageRows[pageRows.length - 1].wallId) : null;
      const pageWallIds = pageRows.map((row) => row.wallId);
      response = {
        schemaVersion: 2,
        generatedAt,
        asOf,
        timezone: "UTC",
        metricOrder: METRICS,
        weekIds: windows.map((window) => window.week),
        weekStarts: windows.map((window) => window.start),
        approvedWallCount: rows.length,
        totals: toMetricTuple(accountTotals),
        coverage,
        weeks: accountWeeks.map((week) => toMetricTuple(week.metrics)),
        walls: pageRows.map((row) => ({
          wallId: row.wallId,
          title: row.title,
          thumbnailUrl: row.thumbnailUrl,
          totals: toMetricTuple(row.totals),
          weeks: row.weeks.map((week) => toMetricTuple(week.metrics)),
        })),
        nextCursor,
        tips: compactTips(tipsOf(tipsSnap.data(), now, pageWallIds)),
        sales: compactTips(tipsOf(salesSnap.data(), now, pageWallIds)),
      };
    }
    if (Buffer.byteLength(JSON.stringify(response)) > 3 * 1024 * 1024) throw capacity();
    for (const result of results) {
      if (result.write) {
        tx.set(result.ref, {...result.cache,
          expireAt: Timestamp.fromMillis(now + CACHE_MS)});
      }
    }
    return response;
  });
}
export const getCreatorStats = onCall(
  {region: CALLABLE_REGIONS, cors: true, timeoutSeconds: 120},
  async (request: CallableRequest<unknown>) => readCreatorStats(accountUid(request.auth) ?? "", request.data),
);
export async function deliverCreatorWeek(uid: string, now: number): Promise<boolean> {
  const week = isoWeek(weekStart(now) - 7 * 86400000);
  const marker = db.collection("creatorStatsWeeklyMarkers").doc(hash(`${uid}:${week}`));
  return db.runTransaction(async (tx) => {
    if ((await tx.get(marker)).exists) return false;
    if (!await activeOwner(tx, uid)) return false;
    const [user, session, walls] = await Promise.all([
      tx.get(db.doc(`usersv2/${uid}`)), tx.get(db.doc(`usersv2/${uid}/private/session`)),
      tx.get(db.collection("walls").where("creatorUid", "==", uid).where("review", "==", true).select().limit(MAX_WALLS + 1)),
    ]);
    if (session.data()?.postAlerts === false || !str(user.data()?.email)) return false;
    if (walls.size > MAX_WALLS) throw capacity();
    if (walls.empty) return false;
    const histories = await tx.getAll(...walls.docs.map(historyRef));
    const active = walls.docs.some((wall, i) => {
      const data = histories[i].data() as History | undefined;
      return data?.creatorUid === uid && data.wallPath === wall.ref.path && data.incarnation === incarnation(wall) &&
        METRICS.some((metric) => count(data.weeks[week]?.[metric]) > 0);
    });
    if (!active) return false;
    const copy = notificationCopyPayload({kind: "creatorStatsWeekly", week});
    tx.create(db.collection("notifications").doc(`creator_stats_${hash(`${uid}:${week}`)}`), {
      notification: {title: copy.title, body: copy.body}, message: {kind: copy.message.kind, args: copy.message.args},
      data: {route: "creator_stats", url: "prism://creator-stats", pageName: "", arguments: [],
        imageUrl: "", notification_kind: "creator_stats_weekly"},
      modifier: str(user.data()?.email), pushHandled: true, createdAt: FieldValue.serverTimestamp()});
    tx.create(marker, {sent: true});
    return true;
  });
}
export async function sendCreatorWeeklyStats(now: number): Promise<void> {
  const creators = new Set<string>();
  let cursor: admin.firestore.QueryDocumentSnapshot | undefined;
  for (;;) {
    let query = db.collection("walls").where("review", "==", true).orderBy(FieldPath.documentId()).select("creatorUid").limit(100);
    if (cursor) query = query.startAfter(cursor);
    const page = await query.get();
    for (const wall of page.docs) creators.add(str(wall.data().creatorUid));
    if (page.size < 100) break;
    cursor = page.docs[page.docs.length - 1];
  }
  creators.delete("");
  const uids = [...creators];
  let failures = 0;
  for (let i = 0; i < uids.length; i += WEEKLY_CONCURRENCY) {
    await Promise.all(uids.slice(i, i + WEEKLY_CONCURRENCY).map(async (uid) => {
      try {
        await deliverCreatorWeek(uid, now);
      } catch (err) {
        if (err instanceof HttpsError && err.code === "resource-exhausted") {
          logger.error("Creator stats weekly delivery skipped because capacity was exceeded.", {uid});
          return;
        }
        failures++;
        logger.error("Creator stats weekly delivery failed.", {uid, err});
      }
    }));
  }
  if (failures) throw new Error(`Creator stats weekly delivery failed for ${failures} creators.`);
}
export const creatorStatsWeekly = onSchedule(
  {schedule: "0 9 * * 1", timeZone: "UTC", region: REGION, retryCount: 3, timeoutSeconds: 540, cpu: "gcf_gen1"},
  async (event) => sendCreatorWeeklyStats(Date.parse(event.scheduleTime)),
);
