import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {coinTransactionDoc, db, int, CALLABLE_REGIONS} from "./common";
import {grantXp, loadEconomy, xpReceipt} from "./economy";
import {placeIo} from "./place";
import {inventoryOwned, rankRewardsFor} from "./rankRewards";

const USERS = "usersv2";
const COOLDOWN_MS = 60_000;
const DAY_MS = 86_400_000;
const DEFAULT_PROFILE_PHOTO = "https://firebasestorage.googleapis.com/v0/b/prism-wallpapers.appspot.com/o/" +
  "Replacement%20Thumbnails%2Fpost%20bg.png?alt=media&token=d708b5e3-a7ee-421b-beae-3b10946678c4";

interface BadgeDef {
  id: string;
  name: string;
  description: string;
  /** Coins only for badges backed by server-owned data, so client-written data cannot farm them. */
  coins: number;
  xp: number;
}

export const BADGES: readonly BadgeDef[] = [
  {id: "challenge_winner", name: "Challenge Winner", description: "Win a weekly challenge", coins: 0, xp: 0},
  {id: "week_warrior", name: "Week Warrior", description: "Reach a 7 day streak", coins: 25, xp: 25},
  {id: "streak_master", name: "Streak Master", description: "Reach a 28 day streak", coins: 100, xp: 100},
  {id: "creator", name: "Creator", description: "Get a wallpaper approved", coins: 50, xp: 0},
  {id: "ai_artist", name: "AI Artist", description: "Generate 10 AI wallpapers", coins: 30, xp: 30},
  {id: "prism_veteran", name: "Prism Veteran", description: "Use Prism for 30 days and reach a 7 day streak", coins: 75, xp: 75},
  {id: "collector", name: "Collector", description: "Favourite 10 wallpapers", coins: 0, xp: 0},
  {id: "art_curator", name: "Art Curator", description: "Favourite 50 wallpapers", coins: 0, xp: 0},
  {id: "social_butterfly", name: "Social Butterfly", description: "Follow 10 creators", coins: 0, xp: 0},
  {id: "profile_complete", name: "Profile Complete", description: "Add a photo, username, bio and a link", coins: 0, xp: 0},
  {id: "pixel_artist", name: "Pixel Artist", description: "Place a pixel on Prism Place", coins: 0, xp: 0},
];

export interface BadgeFacts {
  streakBest: number;
  approvedWalls: number;
  aiSpends: number;
  accountAgeDays: number;
  favourites: number;
  following: number;
  profileComplete: boolean;
  placePixels: number;
}

/** Badge ids the facts qualify for. Pure, so every threshold is unit-tested. */
export function evaluateBadges(f: BadgeFacts): string[] {
  const checks: Record<string, boolean> = {
    week_warrior: f.streakBest >= 7,
    streak_master: f.streakBest >= 28,
    creator: f.approvedWalls >= 1,
    ai_artist: f.aiSpends >= 10,
    prism_veteran: f.accountAgeDays >= 30 && f.streakBest >= 7,
    collector: f.favourites >= 10,
    art_curator: f.favourites >= 50,
    social_butterfly: f.following >= 10,
    profile_complete: f.profileComplete,
    pixel_artist: f.placePixels >= 1,
  };
  return BADGES.filter((b) => checks[b.id]).map((b) => b.id);
}

export function isProfileComplete(data: admin.firestore.DocumentData): boolean {
  const text = (v: unknown) => typeof v === "string" && v.trim().length > 0;
  const photo = typeof data.profilePhoto === "string" ? data.profilePhoto.trim() : "";
  const links = data.links && typeof data.links === "object" ? Object.values(data.links) : [];
  return photo.length > 0 && photo !== DEFAULT_PROFILE_PHOTO && text(data.username) && text(data.bio) && links.some(text);
}

/** Overridable in tests. Auth creation time is server-owned, unlike `usersv2.createdAt`, which owners may edit. */
export const badgeIo = {
  async accountCreatedMs(uid: string): Promise<number> {
    const created = (await admin.auth().getUser(uid)).metadata.creationTime;
    return Date.parse(created);
  },
};

async function countUpTo(query: admin.firestore.Query, limit: number): Promise<number> {
  const snap = await query.limit(limit).count().get();
  return snap.data().count;
}

/** A spend can still be refunded for a while, so only count AI spends older than any refund window. */
export const AI_SPEND_SETTLE_MS = 60 * 60 * 1000;

/** Pure: how many ledger timestamps are settled at [nowMs]. */
export function settledCount(createdAtMs: number[], nowMs: number): number {
  return createdAtMs.filter((ms) => Number.isFinite(ms) && nowMs - ms >= AI_SPEND_SETTLE_MS).length;
}

async function countSettledAiSpends(uid: string, nowMs: number): Promise<number> {
  // ponytail: reads up to 40 recent rows with equality filters only (no composite index); a heavy AI user who
  // spent 40+ in the last hour waits an hour for the badge.
  const snap = await db.collection("coinTransactions").where("userId", "==", uid).where("action", "==", "aiGeneration")
    .where("type", "==", "debit").where("status", "==", "completed").limit(40).get();
  const times = snap.docs.map((d) => {
    const at = d.get("createdAt");
    return at instanceof admin.firestore.Timestamp ? at.toMillis() : Number.NaN;
  });
  return settledCount(times, nowMs);
}

/** Place is behind a Remote Config flag; with it off nobody can have placed, so skip the lookup. */
async function countPlacePixels(uid: string): Promise<number> {
  if (!(await placeIo.enabled())) return 0;
  return countUpTo(db.collection("placeUsers").where("uid", "==", uid), 1);
}

async function gatherFacts(
  uid: string, data: admin.firestore.DocumentData, owned: Set<string>, nowMs: number,
): Promise<BadgeFacts> {
  const need = (...ids: string[]) => ids.some((id) => !owned.has(id));
  const state = data.coinState && typeof data.coinState === "object" ? data.coinState : {};
  const streakBest = Math.max(int(state.streakBest, 0), int(state.streakCount, 0));
  const [approvedWalls, aiSpends, favourites, createdMs, placePixels] = await Promise.all([
    // Only the server sets creatorUid. An email is no proof of ownership: anyone can sign up with one they do not own.
    need("creator") ?
      countUpTo(db.collection("walls").where("creatorUid", "==", uid).where("review", "==", true), 1) : 0,
    need("ai_artist") ? countSettledAiSpends(uid, nowMs) : 0,
    need("collector", "art_curator") ? countUpTo(db.collection(`${USERS}/${uid}/images`), 50) : 0,
    need("prism_veteran") && streakBest >= 7 ? badgeIo.accountCreatedMs(uid) : nowMs,
    need("pixel_artist") ? countPlacePixels(uid) : 0,
  ]);
  return {
    streakBest,
    approvedWalls,
    aiSpends,
    accountAgeDays: Math.floor((nowMs - createdMs) / DAY_MS),
    favourites,
    following: Array.isArray(data.following) ? data.following.length : 0,
    profileComplete: isProfileComplete(data),
    placePixels,
  };
}

function ownedIds(badges: unknown): Set<string> {
  const list = Array.isArray(badges) ? badges : [];
  return new Set(list.map((b) => (b as {id?: unknown})?.id).filter((id): id is string => typeof id === "string"));
}

function compactBadge(raw: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(raw)) {
    if ((key === "imageUrl" || key === "color" || key === "url") && value === "") continue;
    out[key] = value;
  }
  return out;
}

function compactBadges(list: unknown): Record<string, unknown>[] {
  if (!Array.isArray(list)) return [];
  return list
    .filter((entry): entry is Record<string, unknown> => typeof entry === "object" && entry !== null)
    .map(compactBadge);
}

function matchesKnownBadges(badges: unknown, rawIfBadgeIds: unknown): boolean {
  if (!Array.isArray(rawIfBadgeIds) || rawIfBadgeIds.some((v) => typeof v !== "string")) return false;
  const serverIds = [...ownedIds(badges)].sort();
  const clientIds = [...new Set(rawIfBadgeIds as string[])].sort();
  return serverIds.length === clientIds.length && serverIds.every((id, i) => id === clientIds[i]);
}

type BadgeCheckResponse = ReturnType<typeof xpReceipt> & {
  newBadges: {id: string; coins: number}[];
  badges?: Record<string, unknown>[];
  unchanged?: boolean;
  currentBalance: number;
};

export const checkBadges = onCall(
  {region: CALLABLE_REGIONS, cors: true, maxInstances: 2},
  async (request: CallableRequest<unknown>): Promise<BadgeCheckResponse> => {
    const uid = request.auth?.uid?.trim() ?? "";
    if (!uid) throw new HttpsError("unauthenticated", "Sign in to earn badges.");
    const rawIfBadgeIds =
      typeof request.data === "object" && request.data !== null ?
        (request.data as Record<string, unknown>).ifBadgeIds : undefined;
    const userRef = db.collection(USERS).doc(uid);
    const rateRef = db.collection("badgeCheckRate").doc(uid);
    const nowMs = Date.now();
    const cooling = (snap: admin.firestore.DocumentSnapshot) => nowMs - int(snap.data()?.lastAt, 0) < COOLDOWN_MS;
    let existing: admin.firestore.DocumentData = {};
    let isCooling = false;
    await db.runTransaction(async (tx) => {
      const [userTx, rateTx] = await Promise.all([tx.get(userRef), tx.get(rateRef)]);
      if (!userTx.exists) throw new HttpsError("not-found", "User profile was not found.");
      existing = userTx.data() ?? {};
      isCooling = cooling(rateTx);
      if (!isCooling) tx.set(rateRef, {lastAt: nowMs});
    });

    const unchangedReply = (data: admin.firestore.DocumentData): BadgeCheckResponse => {
      const base = {
        newBadges: [] as {id: string; coins: number}[],
        currentBalance: int(data.coins, 0),
        ...xpReceipt(data, nowMs),
      };
      if (matchesKnownBadges(data.badges, rawIfBadgeIds)) {
        return {...base, unchanged: true};
      }
      return {...base, badges: compactBadges(data.badges)};
    };
    if (isCooling) return unchangedReply(existing);

    const facts = await gatherFacts(uid, existing, ownedIds(existing.badges), nowMs);
    const lateCreatedMs = facts.streakBest < 7 && !ownedIds(existing.badges).has("prism_veteran") ?
      badgeIo.accountCreatedMs(uid).catch((error) => {
        logger.warn("badges: account creation lookup failed", {uid, error});
        return null;
      }) : null;
    const [config, createdMs] = await Promise.all([loadEconomy(), lateCreatedMs]);

    let response: BadgeCheckResponse = unchangedReply(existing);
    const privateRef = userRef.collection("private").doc("economy");
    await db.runTransaction(async (tx) => {
      const [userTx, privateSnap] = await Promise.all([tx.get(userRef), tx.get(privateRef)]);
      if (!userTx.exists) throw new HttpsError("not-found", "User profile was not found.");
      const data = userTx.data() ?? {};
      const badges: Record<string, unknown>[] = Array.isArray(data.badges) ? [...data.badges] : [];
      const previous = int(data.coins, 0);
      const state = data.coinState && typeof data.coinState === "object" ? data.coinState : {};
      const streakBest = Math.max(int(state.streakBest, 0), int(state.streakCount, 0));
      response = unchangedReply(data);

      const owned = ownedIds(badges);
      const accountAgeDays = createdMs !== null && facts.streakBest < 7 && streakBest >= 7 && !owned.has("prism_veteran") ?
        Math.floor((nowMs - createdMs) / DAY_MS) : facts.accountAgeDays;
      const earned = evaluateBadges({...facts, streakBest, accountAgeDays});
      const fresh = BADGES.filter((b) => earned.includes(b.id) && !owned.has(b.id));
      if (fresh.length === 0) return;

      const at = admin.firestore.Timestamp.now();
      let balance = previous;
      for (const b of fresh) {
        badges.push({
          id: b.id, name: b.name, description: b.description, awardedAt: at.toDate().toISOString(),
          imageUrl: "", color: "", url: "",
        });
        if (b.coins <= 0) continue;
        const txId = `ctx_badgeReward_${uid}_${b.id}`;
        tx.set(db.collection("coinTransactions").doc(txId), coinTransactionDoc({
          id: txId,
          userId: uid,
          at,
          delta: b.coins,
          balanceBefore: balance,
          action: "badgeReward",
          description: `${b.name} badge`,
          sourceTag: "badges.check.callable",
          reason: `badge_${b.id}`,
        }));
        balance += b.coins;
      }
      const xpAwarded = fresh.reduce((sum, b) => sum + b.xp, 0);
      const nextXp = xpAwarded > 0 ? grantXp(data, xpAwarded, nowMs) : null;
      tx.update(userRef, {badges, ...(balance !== previous ? {coins: balance} : {}), ...nextXp});
      if (nextXp) {
        const privateData = privateSnap.data() ?? {};
        const rewards = rankRewardsFor(nextXp.xp, inventoryOwned(privateData), config, nowMs);
        if (rewards.added.length > 0) {
          tx.set(privateRef, {rev: int(privateData.rev, 0) + 1, inventory: {owned: rewards.owned}}, {merge: true});
        }
      }
      response = {
        newBadges: fresh.map((b) => ({id: b.id, coins: b.coins})),
        badges: compactBadges(badges),
        currentBalance: balance,
        ...xpReceipt(nextXp ?? data, nowMs, xpAwarded),
      };
    });
    return response;
  },
);
