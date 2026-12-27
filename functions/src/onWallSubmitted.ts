import * as admin from "firebase-admin";
import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {logger} from "firebase-functions/v2";
import {defineSecret} from "firebase-functions/params";
import {parseAiSource, saveAiGenerationReceipt} from "./aiWallSource";
import {getAdminEmails} from "./adminConfig";
import {emailHash, sendToUserByEmail} from "./notificationHelper";
import {db, findUserByEmail, REGION, str, utcDateString} from "./common";
import {isPendingWall} from "./reviewLiveActivity";
import {STUDIO_ACCOUNT} from "./studio/account";
import {isStudioWall} from "./studio/isStudioWall";
import {notificationCopyPayload} from "./notificationCatalog";
import {authorOf, authorUpdate} from "./wallAuthor";
import {keepRemixOf, removeRemixOfIfUnchanged} from "./wallRemix";
import {sanitizeResubmitOf} from "./wallResubmissions";
import {sanitizeSubmissionText} from "./wallSubmissionSafety";
import {checkSubmittedVariantOf} from "./wallVariants";
import {isLiveWall, verifyLiveWall} from "./wallLive";
import {parseFileReference, proveStillWallUpload, type FileReference} from "./completedWallUpload";
import {r2Secrets} from "./r2Storage";
import {verifiedUidForEmail} from "./authoredContentUid";
import {HttpsError} from "firebase-functions/v2/https";

const GITHUB_RAW_HOST = "raw.githubusercontent.com";
const studioSecret = defineSecret("STUDIO_SECRET");
const githubToken = defineSecret("GH_TOKEN");

/** True when `url` is a https link on the GitHub raw host, where every upload of the app is served. */
export function isGithubRawUrl(url: unknown): boolean {
  try {
    const parsed = new URL(String(url));
    return parsed.protocol === "https:" && parsed.hostname === GITHUB_RAW_HOST;
  } catch {
    return false;
  }
}

/**
 * Fills `by` and `userPhoto` of a new wall from the owner's profile, because the client writes both. Logs, but does
 * not reject, an image link outside the GitHub raw host. Copies the Worker record of a user AI wall to a server-only
 * receipt, so the approval trigger can prove its owner after the record expires. Removes a `remixOf` that does not name
 * an approved AI original (see keepRemixOf), and a `variantOf` that fails a colourway check
 * (see checkSubmittedVariantOf). Then notifies the admins in `config/adminNotifications` when a premium
 * user submits a wall (walls start with review=false). Free walls reach the admins through sendReviewQueueSummary.
 */
export const onWallSubmitted = onDocumentCreated(
  {
    document: "walls/{wallId}",
    region: REGION,
    secrets: [studioSecret, githubToken, ...r2Secrets],
    timeoutSeconds: 120,
    memory: "512MiB",
    concurrency: 1,
    retry: true,
  },
  async (event) => {
    const data = event.data?.data();
    if (!data) {
      return;
    }

    const wallId = event.params.wallId;
    if (event.data) {
      await sanitizeResubmitOf(event.data);
      if (await sanitizeSubmissionText(event.data)) logger.warn("onWallSubmitted: cleared rejected metadata text.", {wallId});
    }
    if (data.remixOf !== undefined && event.data) {
      try {
        if (!(await keepRemixOf(wallId, data)) && await removeRemixOfIfUnchanged(event.data, data.remixOf)) {
          logger.info("onWallSubmitted: removed an unverified remixOf.", {wallId});
        }
      } catch (err) {
        // onWallRemixWritten checks the link again before it credits anything.
        logger.warn("onWallSubmitted: remixOf check failed.", {wallId, err});
      }
    }
    if (data.variantOf !== undefined && event.data) {
      try {
        const dropped = await checkSubmittedVariantOf(event.data);
        if (dropped) logger.info("onWallSubmitted: removed a variantOf that failed a check.", {wallId, reason: dropped});
      } catch (err) {
        // onWallVariantWritten checks the link again on approval.
        logger.warn("onWallSubmitted: variantOf check failed.", {wallId, err});
      }
    }
    if (await isStudioWall(wallId, data)) {
      logger.info(
        "onWallSubmitted: Prism Studio wall, no owner sync or admin push.",
        {wallId},
      );
      return;
    }
    const artistEmail = str(data.email);
    if (isLiveWall(data) && event.data) {
      try {
        const ownerUid = artistEmail ? await verifiedUidForEmail(artistEmail) : null;
        await verifyLiveWall(event.data, ownerUid);
      } catch (err) {
        logger.warn("onWallSubmitted: live wall check failed.", {wallId, err});
        throw err;
      }
    }
    const wallTitle = str(data.title) || "Untitled";

    const aiSource = parseAiSource(data);
    if (aiSource) {
      try {
        if (!(await saveAiGenerationReceipt(db, aiSource.generationId))) {
          logger.warn("onWallSubmitted: AI wall has no Worker record; no receipt.", {wallId});
        }
      } catch (err) {
        logger.warn("onWallSubmitted: AI generation receipt failed.", {wallId, err});
      }
    }

    if (!isLiveWall(data) && !aiSource && event.data) {
      try {
        await bindStillWallImages(event.data, artistEmail);
      } catch (err) {
        logger.warn("onWallSubmitted: still wall proof failed.", {wallId, err});
        throw err;
      }
    }

    const wallThumb = str((await event.data?.ref.get())?.data()?.wallpaper_thumb);

    let artistName = str(data.by) || "A user";
    let isPremium = true;
    if (artistEmail) {
      try {
        const user = await findUserByEmail(artistEmail);
        if (user) {
          isPremium = user.data().premium === true;
          artistName =
            (await syncOwnerFields(event.data?.ref, data, user.data())) ||
            artistName;
        }
      } catch (err) {
        logger.warn(
          "onWallSubmitted: owner lookup failed; notifying for review.",
          {
            wallId,
            artistHash: emailHash(artistEmail),
            err,
          },
        );
      }
    }
    if (!isPremium) return;

    const adminEmails = await getAdminEmails();
    if (adminEmails.length === 0) {
      logger.warn(
        "onWallSubmitted: no admin emails configured in config/adminNotifications.",
      );
      return;
    }

    for (const adminEmail of adminEmails) {
      await sendToUserByEmail(
        {
          ...notificationCopyPayload({
            kind: "wallSubmittedForReview",
            artistName,
            artistEmail,
          }),
          data: {route: "wall", wall_id: wallId},
          imageUrl: wallThumb || undefined,
          modifier: adminEmail,
          channelId: "posts",
          scoreKind: "moderation",
          // This trigger retries, so each wall keeps one inbox entry per admin.
          docId: `wall_submitted_${wallId}`,
        },
        adminEmail,
      );
    }

    logger.info("onWallSubmitted: admin notifications sent.", {
      wallId,
      artistHash: emailHash(artistEmail),
      wallTitle,
      adminCount: adminEmails.length,
    });
  },
);

const DAY_MS = 24 * 60 * 60 * 1000;

/** Once a day, tells each admin how many creator walls wait for review. Sends nothing when the queue is empty. */
export const sendReviewQueueSummary = onSchedule(
  {schedule: "30 4 * * *", timeZone: "UTC", region: REGION, retryCount: 1, cpu: "gcf_gen1"},
  async () => {
    const walls = await db.collection("walls").where("review", "==", false)
      .select("review", "email", "createdAt", "dropWeek", "releaseAt", "releaseApprovedAt", "publishedAt", "heldAt").get();
    const waiting = walls.docs.map((doc) => doc.data())
      .filter((wall) => isPendingWall(wall) && str(wall.email) !== STUDIO_ACCOUNT.email);
    if (waiting.length === 0) return;
    const nowMs = Date.now();
    // A wall that reports took back to review waits since that hold, not since its upload.
    const since = (wall: admin.firestore.DocumentData) => Math.max(...[wall.createdAt, wall.heldAt].map((at) =>
      at instanceof admin.firestore.Timestamp ? at.toMillis() : 0)) || nowMs;
    const oldestMs = Math.min(...waiting.map(since));
    const copy = notificationCopyPayload({kind: "reviewQueueWaiting", wallCount: waiting.length,
      oldestDays: Math.floor((nowMs - oldestMs) / DAY_MS)});
    for (const adminEmail of await getAdminEmails()) {
      const docId = `review_queue_${utcDateString(new Date(nowMs))}_${emailHash(adminEmail)}`;
      // A retried run skips the admins that already have today's summary.
      if ((await db.collection("notifications").doc(docId).get()).exists) continue;
      // No scoreKind: a "moderation" push hides its text, and this one holds only a count.
      await sendToUserByEmail({
        ...copy,
        data: {route: "/admin-review", notification_kind: "review_queue"},
        modifier: adminEmail,
        channelId: "moderation",
        collapseKey: "review_queue",
        docId,
      }, adminEmail);
    }
    logger.info("sendReviewQueueSummary: sent.", {waiting: waiting.length});
  },
);

function stillFile(data: admin.firestore.DocumentData, role: "original" | "thumbnail"):
  {file: FileReference; url: string} | null {
  const original = role === "original";
  const path = str(data[original ? "wallpaper_path" : "thumb_path"]);
  const sha = str(data[original ? "wallpaper_sha" : "thumb_sha"]);
  const url = str(data[original ? "wallpaper_url" : "wallpaper_thumb"]);
  const rawKind = data[original ? "wallpaper_source_kind" : "thumb_source_kind"];
  const sourceKind = rawKind === "owned" || rawKind === "github" ? rawKind : url === "" ? "owned" : "github";
  if (!path || !sha) return null;
  try {
    return {file: parseFileReference({path, sha, sourceKind}), url};
  } catch {
    return null;
  }
}

function clearStillRole(role: "original" | "thumbnail"): Record<string, unknown> {
  return role === "original" ?
    {wallpaper_url: "", wallpaper_path: "", wallpaper_sha: "",
      wallpaper_source_kind: admin.firestore.FieldValue.delete()} :
    {wallpaper_thumb: "", thumb_path: "", thumb_sha: "",
      thumb_source_kind: admin.firestore.FieldValue.delete()};
}

/** Strips still-wall image fields that are not a caller-owned completed upload. */
async function bindStillWallImages(snapshot: admin.firestore.QueryDocumentSnapshot, artistEmail: string): Promise<void> {
  const repo = process.env.GH_REPO_WALLS?.trim();
  const owner = process.env.GH_USERNAME?.trim();
  const ownerUid = repo && owner && artistEmail ? await verifiedUidForEmail(artistEmail) : null;
  await db.runTransaction(async (tx) => {
    const currentSnapshot = await tx.get(snapshot.ref);
    const current = currentSnapshot.data();
    if (!current || !currentSnapshot.createTime?.isEqual(snapshot.createTime) || current.originalProtected === true) return;
    if (!repo || !owner) {
      logger.warn("onWallSubmitted: still upload proof is not configured; unproven images stripped.",
        {wallId: snapshot.id});
      tx.update(snapshot.ref, {...clearStillRole("original"), ...clearStillRole("thumbnail")});
      return;
    }
    const updates: Record<string, unknown> = {};
    for (const role of ["original", "thumbnail"] as const) {
      const parsed = stillFile(current, role);
      const urlField = role === "original" ? "wallpaper_url" : "wallpaper_thumb";
      try {
        if (!ownerUid || !parsed) throw new HttpsError("failed-precondition", "Completed upload proof is unavailable.");
        const proven = await proveStillWallUpload(tx, ownerUid, parsed.file, role);
        if (proven.url !== parsed.url) {
          throw new HttpsError("failed-precondition", "Completed upload proof is unavailable.");
        }
      } catch (error) {
        if (error instanceof HttpsError && error.code === "failed-precondition") {
          logger.warn("onWallSubmitted: unproven still image stripped.", {wallId: snapshot.id, field: urlField});
          Object.assign(updates, clearStillRole(role));
          continue;
        }
        throw error;
      }
    }
    if (Object.keys(updates).length > 0) tx.update(snapshot.ref, updates);
  });
}

/** Writes the owner's name and photo to the wall. Returns the name to show. */
async function syncOwnerFields(
  ref: admin.firestore.DocumentReference | undefined,
  wall: admin.firestore.DocumentData,
  owner: admin.firestore.DocumentData,
): Promise<string> {
  const update = authorUpdate(wall, owner);
  if (ref && Object.keys(update).length > 0) await ref.update(update);
  return authorOf(owner).by;
}
