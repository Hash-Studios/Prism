import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {
  sendNotificationWithOutcome,
  userPushTokens,
} from "./notificationHelper";
import {db, REGION, str} from "./common";
import {
  notificationCopyPayload,
  type NotificationCopy,
} from "./notificationCatalog";
import {galleryWall, tagsLine} from "./pushGallery";
import {topicUrl, TOPICS} from "./topicDigest";
import {CATEGORY_NAMES} from "./wallCategory";
import {premiumCollections} from "./wallEligibility";

const EARLY_STEP = 2;
export const WIN_BACK_STEPS = [EARLY_STEP, 7, 14, 30, 60];

const DAY_MS = 24 * 60 * 60 * 1000;
/** Days a step stays open. A missed evening still sends the next day; the dedupe stamp blocks repeats. */
const WINDOW_DAYS = 2;
const EARLY_STEP_MIN_DAYS_SINCE_LAST_PUSH = 7;
const MAX_NAMED_INTERESTS = 3;
const PAGE_SIZE = 300;
const CHUNK_SIZE = 25;
const OPEN_FIELD = "lastAppOpenAt";
const OFFSET_FIELD = "appOpenTimezoneOffsetMinutes";
const EVENING_MINUTE = 18 * 60;
const OFFSET_STEP = 15;

const CLOSEST_CATEGORY_BY_INTEREST: Record<string, string> = {
  "scenery": "Landscape",
  "vehicles": "Cars",
  "gradients": "Gradient",
  "clouds": "Nature",
  "city": "Architecture",
  "under the sea": "Ocean",
  "robots": "Cyberpunk",
  "tech": "Cyberpunk",
  "3d renders": "3D Render",
};
/** Builds before 3.20.0 do not list these, and their category page then shows the walls of another category. */
const CATEGORIES_WITHOUT_PAGE_IN_OLD_BUILDS = new Set(["Gaming", "Pastel"]);
const CATEGORY_BY_NAME = new Map(CATEGORY_NAMES.map((name) => [name.toLowerCase(), name]));

function winBackCopy(step: number, interests: string): NotificationCopy {
  switch (step) {
  case EARLY_STEP:
    return {kind: "winBack2", interests};
  case 7:
    return {kind: "winBack7"};
  case 14:
    return {kind: "winBack14"};
  case 30:
    return {kind: "winBack30"};
  case 60:
    return {kind: "winBack60"};
  default:
    throw new Error(`Unsupported win-back step: ${step}`);
  }
}

interface WinBackState {
  step?: number;
  /** Milliseconds of the last app open this sequence was sent for. */
  openAtMs?: number;
  sentAtMs?: number;
}

/**
 * Returns the step N whose window holds the inactivity (>= N days, < N + 2 days),
 * or null. Null also when this same last open already got step N or later.
 */
export function winBackStepFor(
  nowMs: number,
  lastOpenMs: number,
  state: WinBackState | undefined,
): number | null {
  const idle = nowMs - lastOpenMs;
  for (const n of WIN_BACK_STEPS) {
    if (idle >= n * DAY_MS && idle < (n + WINDOW_DAYS) * DAY_MS) {
      if (state?.openAtMs === lastOpenMs && (state.step ?? 0) >= n) return null;
      if (n === EARLY_STEP && nowMs - (state?.sentAtMs ?? 0) < EARLY_STEP_MIN_DAYS_SINCE_LAST_PUSH * DAY_MS) return null;
      return n;
    }
  }
  return null;
}

/** UTC offsets (minutes, in 15 minute steps, -12:00 to +14:00) where it is 18:00 local at `nowMs`. */
export function offsetsAtEveningLocal(nowMs: number): number[] {
  const utcMinutes =
    Math.round(((nowMs / 60_000) % 1440) / OFFSET_STEP) * OFFSET_STEP;
  const base = (((EVENING_MINUTE - utcMinutes) % 1440) + 1440) % 1440;
  return [base, base - 1440].filter(
    (offset) => offset >= -720 && offset <= 840,
  );
}

function destination(step: number): string {
  if (step === 30) return "ai";
  if (step === 60) return "wall_of_the_day";
  return "home";
}

/** The "new walls" steps open the Latest tab. Builds before the `feed` field open Home as before. */
function feedFor(step: number): {feed: string} | Record<string, never> {
  return step === EARLY_STEP || step === 7 || step === 14 ? {feed: "latest"} : {};
}

/** The slot the scheduler meant to run. A late run still sends to that slot. */
function scheduledAtMs(scheduleTime: string | undefined): number {
  const ms = Date.parse(scheduleTime ?? "");
  return Number.isFinite(ms) ? ms : Date.now();
}

function completedState(data: admin.firestore.DocumentData): WinBackState {
  const winBack = data.winBack;
  const openAt = winBack?.openAt;
  return {
    step: Number.isFinite(winBack?.step) ? winBack.step : undefined,
    openAtMs:
      openAt instanceof admin.firestore.Timestamp ?
        openAt.toMillis() :
        undefined,
    sentAtMs:
      winBack?.sentAt instanceof admin.firestore.Timestamp ?
        winBack.sentAt.toMillis() :
        undefined,
  };
}

/** True only when the user turned marketing pushes off; an unreadable pref does not block the push. */
async function marketingPushesOff(uid: string): Promise<boolean> {
  try {
    return (
      (await db.doc(`usersv2/${uid}/private/session`).get()).data()
        ?.marketingPushes === false
    );
  } catch (err) {
    logger.warn("winBack: could not read the marketing push pref.", {
      uid,
      err,
    });
    return false;
  }
}

async function todaysWall(): Promise<{
  title: string;
  wallId?: string;
  imageUrl?: string;
}> {
  const fallback = {title: "A fresh pick"};
  try {
    const cur = await db.collection("wall_of_the_day").doc("current").get();
    const wallId = str(cur.data()?.wallId);
    if (!wallId) return fallback;
    const wall = (await db.collection("walls").doc(wallId).get()).data();
    if (!wall) return fallback;
    return {
      title: str(wall.title).trim() || fallback.title,
      wallId,
      imageUrl: str(wall.wallpaper_thumb) || undefined,
    };
  } catch (err) {
    logger.warn("winBack: could not read wall of the day.", {err});
    return fallback;
  }
}

interface NewWall {
  creatorUid: string;
  publishedMs: number;
  category: string;
  thumb: string;
}

/** The app hides these walls until the user turns on "Show anime wallpapers", and that setting stays on the device. */
function hiddenByDefault(wall: admin.firestore.DocumentData): boolean {
  return Array.isArray(wall.tags) && wall.tags.some((tag) => str(tag).trim().toLowerCase() === "anime");
}

async function newFreeWalls(nowMs: number): Promise<NewWall[]> {
  const since = nowMs - (EARLY_STEP + WINDOW_DAYS) * DAY_MS;
  const [premium, snap] = await Promise.all([
    premiumCollections(),
    db.collection("walls")
      .where("publishedAt", ">", admin.firestore.Timestamp.fromMillis(since))
      .where("publishedAt", "<=", admin.firestore.Timestamp.fromMillis(nowMs))
      .orderBy("publishedAt", "desc")
      .get(),
  ]);
  return snap.docs.flatMap((doc) => {
    const data = doc.data();
    const wall = galleryWall({id: doc.id, data}, premium);
    if (!wall || hiddenByDefault(data)) return [];
    return [{
      creatorUid: str(data.creatorUid),
      publishedMs: (data.publishedAt as admin.firestore.Timestamp).toMillis(),
      category: str(data.category),
      thumb: wall.thumb,
    }];
  });
}

interface EarlyNews {
  categoriesByNewWallCount: string[];
  imageUrl: string;
}

function planEarlyNews(
  interests: unknown,
  wallsNewestFirst: NewWall[],
  lastOpenMs: number,
  blocked: ReadonlySet<string>,
): EarlyNews | null {
  const fresh = wallsNewestFirst.filter((wall) => wall.publishedMs > lastOpenMs && !blocked.has(wall.creatorUid));
  if (fresh.length === 0) return null;
  const picked = new Set((Array.isArray(interests) ? interests : []).flatMap((interest) => {
    const name = str(interest).trim().toLowerCase();
    return CATEGORY_BY_NAME.get(name) ?? CLOSEST_CATEGORY_BY_INTEREST[name] ?? [];
  }));
  const matches = [...picked]
    .map((category) => ({category, walls: fresh.filter((wall) => wall.category === category)}))
    .filter((match) => match.walls.length > 0)
    .sort((a, b) => b.walls.length - a.walls.length)
    .slice(0, MAX_NAMED_INTERESTS);
  return {
    categoriesByNewWallCount: matches.map((match) => match.category),
    imageUrl: (matches[0]?.walls ?? fresh)[0].thumb,
  };
}

function topCategoryLink(news: EarlyNews | undefined): {url: string} | Record<string, never> {
  const category = news?.categoriesByNewWallCount[0] ?? "";
  const topic = TOPICS.get(`category:${category}`);
  return topic && !CATEGORIES_WITHOUT_PAGE_IN_OLD_BUILDS.has(category) ? {url: topicUrl(topic)} : {};
}

export const sendWinBackPushes = onSchedule(
  {
    schedule: "*/15 * * * *",
    timeZone: "UTC",
    region: REGION,
    timeoutSeconds: 540,
    memory: "512MiB",
    cpu: "gcf_gen1",
  },
  async (event) => {
    const nowMs = scheduledAtMs(event.scheduleTime);
    const offsets = offsetsAtEveningLocal(nowMs);
    let wallPromise: ReturnType<typeof todaysWall> | undefined;
    const wallForDay60 = () => (wallPromise ??= todaysWall());
    let newWallsPromise: ReturnType<typeof newFreeWalls> | undefined;
    const wallsForEarlyStep = () => (newWallsPromise ??= newFreeWalls(nowMs).catch((err) => {
      newWallsPromise = undefined;
      throw err;
    }));
    let sent = 0;
    let uninstalled = 0;
    let failed = 0;

    for (const offset of offsets) {
      for (const n of WIN_BACK_STEPS) {
        let cursor: admin.firestore.QueryDocumentSnapshot | undefined;
        while (true) {
          let q = db
            .collection("usersv2")
            .where(OFFSET_FIELD, "==", offset)
            .where(
              OPEN_FIELD,
              ">",
              admin.firestore.Timestamp.fromMillis(
                nowMs - (n + WINDOW_DAYS) * DAY_MS,
              ),
            )
            .where(
              OPEN_FIELD,
              "<=",
              admin.firestore.Timestamp.fromMillis(nowMs - n * DAY_MS),
            )
            .orderBy(OPEN_FIELD)
            .limit(PAGE_SIZE);
          if (cursor) q = q.startAfter(cursor);
          const snap = await q.get();
          if (snap.empty) break;

          for (let i = 0; i < snap.docs.length; i += CHUNK_SIZE) {
            const results = await Promise.allSettled(
              snap.docs.slice(i, i + CHUNK_SIZE).map(async (doc) => {
                const data = doc.data();
                const uid = doc.id;
                const lastOpen = data.lastAppOpenAt;
                if (
                  data.deleted === true ||
                  data.loggedIn === false ||
                  !(lastOpen instanceof admin.firestore.Timestamp)
                ) {
                  return false;
                }
                const step = winBackStepFor(
                  nowMs,
                  lastOpen.toMillis(),
                  completedState(data),
                );
                if (step !== n) return false;
                if (await marketingPushesOff(uid)) return false;

                const wall = n === 60 ? await wallForDay60() : undefined;
                let news: EarlyNews | undefined;
                if (n === EARLY_STEP) {
                  const walls = await wallsForEarlyStep();
                  if (walls.length === 0) return false;
                  const blocked = await db.collection(`usersv2/${uid}/blockedUsers`).get();
                  const planned = planEarlyNews(data.interestCategories, walls, lastOpen.toMillis(),
                    new Set(blocked.docs.map((creator) => creator.id)));
                  if (!planned) return false;
                  news = planned;
                }
                const copy = notificationCopyPayload(winBackCopy(n, tagsLine(news?.categoriesByNewWallCount ?? [])));
                const targets = [
                  ...(await userPushTokens(uid, data.fcmToken)).map(
                    ({token, nativeLocalization}) => ({
                      fcmTarget: {token},
                      nativeLocalization,
                    }),
                  ),
                ];
                // The query snapshot can age while preferences and tokens are read. Recheck
                // activity and dedupe state immediately before sending.
                const current = (await doc.ref.get()).data();
                if (
                  !current ||
                  current.deleted === true ||
                  current.loggedIn === false ||
                  current.appOpenTimezoneOffsetMinutes !== offset ||
                  !(
                    current.lastAppOpenAt instanceof admin.firestore.Timestamp
                  ) ||
                  current.lastAppOpenAt.toMillis() !== lastOpen.toMillis() ||
                  winBackStepFor(
                    nowMs,
                    lastOpen.toMillis(),
                    completedState(current),
                  ) !== n
                ) {
                  return false;
                }
                if (targets.length === 0) return false;
                let accepted = 0;
                let refused = 0;
                for (const {fcmTarget, nativeLocalization} of targets) {
                  const outcome = await sendNotificationWithOutcome({
                    ...copy,
                    data: {
                      route: destination(n),
                      ...feedFor(n),
                      ...topCategoryLink(news),
                      push_kind: "win_back",
                      step: String(n),
                      ...(wall?.wallId ? {wall_id: wall.wallId} : {}),
                    },
                    imageUrl: news?.imageUrl ?? wall?.imageUrl,
                    modifier: uid,
                    channelId: "recommendations",
                    scoreKind: "win_back",
                    pushOnly: true,
                    collapseKey: `win_back_${n}`,
                    fcmTarget,
                    nativeLocalization,
                  });
                  if (outcome === "sent") accepted += 1;
                  if (outcome === "failed") refused += 1;
                }
                if (accepted === 0) {
                  if (refused > 0) throw new Error("win-back push failed");
                  // Every token is gone: the person removed the app, so nothing failed.
                  uninstalled += 1;
                  return false;
                }
                await doc.ref.update({
                  winBack: {
                    step: n,
                    openAt: lastOpen,
                    sentAt: admin.firestore.FieldValue.serverTimestamp(),
                  },
                });
                return true;
              }),
            );
            for (const r of results) {
              if (r.status === "fulfilled") {
                if (r.value) sent += 1;
              } else {
                failed += 1;
                // As an argument, not a field: an Error in a field is logged as {}.
                logger.error("winBack: user failed.", r.reason);
              }
            }
          }

          if (snap.size < PAGE_SIZE) break;
          cursor = snap.docs[snap.docs.length - 1];
        }
      }
    }
    logger.info("sendWinBackPushes: done", {sent, uninstalled, failed, offsets});
  },
);
