import {logger} from "firebase-functions";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {US_REGION} from "./common";

/**
 * Functions that make someone wait and that often start cold. Each has its own container, and Cloud Run stops one
 * after about 15 quiet minutes. Before this list, 38% of these callable calls waited about 3 s instead of about 0.4 s.
 */
export const AWAKE_FUNCTIONS = [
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
  "wallpaperPreview",
] as const;

/**
 * Sends each function one OPTIONS request. Callables answer it as a CORS preflight, before the handler, and
 * wallpaperPreview refuses it with 405 before any work. Returns the names that did not answer.
 */
export async function wakeFunctions(projectId: string, names: readonly string[] = AWAKE_FUNCTIONS): Promise<string[]> {
  const awake = await Promise.all(names.map(async (name) => {
    try {
      const response = await fetch(`https://${US_REGION}-${projectId}.cloudfunctions.net/${name}`, {
        method: "OPTIONS",
        headers: {"Origin": "https://prismwalls.com", "Access-Control-Request-Method": "POST"},
        signal: AbortSignal.timeout(20_000),
      });
      return response.ok || response.status === 405;
    } catch {
      return false;
    }
  }));
  return names.filter((_, i) => !awake[i]);
}

export const keepFunctionsAwake = onSchedule(
  {schedule: "*/10 * * * *", region: US_REGION, timeZone: "UTC", retryCount: 0, timeoutSeconds: 60, cpu: "gcf_gen1"},
  async () => {
    if (process.env.FUNCTIONS_EMULATOR === "true") return;
    const failed = await wakeFunctions(process.env.GCLOUD_PROJECT ?? "");
    if (failed.length) logger.warn("keepFunctionsAwake: no answer", {failed});
  },
);
