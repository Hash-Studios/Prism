import {logger} from "firebase-functions";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {US_REGION} from "./common";

/**
 * Callables that make someone wait and that often start cold. Each has its own container, and Cloud Run stops one
 * after about 15 quiet minutes, so 38% of these calls paid about 3 s for a start instead of about 0.4 s.
 */
export const AWAKE_CALLABLES = [
  "awardCoins",
  "beginRewardedSession",
  "checkBadges",
  "claimDailyStreak",
  "claimUsername",
  "getRewardedSession",
  "listWeeklyChallenges",
  "openDailyChest",
  "progressQuest",
  "reconcileRankRewards",
  "recordWallpaperAction",
  "recordWallpaperView",
  "resolveOriginalAccess",
  "setFollow",
  "spendCoins",
  "syncSubscription",
] as const;

/** Sends each callable a CORS preflight. It reaches the container, and the handler never runs. Returns the failed names. */
export async function wakeCallables(projectId: string, names: readonly string[] = AWAKE_CALLABLES): Promise<string[]> {
  const awake = await Promise.all(names.map(async (name) => {
    try {
      const response = await fetch(`https://${US_REGION}-${projectId}.cloudfunctions.net/${name}`, {
        method: "OPTIONS",
        headers: {"Origin": "https://prismwalls.com", "Access-Control-Request-Method": "POST"},
        signal: AbortSignal.timeout(20_000),
      });
      return response.ok;
    } catch {
      return false;
    }
  }));
  return names.filter((_, i) => !awake[i]);
}

export const keepCallablesAwake = onSchedule(
  {schedule: "*/10 * * * *", region: US_REGION, timeZone: "UTC", retryCount: 0, timeoutSeconds: 60, cpu: "gcf_gen1"},
  async () => {
    const failed = await wakeCallables(process.env.GCLOUD_PROJECT ?? "");
    if (failed.length) logger.warn("keepCallablesAwake: no answer", {failed});
  },
);
