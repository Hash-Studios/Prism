import * as admin from "firebase-admin";
import {createHmac, timingSafeEqual} from "node:crypto";
import {defineBoolean, defineSecret} from "firebase-functions/params";
import {logger} from "firebase-functions/v2";
import {HttpsError, onCall, onRequest, type CallableRequest} from "firebase-functions/v2/https";
import {isAdminCaller} from "./adminConfig";
import {coinTransactionDoc, db, US_REGION} from "./common";
import {type CoinPackDef, loadCoinPacks} from "./economy";

const USERS = "usersv2";
const DELETION_STATE = "creatorDeletionState";
const TRANSACTIONS = "coinTransactions";
const RECEIPTS = "coinPackReceipts";
const THROTTLE = "coinPackVerifyThrottle";
const THROTTLE_WINDOW_MS = 10 * 60_000;
const THROTTLE_MAX_CALLS = 20;
const TRANSACTION_ID = /^[A-Za-z0-9._:-]{1,128}$/;
const ANONYMOUS_RC_ID = "$RCAnonymousID:";
const REAL_STORES = new Set(["app_store", "play_store"]);
const SANDBOX_STORES = new Set(["test_store"]);
const SIGNATURE_TOLERANCE_MS = 5 * 60_000;

const revenueCatSecret = defineSecret("REVENUECAT_SECRET_KEY");
const webhookAuth = defineSecret("REVENUECAT_WEBHOOK_AUTH");
const webhookSigningSecret = defineSecret("REVENUECAT_WEBHOOK_SIGNING_SECRET");
const allowSandbox = defineBoolean("COIN_PACKS_ALLOW_SANDBOX", {default: false});

function validTransactionId(value: string): boolean {
  return TRANSACTION_ID.test(value) && value !== "." && value !== ".." && !/^__.*__$/.test(value) &&
    !value.startsWith("refund_");
}

function normalizeStore(store: unknown): string {
  switch (store) {
  case "app_store": case "APP_STORE": return "app_store";
  case "play_store": case "PLAY_STORE": return "play_store";
  case "test_store": case "TEST_STORE": return "test_store";
  default: return typeof store === "string" ? store : "";
  }
}

/** One store transaction as RevenueCat's customer record lists it. */
export interface StorePurchase {
  transactionId: string;
  productId: string;
  store: string;
  sandbox: boolean;
}

export type RefuseReason = "unknown_product" | "store_not_allowed" | "sandbox_not_allowed" | "other_user" | "event_mismatch";

export type GrantResult =
  | {status: "granted" | "already_granted"; coins: number; balance: number}
  | {status: "not_found"}
  | {status: "refused"; reason: RefuseReason}
  | {status: "revoked"};

export type RevokeResult = "revoked" | "tombstoned" | "unchanged";

type Doc = Record<string, unknown>;

/** RevenueCat's API base. The local emulator can point it at a fake RevenueCat for device proof. */
function revenueCatBase(): string {
  const override = process.env.REVENUECAT_API_BASE;
  return process.env.FUNCTIONS_EMULATOR === "true" && override ? override : "https://api.revenuecat.com";
}

/** Finds `transactionId` in a RevenueCat v1 customer record. Matches the store id, or RevenueCat's own id. */
export function findStorePurchase(json: unknown, transactionId: string, sandboxView?: unknown): StorePurchase | null {
  const products = [json, sandboxView].flatMap((view) => {
    const entries = (view as {subscriber?: {non_subscriptions?: unknown}})?.subscriber?.non_subscriptions;
    return typeof entries === "object" && entries !== null ? Object.entries(entries) : [];
  });
  const exact: StorePurchase[] = [];
  const aliases: StorePurchase[] = [];
  for (const [productId, entries] of products) {
    if (!Array.isArray(entries)) continue;
    for (const entry of entries as Doc[]) {
      if (typeof entry !== "object" || entry === null) continue;
      const rawStoreId = entry.store_transaction_id;
      const storeId = typeof rawStoreId === "string" ? rawStoreId :
        typeof rawStoreId === "number" && Number.isSafeInteger(rawStoreId) && rawStoreId > 0 ? String(rawStoreId) : "";
      const rcId = entry.id == null ? "" : String(entry.id);
      if (!storeId || !validTransactionId(storeId) || (storeId !== transactionId && rcId !== transactionId)) continue;
      if (typeof entry.is_sandbox !== "boolean") continue;
      const purchase = {
        transactionId: storeId,
        productId,
        store: normalizeStore(entry.store),
        sandbox: entry.is_sandbox === true,
      };
      (storeId === transactionId ? exact : aliases).push(purchase);
    }
  }
  const matches = exact.length > 0 ? exact : aliases;
  if (matches.length === 0) return null;
  const first = matches[0];
  return matches.every((match) => match.productId === first.productId && match.store === first.store &&
    match.sandbox === first.sandbox && match.transactionId === first.transactionId) ? first : null;
}

/** The coins a verified purchase earns, or why it earns none. Pure: no I/O. */
export function decideGrant(
  purchase: StorePurchase,
  packs: readonly CoinPackDef[],
  sandboxAllowed: boolean,
): {coins: number} | {reason: Exclude<RefuseReason, "other_user">} {
  const pack = packs.find((p) => p.productId === purchase.productId);
  if (!pack) return {reason: "unknown_product"};
  const store = normalizeStore(purchase.store);
  if (!REAL_STORES.has(store) && !(sandboxAllowed && SANDBOX_STORES.has(store))) {
    return {reason: "store_not_allowed"};
  }
  if (SANDBOX_STORES.has(store) && !purchase.sandbox) return {reason: "sandbox_not_allowed"};
  if (purchase.sandbox && !sandboxAllowed) return {reason: "sandbox_not_allowed"};
  return {coins: pack.coins};
}

/** `sandbox` adds `X-Is-Sandbox: true`. RevenueCat shows Xcode StoreKit purchases only to that read. */
async function readCustomer(uid: string, sandbox = false): Promise<unknown> {
  let response: Response;
  try {
    response = await fetch(`${revenueCatBase()}/v1/subscribers/${encodeURIComponent(uid)}`, {
      headers: {Authorization: `Bearer ${revenueCatSecret.value()}`, ...(sandbox ? {"X-Is-Sandbox": "true"} : {})},
    });
  } catch {
    throw new HttpsError("unavailable", "RevenueCat request failed.");
  }
  if (!response.ok) throw new HttpsError("unavailable", `RevenueCat request failed (${response.status}).`);
  try {
    return await response.json();
  } catch {
    throw new HttpsError("unavailable", "RevenueCat response was invalid.");
  }
}

function balanceOf(user: Doc | undefined): number {
  return typeof user?.coins === "number" ? Math.trunc(user.coins) : 0;
}

/** Adds the pack's coins once per store transaction. Safe to run any number of times, in any order with revoke. */
export async function grantPurchase(
  uid: string,
  purchase: StorePurchase,
  via: "callable" | "webhook",
  sandboxAllowed: boolean,
): Promise<GrantResult> {
  const userRef = db.collection(USERS).doc(uid);
  const receiptRef = db.collection(RECEIPTS).doc(purchase.transactionId);
  const deletionRef = db.collection(DELETION_STATE).doc(uid);
  const ledgerId = `ctx_coinpack_${purchase.transactionId}`;
  return db.runTransaction(async (tx): Promise<GrantResult> => {
    const [userSnap, receiptSnap, deletionSnap] = await tx.getAll(userRef, receiptRef, deletionRef);
    if (!userSnap.exists) throw new HttpsError("not-found", "User profile was not found.");
    if (userSnap.data()?.deleted === true || deletionSnap.data()?.closed === true) {
      throw new HttpsError("failed-precondition", "Account is unavailable.");
    }
    const balance = balanceOf(userSnap.data());
    const receipt = receiptSnap.data();
    if (receipt) {
      if (receipt.userId != null && receipt.userId !== uid) return {status: "refused", reason: "other_user"};
      if (receipt.state === "revoked") return {status: "revoked"};
      if (receipt.userId !== uid) return {status: "refused", reason: "other_user"};
      return {status: "already_granted", coins: Number(receipt.coins) || 0, balance};
    }
    const decision = decideGrant(purchase, await readPacks(tx), sandboxAllowed);
    if ("reason" in decision) return {status: "refused", reason: decision.reason};
    const {coins} = decision;
    const now = admin.firestore.Timestamp.now();
    const environment = purchase.sandbox ? "sandbox" : "production";
    tx.update(userRef, {coins: balance + coins});
    tx.set(receiptRef, {
      state: "granted",
      userId: uid,
      productId: purchase.productId,
      coins,
      store: purchase.store,
      environment,
      grantedVia: via,
      grantedAt: now,
    });
    tx.set(db.collection(TRANSACTIONS).doc(ledgerId), {
      ...coinTransactionDoc({
        id: ledgerId,
        userId: uid,
        at: now,
        delta: coins,
        balanceBefore: balance,
        action: "coinPack",
        description: "Coin pack",
        sourceTag: `coins.coin_pack.${via}`,
        reason: "coin_pack_purchase",
      }),
      source: "purchase",
      productId: purchase.productId,
      store: purchase.store,
      environment,
      storeTransactionId: purchase.transactionId,
    });
    return {status: "granted", coins, balance: balance + coins};
  });
}

/**
 * Takes a refunded pack back from the user its receipt names. The balance may go negative (see the doc). A refund that
 * arrives before any grant leaves a tombstone, so that transaction can never be granted later.
 */
export async function revokePurchase(
  transactionId: string,
  productId: string,
  store: string,
  environment: "sandbox" | "production",
  event: WebhookEvent,
): Promise<RevokeResult> {
  const receiptRef = db.collection(RECEIPTS).doc(transactionId);
  return db.runTransaction(async (tx): Promise<RevokeResult> => {
    const receipt = (await tx.get(receiptRef)).data();
    const now = admin.firestore.Timestamp.now();
    if (!receipt) {
      if (!(await readPacks(tx)).some((pack) => pack.productId === productId)) return "unchanged";
      tx.set(receiptRef, {
        state: "revoked", userId: await webhookUser(event), productId, store, environment, coins: 0, revokedAt: now,
      });
      return "tombstoned";
    }
    if (receipt.state !== "granted") return "unchanged";
    if (receipt.productId !== productId || receipt.store !== store || receipt.environment !== environment) return "unchanged";
    const uid = String(receipt.userId);
    const coins = Number(receipt.coins) || 0;
    const userRef = db.collection(USERS).doc(uid);
    const deletionRef = db.collection(DELETION_STATE).doc(uid);
    const [userSnap, deletionSnap] = await tx.getAll(userRef, deletionRef);
    tx.update(receiptRef, {state: "revoked", revokedAt: now});
    if (!userSnap.exists || userSnap.data()?.deleted === true || deletionSnap.data()?.closed === true) return "revoked";
    const balance = balanceOf(userSnap.data());
    const ledgerId = `ctx_coinpack_refund_${transactionId}`;
    tx.update(userRef, {coins: balance - coins});
    tx.set(db.collection(TRANSACTIONS).doc(ledgerId), {
      ...coinTransactionDoc({
        id: ledgerId,
        userId: uid,
        at: now,
        delta: -coins,
        balanceBefore: balance,
        action: "coinPackRefund",
        description: "Coin pack refund",
        sourceTag: "coins.coin_pack.refund",
        reason: "coin_pack_refund",
      }),
      source: "purchase",
      productId: receipt.productId,
      storeTransactionId: transactionId,
    });
    return "revoked";
  });
}

/** Reads RevenueCat for `uid`, then grants once if the purchase is real and allowed. */
export async function verifyAndGrant(
  uid: string,
  transactionId: string,
  via: "callable" | "webhook",
  sandboxAllowed: boolean,
  eventMatch?: {productId: string; store: string; environment: "sandbox" | "production"},
): Promise<GrantResult> {
  const terminal = await readReceiptStatus(uid, transactionId, true);
  if (terminal) return terminal;
  const customer = await readCustomer(uid);
  let purchase = findStorePurchase(customer, transactionId);
  if (purchase?.transactionId !== transactionId && sandboxAllowed) {
    purchase = findStorePurchase(customer, transactionId, await readCustomer(uid, true));
  }
  if (!purchase || (eventMatch && purchase.transactionId !== transactionId)) return {status: "not_found"};
  const canonicalTerminal = await readReceiptStatus(uid, purchase.transactionId, false);
  if (canonicalTerminal) return canonicalTerminal;
  if (eventMatch && (purchase.productId !== eventMatch.productId || normalizeStore(purchase.store) !== eventMatch.store ||
    (purchase.sandbox ? "sandbox" : "production") !== eventMatch.environment)) {
    return {status: "refused", reason: "event_mismatch"};
  }
  return grantPurchase(uid, purchase, via, sandboxAllowed);
}

async function readPacks(tx?: admin.firestore.Transaction): Promise<CoinPackDef[]> {
  try {
    return await loadCoinPacks(tx);
  } catch {
    throw new HttpsError("unavailable", "Coin pack catalog is unavailable.");
  }
}

/** Read a terminal receipt and matching balance from one Firestore transaction. */
async function readReceiptStatus(
  uid: string,
  transactionId: string,
  onlyKnownOwner: boolean,
): Promise<GrantResult | null> {
  const receiptRef = db.collection(RECEIPTS).doc(transactionId);
  const userRef = db.collection(USERS).doc(uid);
  const deletionRef = db.collection(DELETION_STATE).doc(uid);
  return db.runTransaction(async (tx) => {
    const [receiptSnap, userSnap, deletionSnap] = await tx.getAll(receiptRef, userRef, deletionRef);
    const receipt = receiptSnap.data();
    if (receipt?.state !== "granted" && receipt?.state !== "revoked") return null;
    if (receipt.state === "revoked" && receipt.userId == null) {
      return onlyKnownOwner ? null : {status: "revoked"};
    }
    if (receipt.userId !== uid) {
      if (onlyKnownOwner) return null;
      return {status: "refused", reason: "other_user"};
    }
    if (receipt.state === "revoked") return {status: "revoked"};
    if (userSnap.data()?.deleted === true || deletionSnap.data()?.closed === true) {
      throw new HttpsError("failed-precondition", "Account is unavailable.");
    }
    if (!userSnap.exists) throw new HttpsError("not-found", "User profile was not found.");
    return {status: "already_granted", coins: Number(receipt.coins) || 0, balance: balanceOf(userSnap.data())};
  });
}

async function claimVerifyCall(uid: string, nowMs: number): Promise<boolean> {
  const ref = db.collection(THROTTLE).doc(uid);
  return db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data();
    const start = typeof data?.windowStart === "number" ? data.windowStart : 0;
    const count = typeof data?.count === "number" ? data.count : 0;
    if (nowMs - start >= THROTTLE_WINDOW_MS) {
      tx.set(ref, {windowStart: nowMs, count: 1});
      return true;
    }
    if (count >= THROTTLE_MAX_CALLS) return false;
    tx.set(ref, {windowStart: start, count: count + 1});
    return true;
  });
}

export const verifyCoinPurchase = onCall(
  // The app calls us-central1 only (lib/core/constants/app_functions.dart), and asia-south1 has no CPU budget left.
  {region: US_REGION, cors: true, maxInstances: 2, secrets: [revenueCatSecret]},
  async (request: CallableRequest<{transactionId?: unknown}>) => {
    const uid = request.auth?.uid;
    if (!uid || request.auth?.token.firebase?.sign_in_provider === "anonymous") {
      throw new HttpsError("unauthenticated", "Sign in to buy coins.");
    }
    const transactionId = request.data?.transactionId;
    if (typeof transactionId !== "string" || !validTransactionId(transactionId)) {
      throw new HttpsError("invalid-argument", "transactionId is invalid.");
    }
    const [user, deletion] = await Promise.all([
      db.collection(USERS).doc(uid).get(), db.collection(DELETION_STATE).doc(uid).get(),
    ]);
    if (!user.exists) {
      throw new HttpsError("not-found", "User profile was not found.");
    }
    if (user.data()?.deleted === true || deletion.data()?.closed === true) {
      throw new HttpsError("failed-precondition", "Account is unavailable.");
    }
    if (!await claimVerifyCall(uid, Date.now())) {
      throw new HttpsError("resource-exhausted", "Too many checks. Try again in a few minutes.");
    }
    // TestFlight and Play test purchases cost nothing, so in production only admins get coins for them.
    const sandboxAllowed = allowSandbox.value() || await isAdminCaller(request.auth);
    return verifyAndGrant(uid, transactionId, "callable", sandboxAllowed);
  },
);

interface WebhookEvent {
  type?: unknown;
  product_id?: unknown;
  transaction_id?: unknown;
  app_user_id?: unknown;
  original_app_user_id?: unknown;
  aliases?: unknown;
  store?: unknown;
  environment?: unknown;
}

/** The first non-anonymous app user id on the event that has a Prism profile. */
async function webhookUser(event: WebhookEvent): Promise<string | null> {
  const candidates = [event.app_user_id, event.original_app_user_id, ...(Array.isArray(event.aliases) ? event.aliases : [])];
  const seen = new Set<string>();
  for (const candidate of candidates) {
    if (typeof candidate !== "string" || candidate === "" || candidate.startsWith(ANONYMOUS_RC_ID)) continue;
    if (candidate.includes("/") || candidate === "." || candidate === ".." || /^__.*__$/.test(candidate) ||
      Buffer.byteLength(candidate, "utf8") > 1500 || seen.has(candidate)) continue;
    seen.add(candidate);
    const [user, deletion] = await Promise.all([
      db.collection(USERS).doc(candidate).get(), db.collection(DELETION_STATE).doc(candidate).get(),
    ]);
    if (user.exists && user.data()?.deleted !== true && deletion.data()?.closed !== true) return candidate;
  }
  return null;
}

export function webhookAuthorized(header: string | undefined, expected: string): boolean {
  const supplied = Buffer.from(header ?? "");
  const wanted = Buffer.from(expected);
  return wanted.length > 0 && supplied.length === wanted.length && timingSafeEqual(supplied, wanted);
}

/** Verify RevenueCat's timestamped HMAC over the exact raw request bytes. */
export function webhookSignatureAuthorized(
  header: string | undefined,
  rawBody: Buffer | undefined,
  expected: string,
  nowMs = Date.now(),
): boolean {
  if (!header || !rawBody || !expected) return false;
  const match = /^t=(\d+),v1=([a-f0-9]{64})$/.exec(header);
  if (!match) return false;
  const timestamp = Number(match[1]);
  if (!Number.isSafeInteger(timestamp) || Math.abs(nowMs - timestamp * 1000) > SIGNATURE_TOLERANCE_MS) return false;
  const digest = createHmac("sha256", expected).update(`${match[1]}.`).update(rawBody).digest();
  const supplied = Buffer.from(match[2], "hex");
  return digest.length === supplied.length && timingSafeEqual(digest, supplied);
}

/** What the webhook does with one event. Returns the HTTP status RevenueCat should see. */
export async function handleWebhookEvent(event: WebhookEvent): Promise<number> {
  const productId = typeof event.product_id === "string" ? event.product_id : "";
  const transactionId = typeof event.transaction_id === "string" ? event.transaction_id : "";
  if (!validTransactionId(transactionId)) return 200;
  const store = normalizeStore(event.store);
  const environment = event.environment === "SANDBOX" ? "sandbox" : event.environment === "PRODUCTION" ? "production" : null;
  if ((!REAL_STORES.has(store) && !SANDBOX_STORES.has(store)) || !environment ||
    (SANDBOX_STORES.has(store) && environment !== "sandbox")) return 200;
  if (event.type === "CANCELLATION" || event.type === "REFUND") {
    const result = await revokePurchase(transactionId, productId, store, environment, event);
    logger.info("coinPacks: refund", {result});
    return 200;
  }
  if (event.type !== "NON_RENEWING_PURCHASE") return 200;
  if (environment === "sandbox" && !allowSandbox.value()) return 200;
  const receipt = (await db.collection(RECEIPTS).doc(transactionId).get()).data();
  if (receipt?.state === "granted" || receipt?.state === "revoked") return 200;
  if (!(await readPacks()).some((p) => p.productId === productId)) return 200;
  const uid = await webhookUser(event);
  if (!uid) {
    logger.warn("coinPacks: unknown_user");
    return 200;
  }
  let result: GrantResult;
  try {
    result = await verifyAndGrant(uid, transactionId, "webhook", allowSandbox.value(), {productId, store, environment});
  } catch (error) {
    if (error instanceof HttpsError && (error.code === "not-found" || error.code === "failed-precondition")) return 200;
    throw error;
  }
  logger.info("coinPacks: webhook grant", {status: result.status});
  return result.status === "not_found" ? 503 : 200;
}

/** RevenueCat calls this for every event. Only requests with the configured Authorization header count. */
export const revenueCatWebhook = onRequest(
  {region: US_REGION, invoker: "public", maxInstances: 2, cpu: "gcf_gen1", memory: "256MiB", timeoutSeconds: 60,
    secrets: [revenueCatSecret, webhookAuth, webhookSigningSecret]},
  async (req, res) => {
    if (req.method !== "POST") {
      res.sendStatus(405);
      return;
    }
    if (!webhookAuthorized(req.get("Authorization"), webhookAuth.value())) {
      res.sendStatus(401);
      return;
    }
    const event = (req.body as {event?: WebhookEvent} | undefined)?.event;
    if (typeof event !== "object" || event === null) {
      res.sendStatus(200);
      return;
    }
    if ((event.type === "CANCELLATION" || event.type === "REFUND") &&
      !webhookSignatureAuthorized(req.get("X-RevenueCat-Webhook-Signature"), req.rawBody, webhookSigningSecret.value())) {
      res.sendStatus(401);
      return;
    }
    try {
      res.sendStatus(await handleWebhookEvent(event));
    } catch (error) {
      logger.error("coinPacks: webhook failed", {errorType: error instanceof Error ? error.name : "unknown"});
      res.sendStatus(503);
    }
  },
);
