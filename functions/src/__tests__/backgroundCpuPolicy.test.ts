import assert from "node:assert/strict";
import {test} from "node:test";
import {isDeepStrictEqual} from "node:util";
import {RESET_VALUE} from "firebase-functions/v2/options";
import {processCreatorStatsDailyQueueScheduled} from "../creatorStatsDaily";
import {sendFollowDigests} from "../followDigest";
import * as functions from "../index";
import {socialPublish} from "../social/jobs";
import {sendWallOfTheDayBuckets, wallOfTheDay} from "../wallOfTheDay";

test("creator stats queue keeps its full-CPU, five-minute schedule and at least one instance", () => {
  const endpoint = processCreatorStatsDailyQueueScheduled.__endpoint;
  assert.equal(endpoint.scheduleTrigger?.schedule, "every 5 minutes");
  assert.equal(endpoint.timeoutSeconds, 540);
  assert.equal(endpoint.scheduleTrigger?.retryConfig?.retryCount, 0);
  assert.ok(endpoint.cpu == null || Object.is(endpoint.cpu, RESET_VALUE) ||
    (typeof endpoint.cpu === "number" && endpoint.cpu >= 1));
  assert.ok(typeof endpoint.maxInstances === "number" && endpoint.maxInstances >= 1);
});

test("Wall of the Day picker and bucket sender both allocate 512 MiB for gallery generation", () => {
  assert.equal(wallOfTheDay.__endpoint.availableMemoryMb, 512);
  assert.equal(wallOfTheDay.__endpoint.timeoutSeconds, 180);
  assert.ok(wallOfTheDay.__endpoint.cpu == null || Object.is(wallOfTheDay.__endpoint.cpu, RESET_VALUE) ||
    (typeof wallOfTheDay.__endpoint.cpu === "number" && wallOfTheDay.__endpoint.cpu >= 1));

  assert.equal(sendWallOfTheDayBuckets.__endpoint.availableMemoryMb, 512);
  assert.equal(sendWallOfTheDayBuckets.__endpoint.cpu, "gcf_gen1");
  assert.equal(sendWallOfTheDayBuckets.__endpoint.timeoutSeconds, 540);

  assert.equal(socialPublish.__endpoint.availableMemoryMb, 512);
  assert.equal(socialPublish.__endpoint.cpu, "gcf_gen1");
  assert.equal(socialPublish.__endpoint.timeoutSeconds, 300);

  assert.equal(sendFollowDigests.__endpoint.cpu, "gcf_gen1");
  assert.equal(sendFollowDigests.__endpoint.timeoutSeconds, 540);
});

// Firestore is in the US, so these run next to it. A region change deploys a new function beside the old one:
// follow "Move a function to another region" in docs/features/backend-deploy.md before you edit this list.
test("only the background functions proven safe to move run in us-central1", () => {
  const usBackground = Object.entries(functions as unknown as Record<string, {__endpoint?: {
    region?: unknown; eventTrigger?: unknown; scheduleTrigger?: unknown}}>)
    .filter(([, fn]) => fn.__endpoint?.eventTrigger || fn.__endpoint?.scheduleTrigger)
    .filter(([, fn]) => !isDeepStrictEqual(fn.__endpoint?.region, ["asia-south1"]));
  for (const [name, fn] of usBackground) assert.deepEqual(fn.__endpoint?.region, ["us-central1"], name);
  assert.deepEqual(usBackground.map(([name]) => name).sort(), [
    "buildWebCatalog", "keepFunctionsAwake", "onCreatorStatsDailyWritten", "onFavouriteWritten", "onUserCreated", "placeTick",
    "processCreatorStatsDailyQueueScheduled", "projectUserProfile", "scheduleWeeklyChallenges",
    "settleCreatorFund", "sweepStalePhotoJobs",
  ]);
});
