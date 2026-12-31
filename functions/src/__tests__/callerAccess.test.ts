import assert from "node:assert/strict";
import test from "node:test";
import {accountUid, isNameless} from "../callerAccount";
import * as functions from "../index";
import {installFakeDb} from "./fakeDb";

/**
 * Who may call each callable. A new callable needs a row, so the choice is made on purpose.
 *
 * account: a person who signed in with Google, Apple or email. Everything that other people see, that moves coins
 *   between people, or that costs money without coins.
 * nameless: also the account the app makes by itself. Only what is private to that account, or paid with its coins.
 * open: also a caller with no session.
 * admin: the handler checks for an admin.
 */
const ACCESS: Record<string, "account" | "nameless" | "open" | "admin"> = {
  addComment: "account",
  blockUser: "account",
  boostWall: "account",
  buyDrawTicket: "account",
  claimUsername: "account",
  createFolderInvite: "account",
  createWallRequest: "account",
  deleteComment: "account",
  editWallMetadata: "account",
  finalizeOwnedUpload: "account",
  findMyPlacePixels: "account",
  getCreatorFundStatus: "account",
  getCreatorStats: "account",
  getFollowedBy: "account",
  getUploadLimits: "account",
  getWallMetadataForEdit: "account",
  giftPremiumPass: "account",
  githubDeleteFile: "account",
  githubPutFile: "account",
  joinFolder: "account",
  leaveFolder: "account",
  photoSearchLabels: "account",
  placePixel: "account",
  processReferral: "account",
  recordFolderSignal: "account",
  redeemCode: "account",
  removeFolderMember: "account",
  requestOwnedUploadUrl: "account",
  setChallengeVote: "account",
  setFolderFollow: "account",
  setFolderPublic: "account",
  setFollow: "account",
  setWallPrice: "account",
  setWallRequestVote: "account",
  setHomeSetupSaved: "account",
  submitDesktopVersion: "account",
  submitHomeSetup: "account",
  submitWallResubmission: "account",
  tipCreator: "account",
  unblockUser: "account",
  unlockCreatorWall: "account",
  verifyCoinPurchase: "account",
  withdrawHomeSetup: "account",

  awardCoins: "nameless",
  beginRewardedSession: "nameless",
  buyStreakFreeze: "nameless",
  checkBadges: "nameless",
  claimDailyStreak: "nameless",
  claimProSpin: "nameless",
  createPhotoWallpaper: "nameless",
  createSmartFolder: "nameless",
  deleteAccount: "nameless",
  equipCosmetic: "nameless",
  getPhotoWallpaper: "nameless",
  getRewardedSession: "nameless",
  openDailyChest: "nameless",
  openQuestChest: "nameless",
  previewSmartFolder: "nameless",
  progressQuest: "nameless",
  purchaseShopItem: "nameless",
  reconcileRankRewards: "nameless",
  recordNotificationSignal: "nameless",
  recordSetupView: "nameless",
  recordWallpaperAction: "nameless",
  recordWallpaperView: "nameless",
  requestPhotoUploadUrl: "nameless",
  resolveOriginalAccess: "nameless",
  restoreStreak: "nameless",
  spendCoins: "nameless",
  spinWheel: "nameless",
  // A nameless caller may report only its own AI output (submitContentReport.test.ts).
  submitContentReport: "nameless",
  syncSubscription: "nameless",
  unlockDrop: "nameless",
  unlockPremiumPreview: "nameless",
  updateSmartFolderRules: "nameless",

  getFolderInvite: "open",
  getWeeklyChallenge: "open",
  listWallRequests: "open",
  listWeeklyChallenges: "open",
  shareLinkImage: "open",

  // Needs the verified email of the wall's creator, or an admin.
  categorizeWallpaper: "admin",
  createPromoCode: "admin",
  getWallResubmissionContext: "admin",
  listPromoCodes: "admin",
  listWallMetadataEdits: "admin",
  registerReviewLiveActivity: "admin",
  rejectWallForReview: "admin",
  revertWallMetadata: "admin",
  reviewDesktopSubmission: "admin",
  reviewHomeSetup: "admin",
  rollbackPlaceArea: "admin",
  runStudioBatch: "admin",
  setCommentHidden: "admin",
  setDropTitle: "admin",
  setEditorsChoice: "admin",
  setFolderDiscoveryHidden: "admin",
  setFolderHidden: "admin",
  setPromoCodeDisabled: "admin",
  setWallRequestHidden: "admin",
  undoWallRejection: "admin",
};

interface Callable {
  __endpoint?: {callableTrigger?: unknown};
  run(request: unknown): Promise<unknown>;
}

const callables = Object.fromEntries(Object.entries(functions as unknown as Record<string, Callable>)
  .filter(([, fn]) => fn.__endpoint && Object.prototype.hasOwnProperty.call(fn.__endpoint, "callableTrigger")));
const nameless = {uid: "phone", token: {firebase: {sign_in_provider: "anonymous", identities: {}}}};
const names = (kind: string) => Object.keys(ACCESS).filter((name) => ACCESS[name] === kind);

async function codeOf(name: string): Promise<string> {
  try {
    await callables[name].run({auth: nameless, data: {}, rawRequest: {headers: {}}});
    return "ok";
  } catch (error) {
    return String((error as {code?: unknown}).code ?? error);
  }
}

test("every callable says who may call it", () => {
  assert.deepEqual(Object.keys(callables).sort(), Object.keys(ACCESS).sort());
});

test("a nameless caller is refused by every account callable before it touches any data", async (t) => {
  const observed = {reads: 0, writes: 0, outsideReads: 0, outsideWrites: 0};
  installFakeDb(t, {}, observed);
  const codes: Record<string, string> = {};
  for (const name of names("account")) codes[name] = await codeOf(name);
  assert.deepEqual(codes, Object.fromEntries(names("account").map((name) => [name, "unauthenticated"])));
  assert.deepEqual(observed, {reads: 0, writes: 0, outsideReads: 0, outsideWrites: 0});
});

test("a nameless caller is not turned away as signed out by the others, and is never an admin", async (t) => {
  installFakeDb(t, {});
  t.mock.method(globalThis, "fetch", async () => {
    throw new Error("no network in tests");
  });
  // deleteAccount and checkBadges ask Firebase Auth. Their own tests cover a nameless caller.
  for (const name of names("nameless").filter((n) => !["deleteAccount", "checkBadges"].includes(n))) {
    assert.notEqual(await codeOf(name), "unauthenticated", name);
  }
  for (const name of names("admin")) {
    assert.ok(["permission-denied", "unauthenticated", "invalid-argument", "not-found"].includes(await codeOf(name)), name);
  }
});

test("an account counts as real once Google or Apple is linked, whatever the session started as", () => {
  const linked = {uid: "u", token: {firebase: {sign_in_provider: "anonymous", identities: {"google.com": ["1"]}}}};
  assert.equal(isNameless(nameless), true);
  assert.equal(accountUid(nameless), undefined);
  assert.equal(isNameless(linked), false);
  assert.equal(accountUid(linked), "u");
  assert.equal(accountUid({uid: "u", token: {firebase: {sign_in_provider: "google.com"}}}), "u");
  assert.equal(accountUid({uid: "u", token: {}}), "u");
  assert.equal(accountUid(undefined), undefined);
});

test("isNameless reads every token shape the same way as firestore.rules", () => {
  // The same shapes are in tool/firestore_rules_smoke.mjs.
  const shape = (firebase: unknown) => isNameless({uid: "u", token: {firebase}} as Parameters<typeof isNameless>[0]);
  assert.equal(shape({sign_in_provider: "anonymous"}), true);
  assert.equal(shape({sign_in_provider: "anonymous", identities: {}}), true);
  assert.equal(shape({sign_in_provider: "anonymous", identities: {"apple.com": ["1"]}}), false);
  assert.equal(shape({sign_in_provider: "custom", identities: {}}), false);
  assert.equal(shape({}), false);
  assert.equal(shape(undefined), false);
  assert.equal(isNameless({uid: "u"}), false);
});

test("a nameless caller gets no coins for an ad that only the client says it showed", async (t) => {
  const store = installFakeDb(t, {"usersv2/phone": {coins: 0, nameless: true}, "usersv2/u": {coins: 0}});
  const award = (auth: unknown) => callables.awardCoins.run({auth, data: {action: "rewardedAd", sourceTag: "test",
    requestId: "request_0001"}, rawRequest: {headers: {}}});
  await assert.rejects(award(nameless), {code: "failed-precondition"});
  assert.equal(store.get("usersv2/phone")?.coins, 0);
  // Shipped apps with a real account keep the old path until REWARDED_AD_LEGACY_UNTIL.
  await award({uid: "u", token: {firebase: {sign_in_provider: "google.com", identities: {"google.com": ["1"]}}}});
  assert.equal(store.get("usersv2/u")?.coins, 20);
});
