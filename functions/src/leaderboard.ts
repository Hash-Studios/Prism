import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {db, REGION, str} from "./common";
import {type EconomyConfig, loadEconomy, rankFor, weekKey} from "./economy";

const USERS = "usersv2";
const LEADERBOARDS = "leaderboards";
const TOP = 50;
// Extra rows so the board still holds 50 after deleted, nameless and new accounts are left out.
const CANDIDATES = 500;
// Nameless accounts are free to make, so they can fill a page. Read on until the board is full, up to 5,000 rows.
// ponytail: past that the board gets short. Then add a stored flag to query on.
const MAX_PAGES = 10;
const AUTH_BATCH = 100;
const MIN_ACCOUNT_AGE_MS = 7 * 86_400_000;

/** Overridable in tests. */
export const leaderboardIo = {
  /** Account creation time from Firebase Auth by uid. The client can write `usersv2.createdAt`, Auth it cannot. */
  async accountCreatedMs(uids: string[]): Promise<Map<string, number>> {
    const created = new Map<string, number>();
    for (let i = 0; i < uids.length; i += AUTH_BATCH) {
      const result = await admin.auth().getUsers(uids.slice(i, i + AUTH_BATCH).map((uid) => ({uid})));
      for (const user of result.users) created.set(user.uid, Date.parse(user.metadata.creationTime));
    }
    return created;
  },
};

export interface LeaderboardEntry {
  uid: string;
  name: string;
  username: string;
  photo: string;
  xp: number;
  frame: string | null;
  rank: string;
  premium: boolean;
}

/**
 * Entries for the top 50 users, in the order given. Deleted users and accounts under 7 days old are left out; an
 * account with no creation time in `createdMs` counts as too new.
 */
export function leaderboardEntries(
  docs: Array<{id: string; data: admin.firestore.DocumentData}>,
  createdMs: Map<string, number>,
  config: EconomyConfig,
  nowMs: number,
): LeaderboardEntry[] {
  return docs
    .filter(({id, data}) => {
      const created = createdMs.get(id);
      return data.deleted !== true && data.nameless !== true && created !== undefined && Number.isFinite(created) &&
        nowMs - created >= MIN_ACCOUNT_AGE_MS;
    })
    .slice(0, TOP)
    .map(({id, data}) => {
      const xp = typeof data.xpWeek?.xp === "number" ? Math.trunc(data.xpWeek.xp) : 0;
      return {
        uid: id,
        name: str(data.name),
        username: str(data.username),
        photo: str(data.profilePhoto),
        xp,
        frame: str(data.cosmetics?.frame) || null,
        rank: rankFor(typeof data.xp === "number" ? data.xp : xp, config).id,
        premium: data.premium === true,
      };
    });
}

export async function runSnapshotLeaderboard(nowMs: number): Promise<void> {
  const key = weekKey(nowMs);
  const config = await loadEconomy(nowMs);
  const query = db.collection(USERS)
    .where("xpWeek.weekKey", "==", key)
    .orderBy("xpWeek.xp", "desc")
    .limit(CANDIDATES);
  const docs: Array<{id: string; data: admin.firestore.DocumentData}> = [];
  const createdMs = new Map<string, number>();
  let entries: LeaderboardEntry[] = [];
  let last: admin.firestore.QueryDocumentSnapshot | undefined;
  for (let page = 0; page < MAX_PAGES; page++) {
    const snap = await (last ? query.startAfter(last) : query).get();
    const rows = snap.docs.map((doc) => ({id: doc.id, data: doc.data()}));
    docs.push(...rows);
    const asked = await leaderboardIo.accountCreatedMs(
      rows.filter((d) => d.data.deleted !== true && d.data.nameless !== true).map((d) => d.id));
    for (const [uid, created] of asked) createdMs.set(uid, created);
    entries = leaderboardEntries(docs, createdMs, config, nowMs);
    if (entries.length >= TOP || snap.docs.length < CANDIDATES) break;
    last = snap.docs[snap.docs.length - 1];
  }
  const board = {weekKey: key, updatedAt: admin.firestore.Timestamp.fromMillis(nowMs), entries};
  await db.collection(LEADERBOARDS).doc(key).set(board);
  await db.collection(LEADERBOARDS).doc("current").set(board);
  logger.info("snapshotLeaderboard: updated.", {weekKey: key, entries: entries.length});
}

/** Every 3 hours: the top 50 users by XP this week, in `leaderboards/{weekKey}` and `leaderboards/current`. */
export const snapshotLeaderboard = onSchedule(
  {schedule: "0 */3 * * *", timeZone: "UTC", region: REGION, retryCount: 1, timeoutSeconds: 180, cpu: "gcf_gen1"},
  async () => {
    await runSnapshotLeaderboard(Date.now());
  },
);
