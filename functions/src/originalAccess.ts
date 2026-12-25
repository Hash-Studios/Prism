import * as admin from "firebase-admin";
import {createHash} from "node:crypto";
import {onCall, HttpsError, type CallableRequest} from "firebase-functions/v2/https";
import {coinTransactionDoc, db, int, CALLABLE_REGIONS} from "./common";
import {creatorPriceOf, unlockGrants, unlockRef} from "./creatorWalls";
import {loadEconomy, type EconomyConfig} from "./economy";
import {parseCollectionList} from "./wallEligibility";
import {checkStoredUploadRegistry, ownedThumbnailUrl, signOriginalDelivery, stored, type StoredUpload}
  from "./ownedAssetDelivery";
import {R2Storage, r2Secrets} from "./r2Storage";
import {checkDesktopCompanion, DESKTOP_COMPANIONS} from "./studio/desktop";

type Action = "download" | "set" | "edit" | "live";
type Delivery = {url: string; expiresAt: number; objectId: string};
type Input = {assetId?: unknown; action?: unknown; assets?: unknown; requestId?: unknown; mode?: unknown; maxCoins?: unknown;
  variant?: unknown};

function priceOriginal(isPremium: boolean, action: Action, data: admin.firestore.DocumentData,
  privateData: admin.firestore.DocumentData, economy: EconomyConfig) {
  const grace = Math.max(0, int(privateData.graceDownloadsUsed));
  let basis = "coins";
  let cost = isPremium ? economy.spend.premiumWallpaperDownload : economy.spend.wallpaperDownload;
  if (data.premium === true) {
    basis = "pro"; cost = 0;
  } else if (isPremium && int(privateData.passes?.premiumPassUntil) > Date.now()) {
    basis = "pass"; cost = 0;
  } else if (!isPremium && (action === "download" || action === "set") &&
      grace < economy.award.graceDownloads) {
    basis = "grace"; cost = 0;
  } else if (cost === 0) basis = "free";
  return {basis, cost, grace};
}

export const originalAccessDelivery = {
  sign: async (assetId: string): Promise<Delivery> => {
    try {
      return await signOriginalDelivery(assetId);
    } catch {
      throw new HttpsError("unavailable", "Original delivery is unavailable. Retry with the same requestId.");
    }
  },
  /** The 2560x1600 desktop companion. Its objectId is the original's SHA-256, which the manifest pins. */
  signDesktop: async (assetId: string): Promise<Delivery> => {
    try {
      const [walls, companionSnap] = await Promise.all([
        db.collection("walls").where("id", "==", assetId).limit(2).get(),
        db.collection(DESKTOP_COMPANIONS).doc(assetId).get(),
      ]);
      if (walls.size !== 1) throw new Error("Desktop companion unavailable");
      const {original} = checkDesktopCompanion(assetId, walls.docs[0].data(), companionSnap.data());
      const metadata = await new R2Storage().head("private", original.object);
      if (!metadata || metadata.sha256 !== original.sha256 || metadata.size !== original.bytes) {
        throw new Error("Desktop companion storage mismatch");
      }
      const expiresAt = Date.now() + 120000;
      return {url: new R2Storage().presignGet(original.object, new Date(expiresAt)), expiresAt, objectId: original.sha256};
    } catch {
      throw new HttpsError("unavailable", "Desktop delivery is unavailable. Retry with the same requestId.");
    }
  },
};

const CLASSIFICATION_CACHE_MS = 60_000;
let classificationCache: {at: number; value: Promise<string[]>} | undefined;

export function resetClassificationCache(): void {
  classificationCache = undefined;
}

/** The premium collection list, cached for a minute per instance like the economy config. Failures are not cached. */
export function classification(nowMs = Date.now()): Promise<string[]> {
  if (classificationCache && nowMs - classificationCache.at < CLASSIFICATION_CACHE_MS) return classificationCache.value;
  const entry = {at: nowMs, value: fetchClassification()};
  classificationCache = entry;
  entry.value.catch(() => {
    if (classificationCache === entry) classificationCache = undefined;
  });
  return entry.value;
}

async function fetchClassification(): Promise<string[]> {
  try {
    const template = await admin.remoteConfig().getTemplate();
    const parameter = template.parameters?.premiumCollections;
    if (Object.keys(parameter?.conditionalValues ?? {}).length > 0) throw new Error("conditional classification");
    const value = parameter?.defaultValue as {value?: unknown} | undefined;
    if (typeof value?.value !== "string" || !value.value.trim()) throw new Error("missing classification");
    if (value.value.trim().startsWith("[")) {
      const parsed: unknown = JSON.parse(value.value);
      if (!Array.isArray(parsed) || parsed.some((entry: unknown) => typeof entry !== "string")) {
        throw new Error("invalid classification");
      }
    }
    return parseCollectionList(value.value);
  } catch {
    throw new HttpsError("unavailable", "Original access classification is unavailable.");
  }
}

export const resolveOriginalAccess = onCall({region: CALLABLE_REGIONS, cors: true, secrets: r2Secrets},
  async (request: CallableRequest<Input>) => {
    const uid = request.auth?.uid;
    if (!uid || request.auth?.token.firebase?.sign_in_provider === "anonymous") {
      throw new HttpsError("unauthenticated", "Sign in to access originals.");
    }
    const {assetId, action, assets, requestId, mode = "acquire", maxCoins, variant} = request.data ?? {};
    const batch = assets !== undefined;
    const items = (batch ? assets : [{assetId, action}]) as {assetId: string; action: Action}[];
    if (!Array.isArray(items) || items.length < 1 || items.length > 2 ||
        (batch && (assetId !== undefined || action !== undefined)) ||
        items.some((item) => !item || typeof item !== "object" ||
          typeof item.assetId !== "string" || !/^[A-Za-z0-9_-]{1,200}$/.test(item.assetId) ||
          typeof item.action !== "string" || !(batch ? ["set"] : ["download", "set", "edit", "live"]).includes(item.action) ||
          (batch && Object.keys(item).some((key) => key !== "assetId" && key !== "action"))) ||
        new Set(items.map((item) => item.assetId)).size !== items.length ||
        typeof requestId !== "string" || !/^[A-Za-z0-9_-]{8,64}$/.test(requestId) ||
        (mode !== "quote" && mode !== "acquire") ||
        (maxCoins !== undefined && (typeof maxCoins !== "number" || !Number.isSafeInteger(maxCoins) || maxCoins < 0)) ||
        (variant !== undefined && (variant !== "desktop" || batch || (action !== "set" && action !== "download")))) {
      throw new HttpsError("invalid-argument", "Invalid original access request.");
    }
    const desktop = variant === "desktop";
    // Sign before any debit: signing failures leave the balance and grace allowance untouched.
    const [premiumResult, economyResult, deliveriesResult] = await Promise.allSettled([
      classification(),
      loadEconomy(),
      mode === "acquire" ? Promise.all(items.map((item) => desktop ?
        originalAccessDelivery.signDesktop(item.assetId) : originalAccessDelivery.sign(item.assetId))) :
        Promise.resolve([] as Delivery[]),
    ]);
    if (premiumResult.status === "rejected") throw premiumResult.reason;
    if (economyResult.status === "rejected") throw economyResult.reason;
    if (deliveriesResult.status === "rejected") throw deliveriesResult.reason;
    const premium = premiumResult.value;
    const economy = economyResult.value;
    const deliveries = deliveriesResult.value;
    if (deliveries.some((delivery) => !delivery.url.startsWith("https://") || !/^[a-f0-9]{64}$/.test(delivery.objectId) ||
        !Number.isFinite(delivery.expiresAt) || delivery.expiresAt <= Date.now() ||
        delivery.expiresAt > Date.now() + 5 * 60_000)) {
      throw new HttpsError("unavailable", "Invalid original delivery.");
    }
    const transactionId = `ctx_original_${createHash("sha256").update(`${uid}:${requestId}`).digest("hex")}`;
    const receiptRef = db.collection("coinTransactions").doc(transactionId);
    const userRef = db.collection("usersv2").doc(uid);
    const privateRef = userRef.collection("private").doc("economy");
    const manifestRefs = items.map((item) => db.collection("ownedAssets").doc(item.assetId));
    const companionRefs = desktop ? items.map((item) => db.collection(DESKTOP_COMPANIONS).doc(item.assetId)) : [];
    const wallQueries = items.map((item) => db.collection("walls").where("id", "==", item.assetId).limit(2));
    return db.runTransaction(async (tx) => {
      const [docSnaps, ...wallSnaps] = await Promise.all([
        tx.getAll(userRef, privateRef, receiptRef, ...manifestRefs, ...companionRefs),
        ...wallQueries.map((query) => tx.get(query)),
      ]);
      const [user, privateSnap, receiptSnap] = docSnaps;
      const manifestSnaps = docSnaps.slice(3, 3 + items.length);
      const companionSnaps = desktop ? docSnaps.slice(3 + items.length) : [];
      const data = user.data() ?? {};
      const privateData = privateSnap.data() ?? {};
      const currentBalance = Math.max(0, int(data.coins));
      let graceUsed = Math.max(0, int(privateData.graceDownloadsUsed));
      const prepared: {
        assetId: string;
        originalAction: Action;
        delivery: Delivery | undefined;
        wallSnap: admin.firestore.QueryDocumentSnapshot;
        wall: admin.firestore.DocumentData;
        original: StoredUpload;
        thumb: StoredUpload;
        objectId: string;
        companionSnap?: admin.firestore.DocumentSnapshot;
      }[] = [];
      // The old code finished the first wall before it read the second, so a refusal of the first wall must win.
      let secondRefusal: unknown;
      for (let index = 0; index < items.length; index++) {
        try {
          const {assetId, action: originalAction} = items[index];
          const delivery = deliveries[index];
          if (delivery && delivery.expiresAt <= Date.now() + 1_000) {
            throw new HttpsError("unavailable", "Original delivery expired. Retry with the same requestId.");
          }
          const walls = wallSnaps[index];
          const manifest = manifestSnaps[index];
          const wallSnap = walls.docs[0];
          const wall = wallSnap?.data();
          const owned = manifest.data();
          const original = owned?.original;
          const objectId = original?.objectId;
          // A hold sets review to false. An admin approval sets it back to true and leaves heldForReview on the wall.
          if (walls.size !== 1 || wall?.review !== true || wall.originalProtected !== true ||
              typeof objectId !== "string" || !/^[a-f0-9]{64}$/.test(objectId) || wall.originalObjectId !== objectId ||
              owned?.status !== "ready" || (delivery && !desktop && objectId !== delivery.objectId) ||
              !wallSnap.createTime || owned.canonicalPath !== wallSnap.ref.path ||
              owned.incarnation !== wallSnap.createTime.toMillis() ||
              owned.incarnationNanos !== wallSnap.createTime.nanoseconds || wall.wallpaper_url !== "" ||
              !stored(original) || !stored(owned.thumb) ||
              original.previewObjectId !== undefined || !owned.thumb.previewObjectId ||
              original.objectId === owned.thumb.objectId || original.object === owned.thumb.object ||
              wall.wallpaper_thumb !== ownedThumbnailUrl(owned.thumb) ||
              wall.wallpaper_path !== "" || wall.wallpaper_sha !== "" ||
              wall.thumb_path !== "" || wall.thumb_sha !== "") {
            throw new HttpsError("failed-precondition", "Protected original is unavailable or has changed.");
          }
          prepared.push({
            assetId,
            originalAction,
            delivery,
            wallSnap,
            wall,
            original,
            thumb: owned.thumb,
            objectId,
            ...(desktop ? {companionSnap: companionSnaps[index]} : {}),
          });
        } catch (error) {
          if (index === 0) throw error;
          secondRefusal = error;
          break;
        }
      }
      const unlockRefs = prepared.map((item) => unlockRef(uid, item.wallSnap.id));
      const registryRefs = new Map<string, admin.firestore.DocumentReference>();
      for (const item of prepared) {
        registryRefs.set(item.original.objectId, db.collection("r2ObjectRegistry").doc(item.original.objectId));
        registryRefs.set(item.thumb.objectId, db.collection("r2ObjectRegistry").doc(item.thumb.objectId));
      }
      const registryEntries = [...registryRefs.entries()];
      let unlockSnaps: admin.firestore.DocumentSnapshot[];
      const registryData = new Map<string, admin.firestore.DocumentData | undefined>();
      try {
        const round2Snaps = await tx.getAll(...unlockRefs, ...registryEntries.map(([, ref]) => ref));
        unlockSnaps = round2Snaps.slice(0, unlockRefs.length);
        registryEntries.forEach(([objectId], idx) => {
          registryData.set(objectId, round2Snaps[unlockRefs.length + idx].data());
        });
      } catch {
        throw new HttpsError("failed-precondition", "Protected original storage identity is unavailable or has changed.");
      }
      const checked: {assetId: string; originalAction: Action; objectId: string; variant?: "desktop";
        isPremium: boolean; basis: string; cost: number}[] = [];
      for (let index = 0; index < prepared.length; index++) {
        const {assetId, originalAction, delivery, wallSnap, wall, original, thumb, objectId, companionSnap} = prepared[index];
        let marker: admin.firestore.DocumentData | undefined;
        try {
          checkStoredUploadRegistry(original, registryData.get(original.objectId));
          checkStoredUploadRegistry(thumb, registryData.get(thumb.objectId));
          marker = unlockSnaps[index].data();
        } catch {
          throw new HttpsError("failed-precondition", "Protected original storage identity is unavailable or has changed.");
        }
        let grantedObjectId = objectId;
        if (desktop) {
          try {
            grantedObjectId = checkDesktopCompanion(assetId, wall, companionSnap?.data()).original.sha256;
          } catch {
            throw new HttpsError("failed-precondition", "Desktop companion is unavailable or has changed.");
          }
          if (delivery && grantedObjectId !== delivery.objectId) {
            throw new HttpsError("failed-precondition", "Desktop companion has changed. Retry with a new requestId.");
          }
        }
        if (wall.is_streak_exclusive === true || wall.dropReserved === true || wall.dropWeek) {
          throw new HttpsError("permission-denied", "This original requires a separate entitlement.");
        }
        if (!user.exists) throw new HttpsError("not-found", "User profile was not found.");
        if (!Array.isArray(wall.collections) || wall.collections.some((entry: unknown) => typeof entry !== "string")) {
          throw new HttpsError("failed-precondition", "Original collection classification is invalid.");
        }
        const isPremium = wall.collections.some((entry: string) => premium.includes(entry.trim()));
        // A priced creator wall is the creator's or its buyers' only. Pro, the pass and grace never open it.
        const creatorPrice = creatorPriceOf(wall);
        const creatorUnlocked = !!wallSnap.createTime && unlockGrants(marker, wall, wallSnap.id,
          {millis: wallSnap.createTime.toMillis(), nanos: wallSnap.createTime.nanoseconds});
        let creatorBasis: "owner" | "creator" | null = null;
        if (creatorPrice > 0) {
          if (wall.creatorUid === uid) {
            creatorBasis = "owner";
          } else if (creatorUnlocked) {
            creatorBasis = "creator";
          } else {
            return {status: "creator_locked" as const, assetId, wallId: wallSnap.id, requiredCoins: creatorPrice,
              currentBalance};
          }
        } else if (creatorUnlocked) {
          creatorBasis = "creator";
        }
        const {basis, cost} = creatorBasis ? {basis: creatorBasis, cost: 0} : priceOriginal(isPremium, originalAction,
          data, {...privateData, graceDownloadsUsed: graceUsed}, economy);
        if (basis === "grace") graceUsed++;
        checked.push({assetId, originalAction, objectId: grantedObjectId, ...(desktop ? {variant: "desktop" as const} : {}),
          isPremium, basis, cost});
      }
      if (secondRefusal) throw secondRefusal;
      const cost = checked.reduce((total, item) => total + item.cost, 0);
      const basis = checked.every((item) => item.basis === checked[0].basis) ? checked[0].basis : "mixed";
      const first = checked[0];
      const delivery = deliveries[0];
      const grants = items.map((item, index) => ({...item, ...deliveries[index]}));
      const identity = checked.map(({assetId, originalAction, objectId, variant, isPremium}) =>
        ({assetId, originalAction, objectId, ...(variant ? {variant} : {}), isPremium}));
      const receipt = receiptSnap.data();
      if (receipt) {
        if (receipt.userId !== uid || receipt.batch !== batch ||
            !Array.isArray(receipt.identities) || receipt.identities.length !== identity.length ||
            identity.some((item, index) => {
              const saved = receipt.identities[index];
              return !saved || saved.assetId !== item.assetId || saved.originalAction !== item.originalAction ||
                saved.variant !== item.variant ||
                saved.objectId !== item.objectId || saved.isPremium !== item.isPremium;
            }) || receipt.requestId !== requestId ||
            receipt.status !== "completed" || receipt.originalAccess !== true || receipt.revoked === true ||
            !Array.isArray(receipt.bases) || receipt.bases.length !== items.length ||
            receipt.bases.some((saved: unknown, index: number) =>
              (saved === "creator" || saved === "owner") && saved !== checked[index]?.basis) ||
            (receipt.bases.includes("pro") && data.premium !== true) ||
            (receipt.bases.includes("pass") && int(privateData.passes?.premiumPassUntil) <= Date.now()) ||
            typeof receipt.retryUntil !== "number" || receipt.retryUntil <= Date.now()) {
          throw new HttpsError("failed-precondition", "Original access receipt is invalid or revoked.");
        }
        if (mode === "quote") {
          return {status: "quoted" as const, ...(batch ? {} : {assetId: first.assetId,
            action: first.originalAction, objectId: first.objectId}),
          requiredCoins: 0, currentBalance, basis: receipt.basis};
        }
        return {status: "granted" as const, ...(batch ? {grants} : {...items[0], ...delivery}), transactionId,
          currentBalance, chargedCoins: receipt.chargedCoins, basis: receipt.basis};
      }
      if (mode === "quote") {
        return {status: "quoted" as const, ...(batch ? {} : {assetId: first.assetId,
          action: first.originalAction, objectId: first.objectId}),
        requiredCoins: cost, currentBalance, basis};
      }
      if (!delivery) throw new HttpsError("unavailable", "Original delivery is unavailable.");
      if (maxCoins !== undefined && cost > maxCoins) {
        return {status: "price_changed" as const, requiredCoins: cost, currentBalance};
      }
      if (currentBalance < cost) return {status: "insufficient_balance" as const, requiredCoins: cost, currentBalance};
      if (graceUsed !== Math.max(0, int(privateData.graceDownloadsUsed))) {
        tx.set(privateRef, {graceDownloadsUsed: graceUsed}, {merge: true});
      }
      if (cost > 0) tx.update(userRef, {coins: currentBalance - cost});
      // A signed bearer URL cannot be recalled. Generic refunds must refuse all original receipts.
      tx.create(receiptRef, {...coinTransactionDoc({id: transactionId, userId: uid,
        at: admin.firestore.Timestamp.now(), delta: -cost, balanceBefore: currentBalance,
        action: "originalAccess", description: "Protected original access", sourceTag: "original.resolve",
        reason: "original_access_issued"}), originalAccess: true, batch, identities: identity,
      bases: checked.map((item) => item.basis), assetId: first.assetId, originalAction: first.originalAction,
      objectId: delivery.objectId, requestId, chargedCoins: cost, basis, isPremium: first.isPremium, issuedAt: Date.now(),
      retryUntil: Date.now() + 5 * 60_000});
      return {status: "granted" as const, ...(batch ? {grants} : {...items[0], ...delivery}), transactionId,
        currentBalance: currentBalance - cost, chargedCoins: cost, basis};
    });
  });
