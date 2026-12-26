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

const PROJECT_ID_RE = /^[a-z0-9-]+$/i;

export function resolveProjectId(env: NodeJS.ProcessEnv = process.env): string {
  const direct = env.GCLOUD_PROJECT?.trim() || env.GOOGLE_CLOUD_PROJECT?.trim() || "";
  if (direct) return direct;
  try {
    const parsed = JSON.parse(env.FIREBASE_CONFIG ?? "{}") as {projectId?: unknown};
    return typeof parsed.projectId === "string" ? parsed.projectId.trim() : "";
  } catch {
    return "";
  }
}

/** Sends each callable a CORS preflight. It reaches the container, and the handler never runs. Returns the failed names. */
export async function wakeCallables(projectId: string, names: readonly string[] = AWAKE_CALLABLES): Promise<string[]> {
  const id = projectId.trim();
  if (!PROJECT_ID_RE.test(id)) return [...names];
  const awake = await Promise.all(names.map(async (name) => {
    try {
      const response = await fetch(`https://${US_REGION}-${id}.cloudfunctions.net/${name}`, {
        method: "OPTIONS",
        headers: {"Origin": "https://prismwalls.com", "Access-Control-Request-Method": "POST"},
        signal: AbortSignal.timeout(20_000),
      });
      await response.body?.cancel();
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
    if (process.env.FUNCTIONS_EMULATOR === "true") return;
    const projectId = resolveProjectId();
    if (!projectId) {
      logger.warn("keepCallablesAwake: missing project id");
      return;
    }
    const failed = await wakeCallables(projectId);
    if (failed.length) logger.warn("keepCallablesAwake: no answer", {failed});
  },
);
