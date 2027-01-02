import {onSchedule} from "firebase-functions/v2/scheduler";
import {US_REGION} from "./common";
import {r2Secrets} from "./r2Storage";
import {publishedChallengeAwardNeedsRefresh, runChallengeLifecycle} from "./weeklyChallenges";
import {pickWallOfTheDay} from "./wallOfTheDay";

export async function refreshPublishedChallengeAward(now: number): Promise<void> {
  if (await publishedChallengeAwardNeedsRefresh(now)) await pickWallOfTheDay(now);
}

export async function runChallengeSchedule(slot: number, now?: number): Promise<void> {
  await runChallengeLifecycle(slot, refreshPublishedChallengeAward, now);
}

// A refresh runs the wall of the day picker (47 s at most so far). From 19:00 to 21:00 UTC it then pushes to two time
// zones, and each refused push waits up to 75 s. Keep this at or under the 5 minute claim leases.
export const scheduleWeeklyChallenges = onSchedule({schedule: "*/15 * * * *", timeZone: "UTC", region: US_REGION,
  memory: "512MiB", timeoutSeconds: 300, retryCount: 3, secrets: r2Secrets}, async (event) => runChallengeSchedule(Date.parse(event.scheduleTime)));
