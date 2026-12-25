import assert from "node:assert/strict";
import crypto, {createHash} from "node:crypto";
import test, {mock, type TestContext} from "node:test";
import * as admin from "firebase-admin";
import {logger} from "firebase-functions/v2";
import sharp from "sharp";
import {db} from "../common";
import {assertFits, DARK_STILL_TAILS, FRANCHISES, GRID_DETAIL_BUDGET, GRID_LINES, gridContent, gridVisionDecision, PANORAMA_LINES, panoramaPanels, rotate, SET_DEADLINE_MS, SET_DETAIL_BUDGET, SET_MIN, SET_SIZE, setContent, setThemes, STILL_TAILS, stillCaption, stillContent, stillTheme, THEMES, themedStillCaption, themedStillContent, wallhavenCandidates, wallhavenDetails, wallhavenLimiterDeps, wallhavenThemeCandidates, THEME_PAGES, artStyle, YOUTH_TAG, type WallhavenWall} from "../social/content";
import {alertMissing, applyPress, contentHash, defaultBuilders, EXPIRE_AFTER_MS, handleTelegramUpdate, JITTER_MS, loadSocialConfig, measurePosts, normalizePostText, prepareDay, prepareFor, PREVIEW_LEAD_MS, publishDue, scheduledAt, socialPrepare, socialPublish, socialTelegramWebhook, STALE_POSTING_MS, uncertaintyHash, type SocialConfig, type SocialDeps} from "../social/jobs";
import {parsePress, socialBotToken, socialOwnerChatId, telegramClient, type Telegram, webhookSecret} from "../social/telegram";
import {R2Storage} from "../r2Storage";
import {oauthHeader, xAccessSecret, xAccessToken, xApiKey, xApiSecret, xClient, xWeightedLength, XError, type XClient, type XOwnPost} from "../social/x";
import {postDay, studioImageUrl} from "../studio/telegram";
import {installFakeDb, type Doc} from "./fakeDb";

// All tests in this file share one Wallhaven limiter (45 calls a minute), so a later test used to wait up to 60 s for
// real. Skip that wait. The limiter has its own test below, with its own clock.
mock.method(wallhavenLimiterDeps, "sleep", async () => undefined);

const sha = (bytes: Buffer) => createHash("sha256").update(bytes).digest("hex");

// ---------- x.ts ----------

test("oauthHeader matches Twitter's documented OAuth 1.0a signature", () => {
  const header = oauthHeader("POST", "https://api.twitter.com/1.1/statuses/update.json?include_entities=true", {
    apiKey: "xvz1evFS4wEEPTGEFPHBog",
    apiSecret: "kAcSOqF21Fu85e7zjz7ZN2U4ZRhfV3WpwPAoE3Z7kBw",
    token: "370773112-GmHxMAgYyLbNEtIKZeRNFsMKPR9EyMZeS9weJAEb",
    tokenSecret: "LswwdoUaIvS8ltyTt5jkRh4J50vUPVVHtR2YPi5kE",
  }, "kYjzVBB8Y0ZFabxSWbWovY3uYSQ2pTgmZeNu2VS4cg", "1318622958",
  {status: "Hello Ladies + Gentlemen, a signed OAuth request!"});
  assert.ok(header.includes("oauth_signature=\"hCtSmYh%2BiHYCEqBWrE7C7hYmtUk%3D\""), header);
});

test("xWeightedLength counts plain text, URLs and emoji", () => {
  assert.equal(xWeightedLength("abc"), 3);
  assert.equal(xWeightedLength("see https://example.com/some/long/path?x=1 ok"), 4 + 23 + 3);
  assert.equal(xWeightedLength("🤩"), 2);
});

// ---------- content.ts ----------

test("panoramaPanels cuts three panels and counts flat ones", async () => {
  const noisy = await sharp({create: {width: 2560, height: 1600, channels: 3, background: {r: 128, g: 128, b: 128},
    noise: {type: "gaussian", mean: 128, sigma: 40}}}).jpeg().toBuffer();
  const result = await panoramaPanels(noisy);
  assert.equal(result.jpegs.length, 3);
  const metas = await Promise.all(result.jpegs.map((j) => sharp(j).metadata()));
  assert.deepEqual(metas.map((m) => m.width), [853, 853, 854]);
  assert.deepEqual(metas.map((m) => m.height), [1600, 1600, 1600]);
  assert.equal(result.flat, 0);

  const solid = await sharp({create: {width: 2560, height: 1600, channels: 3, background: {r: 20, g: 40, b: 60}}})
    .jpeg().toBuffer();
  assert.equal((await panoramaPanels(solid)).flat, 3);
});

test("gridVisionDecision applies the grid safety rules", () => {
  const all = (v: string) => ({adult: v, racy: v, violence: v, medical: v});
  const U = "VERY_UNLIKELY";
  // Sketchy walls: only adult VERY_LIKELY rejects; adult POSSIBLE or LIKELY posts with the sensitive flag.
  assert.deepEqual(gridVisionDecision({...all(U), adult: "VERY_LIKELY"}), {ok: false, reason: "adult"});
  assert.deepEqual(gridVisionDecision({...all(U), adult: "POSSIBLE"}), {ok: true, sensitive: true});
  assert.deepEqual(gridVisionDecision({...all(U), adult: "LIKELY"}), {ok: true, sensitive: true});
  for (const key of ["adult", "racy", "violence", "medical"]) {
    assert.equal(gridVisionDecision({...all(U), [key]: "UNKNOWN"}).ok, false, `${key} UNKNOWN`);
    const missing: Record<string, unknown> = all(U);
    delete missing[key];
    assert.equal(gridVisionDecision(missing).ok, false, `${key} missing`);
  }
  assert.equal(gridVisionDecision(null).ok, false);
  assert.deepEqual(gridVisionDecision({...all(U), violence: "LIKELY"}), {ok: false, reason: "violence_or_medical"});
  assert.deepEqual(gridVisionDecision({...all(U), racy: "VERY_LIKELY"}), {ok: true, sensitive: true});
  assert.deepEqual(gridVisionDecision(all(U)), {ok: true, sensitive: false});
});

test("YOUTH_TAG matches youth-coded tags only", () => {
  for (const tag of ["loli", "school uniform", "Schoolgirl", "teen", "teenage", "teenagers", "minors",
    "students", "schoolboy", "schoolboys", "school-uniform", "young boys", "young girls"]) assert.ok(YOUTH_TAG.test(tag), tag);
  for (const tag of ["landscape", "anime"]) assert.ok(!YOUTH_TAG.test(tag), tag);
});

async function gridDeps(candidates: Array<{id: string; purity: string}>, tags: Record<string, string[]> = {}) {
  const jpeg = await sharp({create: {width: 40, height: 60, channels: 3, background: {r: 90, g: 10, b: 10}}})
    .jpeg().toBuffer();
  return {
    annotate: async () => ({safeSearchAnnotation: {adult: "VERY_UNLIKELY", racy: "VERY_UNLIKELY",
      violence: "VERY_UNLIKELY", medical: "VERY_UNLIKELY"}}) as never,
    candidates: async () => candidates,
    details: async (id: string): Promise<WallhavenWall> => ({id,
      purity: candidates.find((c) => c.id === id)?.purity ?? "sfw",
      path: `https://w.wallhaven.cc/full/${id}.jpg`, tags: tags[id] ?? ["nature"]}),
    download: async () => jpeg,
  };
}

test("gridContent picks three, limits sketchy, drops youth tags and excluded ids", async () => {
  const candidates = [
    {id: "s1", purity: "sketchy"}, {id: "s2", purity: "sketchy"}, {id: "s3", purity: "sketchy"},
    {id: "s4", purity: "sketchy"}, {id: "w1", purity: "sfw"}, {id: "w2", purity: "sfw"},
  ];
  const deps = await gridDeps(candidates, {s1: ["loli"]});
  const content = await gridContent("2026-11-12", new Set(["s3"]), {sketchyPerPost: 1, blockedTags: []}, deps);
  assert.ok(content);
  assert.equal(content.media.length, 3);
  assert.equal(content.source.kind, "wallhaven");
  const ids = content.source.ids;
  assert.ok(!ids.includes("s1") && !ids.includes("s3"), ids.join());
  assert.ok(ids.filter((id) => id.startsWith("s")).length <= 1);
  assert.equal(content.replyText, "", "no paid link reply");

  const few = await gridDeps([{id: "w1", purity: "sfw"}, {id: "w2", purity: "sfw"}, {id: "s1", purity: "sketchy"}],
    {s1: ["loli"]});
  assert.equal(await gridContent("2026-11-12", new Set(), {sketchyPerPost: 1, blockedTags: []}, few), null);
});

test("a wall with no tags never passes, because the youth filter cannot check it", async () => {
  const d = await gridDeps([{id: "bare", purity: "sfw"}, {id: "w1", purity: "sfw"}, {id: "w2", purity: "sfw"}, {id: "w3", purity: "sfw"}],
    {bare: []});
  const content = await gridContent("2026-11-12", new Set(), {sketchyPerPost: 2, blockedTags: []}, d);
  assert.deepEqual(content?.source.ids, ["w1", "w2", "w3"]);
});

// ---------- telegram.ts ----------

test("parsePress accepts only the owner's press with well-formed data", () => {
  const update = (fromId: number, data: string) => ({update_id: 7, callback_query: {id: "cb1", from: {id: fromId},
    message: {message_id: 5, chat: {id: 42}}, data}});
  const data = "a:2026-11-12_am:0123456789ab";
  assert.equal(parsePress(update(99, data), "42"), null);
  assert.deepEqual(parsePress(update(42, data), "42"), {updateId: 7, callbackId: "cb1", messageId: 5,
    action: "approve", postId: "2026-11-12_am", hash: "0123456789ab"});
  assert.equal(parsePress(update(42, "a:bad"), "42"), null);
  assert.equal(parsePress(update(42, "z:2026-11-12_am:0123456789ab"), "42"), null);
  assert.equal(parsePress(update(42, "f:2026-11-12_am:0123456789ab"), "42"), null, "old flag buttons do nothing");
});

// ---------- jobs.ts ----------

test("normalizePostText decodes entities and strips the trailing t.co link", () => {
  assert.equal(normalizePostText("Hello &amp; bye https://t.co/AbC123"), "Hello & bye");
});

function installSocialDb(t: TestContext, seed: Record<string, Doc> = {},
  options: {failCommitAt?: number} = {}) {
  const store = installFakeDb(t, seed, undefined, options);
  t.mock.method(logger, "error", () => undefined);
  t.mock.method(logger, "warn", () => undefined);
  // fakeDb has no batch. Writes apply on commit.
  t.mock.method(db, "batch", () => {
    const ops: Array<() => Promise<void>> = [];
    return {
      set: (ref: {set: (d: Doc) => Promise<void>}, data: Doc) => void ops.push(() => ref.set(data)),
      commit: async () => {
        for (const op of ops) await op();
      },
    };
  });
  return store;
}

const HASH = "0123456789abcdef0123456789abcdef";
const press = (action: "approve" | "skip" | "retry" | "drop", hash = HASH.slice(0, 12)) =>
  ({updateId: 1, callbackId: "c", messageId: 7, action, postId: "p1", hash});

test("applyPress honors the hash and moves the status", async (t) => {
  const store = installSocialDb(t, {
    "socialPosts/p1": {status: "pending_approval", contentHash: HASH},
    "socialPosts/p2": {status: "approved", contentHash: HASH},
    "socialPosts/p3": {status: "uncertain", contentHash: HASH, attemptId: "A", dispatchedAt: 1},
  });
  await applyPress(press("approve", "ffffffffffff"));
  assert.equal(store.get("socialPosts/p1")?.status, "pending_approval");

  await applyPress(press("approve"));
  assert.equal(store.get("socialPosts/p1")?.status, "approved");

  await applyPress({...press("skip"), postId: "p2"});
  assert.equal(store.get("socialPosts/p2")?.status, "skipped");

  await applyPress({...press("retry", uncertaintyHash(HASH, "A").slice(0, 12)), postId: "p3"});
  assert.equal(store.get("socialPosts/p3")?.status, "approved");
  assert.ok(!("attemptId" in (store.get("socialPosts/p3") as Doc)));
  // A retry gets a fresh window, so an old slot does not expire it at once.
  const retried = (store.get("socialPosts/p3")?.scheduledAt as {toMillis(): number}).toMillis();
  assert.ok(Date.now() - retried < 60_000);
});

const NOW = new Date("2026-11-12T10:00:00+05:30");
const MIN = 60_000;
const BYTES = Buffer.from("fake-jpeg-bytes");
const TEXT = "Today's finds";
const ts = (ms: number) => admin.firestore.Timestamp.fromMillis(ms);

const config = (patch: Partial<SocialConfig> = {}): SocialConfig => ({enabled: true, dryRun: false,
  requireApproval: false, slots: {am: true, noon: true, set: true, eve: true, night: true},
  sketchyPerPost: 2, blockedTags: [], blockedIds: [], ...patch});

function fakeX(opts: {create?: () => Promise<string>; own?: () => XOwnPost[]} = {}) {
  const creates: Array<{text: string; options: {mediaIds?: string[]; replyTo?: string}}> = [];
  const calls: string[] = [];
  let n = 0;
  const x: XClient = {
    async uploadImage() {
      calls.push("upload");
      return "M1";
    },
    async setMediaMetadata() {
      calls.push("meta");
    },
    async createPost(text, options) {
      calls.push("create");
      creates.push({text, options});
      if (opts.create && creates.length === 1) return opts.create();
      return n++ === 0 ? "T1" : "R1";
    },
    async me() {
      calls.push("me");
      return "U1";
    },
    async ownPostsSince() {
      calls.push("own");
      return opts.own?.() ?? [];
    },
    async metrics() {
      return {};
    },
  };
  return {x, creates, calls};
}

const deps = (x: XClient | null, now: Date, cfg = config()): SocialDeps => ({now, config: cfg, telegram: null, x,
  storage: {get: async () => BYTES, put: async () => undefined} as never});

const postDoc = (patch: Doc = {}): Doc => {
  const post = {
    day: postDay(NOW), slot: "am", pipeline: "still", status: "approved", scheduledAt: ts(NOW.getTime() - 30 * MIN),
    media: [{r2Key: "social/a.jpg", sha256: sha(BYTES), bytes: BYTES.length, alt: "alt", sensitive: false}],
    text: TEXT, replyText: "Get it in Prism: https://prismwalls.com/x", contentHash: HASH,
    source: {kind: "prism", ids: ["W1"]},
    // A posted doc always has postedAt; publish reads posted docs by it.
    ...(patch.status === "posted" ? {postedAt: ts(NOW.getTime() - 20 * MIN)} : {}), ...patch,
  };
  post.contentHash = contentHash(post.media.map((m) => m.sha256), post.text, post.replyText,
    post.media.map(({alt, sensitive}) => ({alt, sensitive})));
  return post;
};
const PATH = `socialPosts/${postDay(NOW)}_am`;
const later = (min: number) => new Date(NOW.getTime() + min * MIN);

test("publishDue posts, records the wall as seen, then posts the reply", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x, creates} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(creates.length, 1);
  assert.deepEqual(creates[0].options, {mediaIds: ["M1"]});
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(store.get(PATH)?.tweetId, "T1");
  assert.equal(store.get("socialSeen/prism_W1")?.id, "W1");

  await publishDue(deps(x, later(1)));
  assert.equal(creates.length, 2);
  assert.equal(creates[1].options.replyTo, "T1");
  assert.equal(store.get(PATH)?.replyStatus, "posted");
  assert.equal(store.get(PATH)?.replyId, "R1");
});

test("publishDue never resends an uncertain create and marks it uncertain after 30 minutes", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x, creates} = fakeX({create: async () => {
    throw new XError("x", 0, true);
  }});
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "posting");
  await publishDue(deps(x, later(11)));
  assert.equal(store.get(PATH)?.status, "posting");
  await publishDue(deps(x, later(31)));
  assert.equal(store.get(PATH)?.status, "uncertain");
  assert.equal(creates.length, 1);
});

test("publishDue reconciles an uncertain create against the account's own posts", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x, creates} = fakeX({
    create: async () => {
      throw new XError("x", 0, true);
    },
    own: () => [{id: "T9", text: `${TEXT} https://t.co/xyz`, createdAt: NOW.toISOString(), mediaCount: 1, mediaIds: ["M1"], replyTo: null}],
  });
  await publishDue(deps(x, NOW));
  await publishDue(deps(x, later(11)));
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(store.get(PATH)?.tweetId, "T9");
  assert.equal(creates.length, 1);
});

test("publishDue puts a rate-limited post back to approved", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x} = fakeX({create: async () => {
    throw new XError("x", 429);
  }});
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "approved");
  assert.ok(!("tweetId" in (store.get(PATH) as Doc)));
});

test("publishDue skips an expired post without calling X", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({scheduledAt: ts(NOW.getTime() - 3 * 60 * MIN)})});
  const {x, calls} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "skipped");
  assert.equal(store.get(PATH)?.error, "expired");
  assert.deepEqual(calls, []);
});

test("publishDue in dry run marks dry_run and does not call X", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x, calls} = fakeX();
  await publishDue(deps(x, NOW, config({dryRun: true})));
  assert.equal(store.get(PATH)?.status, "dry_run");
  assert.deepEqual(calls, []);
});

test("publishDue returns a stale posting doc with no dispatch to approved", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({status: "posting", attemptId: "A1",
    attemptAt: ts(NOW.getTime() - 11 * MIN)})});
  const {x, calls} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "approved");
  assert.deepEqual(calls, []);
});

test("gridContent rejects youth variants before downloading", async () => {
  for (const tag of ["teenage", "teenagers", "minors", "students", "schoolboy", "schoolboys",
    "school-uniform", "young boys", "young girls"]) {
    const d = await gridDeps([{id: "bad", purity: "sfw"}, {id: "w1", purity: "sfw"}, {id: "w2", purity: "sfw"}],
      {bad: [tag]});
    assert.equal(await gridContent("2026-11-12", new Set(), {sketchyPerPost: 2, blockedTags: []}, d), null, tag);
  }
});

test("Telegram transport errors never expose the bot token", async () => {
  const client = telegramClient("SECRET", "42", async () => {
    throw new Error("network https://api.telegram.org/botSECRET/sendMessage");
  });
  await assert.rejects(client.sendText("hello"), (err: Error) => {
    assert.ok(!err.message.includes("SECRET"));
    assert.match(err.message, /Telegram/);
    return true;
  });
});

test("X retains 429 classification even when the error response body fails", async () => {
  const client = xClient({apiKey: "a", apiSecret: "s", token: "t", tokenSecret: "s"}, async () =>
    ({ok: false, status: 429, text: async () => {
      throw new Error("SECRET");
    }}) as unknown as Response);
  await assert.rejects(client.createPost("hello", {}), (err: XError) => {
    assert.equal(err.status, 429);
    assert.equal(err.retryable, true);
    assert.equal(err.uncertain, false);
    return true;
  });
});

test("X sanitizes failures while reading a successful response", async () => {
  const client = xClient({apiKey: "a", apiSecret: "s", token: "t", tokenSecret: "s"}, async () =>
    ({ok: true, status: 200, text: async () => {
      throw new Error("SECRET");
    }}) as unknown as Response);
  await assert.rejects(client.createPost("hello", {}), (err: XError) => {
    assert.equal(err.uncertain, true);
    assert.ok(!err.message.includes("SECRET"));
    return true;
  });
});

test("X own-post reconciliation reads all pages and expands reply links", async () => {
  const urls: string[] = [];
  const pages = [
    {data: [{id: "1", text: "Get https://t.co/a", entities: {urls: [
      {url: "https://t.co/a", expanded_url: "https://prismwalls.com/x"},
    ]}}], meta: {next_token: "next"}},
    {data: [{id: "2", text: "wall https://t.co/photo", attachments: {media_keys: ["3_123"]}, entities: {urls: [
      {url: "https://t.co/photo", expanded_url: "https://x.com/u/status/2/photo/1"},
    ]}}]},
  ];
  const client = xClient({apiKey: "a", apiSecret: "s", token: "t", tokenSecret: "s"}, async (url) => {
    urls.push(String(url));
    return Response.json(pages[urls.length - 1]);
  });
  const own = await client.ownPostsSince("u", NOW);
  assert.equal(own.length, 2);
  assert.equal(new URL(urls[1]).searchParams.get("pagination_token"), "next");
  assert.equal(own[0].text, "Get https://prismwalls.com/x");
  assert.equal(own[1].text, "wall https://t.co/photo");
  assert.deepEqual(own[1].mediaIds, ["123"]);
});

test("X refuses incomplete or looping timeline reads instead of reporting no match", async () => {
  for (const page of [{errors: [{message: "partial"}]}, {meta: {next_token: "same"}}]) {
    const client = xClient({apiKey: "a", apiSecret: "s", token: "t", tokenSecret: "s"}, async () => Response.json(page));
    await assert.rejects(client.ownPostsSince("u", NOW), XError);
  }
});

test("stale approval and retry buttons cannot decide a different uncertain attempt", async (t) => {
  const store = installSocialDb(t, {"socialPosts/p1": {status: "uncertain", contentHash: HASH, attemptId: "new"}});
  await applyPress(press("approve"));
  assert.equal(store.get("socialPosts/p1")?.status, "uncertain");
  await applyPress(press("retry", uncertaintyHash(HASH, "old").slice(0, 12)));
  assert.equal(store.get("socialPosts/p1")?.status, "uncertain");
  await applyPress(press("retry", uncertaintyHash(HASH, "new").slice(0, 12)));
  assert.equal(store.get("socialPosts/p1")?.status, "approved");
  store.set("socialPosts/p1", {status: "posted", contentHash: HASH, replyStatus: "uncertain", replyAttemptId: "new"});
  await applyPress(press("retry", uncertaintyHash(HASH, "new").slice(0, 12)));
  assert.equal(store.get("socialPosts/p1")?.replyStatus, "uncertain");
  await applyPress(press("retry", uncertaintyHash(HASH, "new", true).slice(0, 12)));
  assert.equal(store.get("socialPosts/p1")?.replyStatus, undefined);
});

test("publisher rejects edited metadata and unapproved grids", async (t) => {
  const changed = postDoc();
  (changed.media as Array<{sensitive: boolean}>)[0].sensitive = true;
  const store = installSocialDb(t, {[PATH]: changed});
  const {x, creates} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "failed");
  assert.equal(store.get(PATH)?.error, "content_changed");
  store.set(PATH, postDoc({pipeline: "grid", approval: {required: true}}));
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "pending_approval");
  assert.equal(creates.length, 0);
});

test("an old upload worker cannot dispatch after its attempt was recovered", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x, creates} = fakeX();
  const upload = x.uploadImage;
  x.uploadImage = async (jpeg) => {
    await publishDue(deps(x, later(11)));
    return upload(jpeg);
  };
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "approved");
  assert.equal(creates.length, 0);
});

test("a rate limit clears stale dispatch state before a later upload crash", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x} = fakeX({create: async () => {
    throw new XError("rate", 429);
  }});
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "approved");
  assert.equal(store.get(PATH)?.dispatchedAt, undefined);
});

test("old queue entries expire and reconcile beyond yesterday", async (t) => {
  const store = installSocialDb(t, {
    [PATH]: postDoc({day: "2026-11-01", scheduledAt: ts(NOW.getTime() - 10 * 86400000)}),
    "socialPosts/old": postDoc({day: "2026-11-01", status: "posting", attemptId: "A",
      attemptAt: ts(NOW.getTime() - 40 * MIN), dispatchedAt: ts(NOW.getTime() - 40 * MIN)}),
  });
  const {x} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "skipped");
  assert.equal(store.get("socialPosts/old")?.status, "uncertain");
});

test("one new main post does not starve later replies or reconciles", async (t) => {
  const store = installSocialDb(t, {
    [PATH]: postDoc(),
    "socialPosts/reply": postDoc({status: "posted", tweetId: "OLD", scheduledAt: ts(NOW.getTime() - 20 * MIN)}),
    "socialPosts/unknown": postDoc({status: "posting", attemptId: "A", attemptAt: ts(NOW.getTime() - 40 * MIN),
      dispatchedAt: ts(NOW.getTime() - 40 * MIN), scheduledAt: ts(NOW.getTime() - 10 * MIN)}),
  });
  const {x, creates} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(store.get("socialPosts/reply")?.replyStatus, "posted");
  assert.equal(store.get("socialPosts/unknown")?.status, "uncertain");
  assert.equal(creates.length, 2);
});

test("reconciliation rejects identical captions with different media and unrelated replies", async (t) => {
  const store = installSocialDb(t, {
    [PATH]: postDoc({status: "posting", attemptId: "A", attemptAt: ts(NOW.getTime() - 40 * MIN),
      dispatchedAt: ts(NOW.getTime() - 40 * MIN), mediaIds: ["expected"]}),
    "socialPosts/reply": postDoc({status: "posted", tweetId: "OLD", replyStatus: "posting", replyAttemptId: "R",
      replyDispatchedAt: ts(NOW.getTime() - 40 * MIN)}),
  });
  const {x} = fakeX({own: () => [
    {id: "wrong", text: TEXT, createdAt: later(-40).toISOString(), mediaCount: 1, mediaIds: ["different"], replyTo: null},
    {id: "comment", text: "Thanks!", createdAt: later(-40).toISOString(), mediaCount: 0, replyTo: "OLD"},
  ]});
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "uncertain");
  assert.equal(store.get("socialPosts/reply")?.replyStatus, "uncertain");
});

test("dry run never creates a pending link reply", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({status: "posted", tweetId: "OLD"})});
  const {x, creates} = fakeX();
  await publishDue(deps(x, NOW, config({dryRun: true})));
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(creates.length, 0);
});

test("an accepted create with a failed Firestore commit reconciles without resending", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()}, {failCommitAt: 3});
  const {x, creates} = fakeX({own: () => [{id: "T1", text: TEXT, createdAt: NOW.toISOString(),
    mediaCount: 1, mediaIds: ["M1"], replyTo: null}]});
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "posting");
  await publishDue(deps(x, later(11)));
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(store.get(PATH)?.tweetId, "T1");
  assert.equal(store.get("socialSeen/prism_W1")?.id, "W1");
  assert.equal(creates.length, 1);
});

test("sensitive metadata refusal prevents publication but normal alt failure is optional", async (t) => {
  const sensitive = postDoc();
  (sensitive.media as Array<{sensitive: boolean}>)[0].sensitive = true;
  sensitive.contentHash = contentHash([sha(BYTES)], TEXT, String(sensitive.replyText), [{alt: "alt", sensitive: true}]);
  const store = installSocialDb(t, {[PATH]: sensitive});
  const {x, creates} = fakeX();
  x.setMediaMetadata = async () => {
    throw new XError("refused", 400);
  };
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "failed");
  assert.equal(creates.length, 0);
  store.set(PATH, postDoc());
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(creates.length, 1);
});

test("failed uncertain alerts are retried until delivered", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({status: "uncertain", attemptId: "A"})});
  let attempts = 0;
  const tg: Telegram = {sendPhotos: async () => undefined, sendText: async () => undefined,
    answer: async () => undefined, markDone: async () => undefined, setWebhook: async () => undefined,
    sendButtons: async () => {
      if (++attempts === 1) throw new Error("offline");
    }};
  const d = {...deps(fakeX().x, NOW), telegram: tg};
  await publishDue(d);
  assert.equal(store.get(PATH)?.alertHash, undefined);
  await publishDue(d);
  assert.equal(store.get(PATH)?.alertHash, uncertaintyHash(String(store.get(PATH)?.contentHash), "A"));
  await publishDue(d);
  assert.equal(attempts, 2);
});

test("build failures never persist or log signed URLs", async (t) => {
  const store = installSocialDb(t);
  const messages: unknown[][] = [];
  t.mock.method(logger, "error", (...args: unknown[]) => {
    messages.push(args);
  });
  const broken = async () => {
    throw new Error("https://private/image?secret=TOKEN");
  };
  await prepareDay(deps(null, NOW), {grid: broken, panorama: broken, still: broken, set: broken});
  assert.equal(store.get(PATH)?.error, "build_failed");
  assert.ok(!JSON.stringify([...store]).includes("TOKEN"));
  assert.ok(!JSON.stringify(messages).includes("TOKEN"));
});

test("publish honors slot disables and post-prepare blocklist changes", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const {x, creates} = fakeX();
  const disabled = config();
  disabled.slots.am = false;
  await publishDue(deps(x, NOW, disabled));
  assert.equal(store.get(PATH)?.status, "approved");
  await publishDue(deps(x, NOW, config({blockedIds: ["W1"]})));
  assert.equal(store.get(PATH)?.status, "skipped");
  assert.equal(creates.length, 0);
});

test("posts need no approval unless the config asks for it, and a bad sketchy limit falls back", async (t) => {
  // The live document still carries the old autoApprove map.
  const store = installSocialDb(t, {"socialConfig/current": {enabled: true, dryRun: false,
    sketchyPerPost: null, autoApprove: {panorama: false, still: true}}});
  const cfg = await loadSocialConfig();
  assert.equal(cfg.requireApproval, false);
  assert.equal(cfg.sketchyPerPost, 2);
  store.set("socialConfig/current", {enabled: true, requireApproval: true});
  assert.equal((await loadSocialConfig()).requireApproval, true);
});

test("publisher retries a failed preview without requiring a new queue document", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({status: "pending_approval", approval: {required: true}})});
  let photos = 0;
  let buttons = 0;
  const tg: Telegram = {sendPhotos: async () => {
    if (++photos === 1) throw new Error("offline");
  },
  sendButtons: async () => {
    buttons++;
  }, sendText: async () => undefined, answer: async () => undefined,
  markDone: async () => undefined, setWebhook: async () => undefined};
  const d = {...deps(null, NOW), telegram: tg};
  await publishDue(d);
  assert.equal(store.get(PATH)?.previewSentAt, undefined);
  await publishDue(d);
  assert.ok(store.get(PATH)?.previewSentAt);
  assert.equal(buttons, 1);
  assert.equal(store.get(PATH)?.status, "pending_approval");
});

test("publisher rechecks grid tag blocks added after preparation", async (t) => {
  const p = postDoc({pipeline: "grid", source: {kind: "wallhaven", ids: ["a", "b", "c"], tags: ["nature", "banned"]}});
  p.approval = {required: true, decision: "approve", approvedHash: p.contentHash};
  const store = installSocialDb(t, {[PATH]: p});
  const {x, creates} = fakeX();
  await publishDue(deps(x, NOW, config({blockedTags: ["BANNED"]})));
  assert.equal(store.get(PATH)?.status, "skipped");
  assert.equal(creates.length, 0);
});

test("missing reply metrics retry without overwriting an existing main sample", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({status: "posted", tweetId: "T", replyId: "R",
    postedAt: ts(NOW.getTime() - 2 * 86400000), metrics: {post: {h24: {likes: 1}}}})});
  const {x} = fakeX();
  const metrics = {impressions: 10, likes: 99, reposts: 0, replies: 0, quotes: 0, bookmarks: 0,
    linkClicks: 0, profileClicks: 0};
  x.metrics = async () => ({T: metrics, R: metrics});
  assert.equal(await measurePosts(deps(x, NOW)), 1);
  const sampled = store.get(PATH)?.metrics as {post: {h24: {likes: number}}; reply: {h24: {likes: number}}};
  assert.equal(sampled.post.h24.likes, 1);
  assert.equal(sampled.reply.h24.likes, 99);
});

test("an accepted reply with a failed Firestore commit reconciles without a second reply", async (t) => {
  const p = postDoc({status: "posted", tweetId: "P"});
  const store = installSocialDb(t, {[PATH]: p}, {failCommitAt: 2});
  const {x, creates} = fakeX({own: () => [{id: "R", text: String(p.replyText), createdAt: NOW.toISOString(),
    mediaCount: 0, replyTo: "P"}]});
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.replyStatus, "posting");
  await publishDue(deps(x, later(11)));
  assert.equal(store.get(PATH)?.replyStatus, "posted");
  assert.equal(store.get(PATH)?.replyId, "R");
  assert.equal(creates.length, 1);
});

test("prepare surfaces queue write failures so the scheduler can retry", async (t) => {
  installSocialDb(t);
  const collection = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => {
    const result = collection(name);
    if (name !== "socialPosts") return result;
    const doc = result.doc.bind(result);
    result.doc = ((id: string) => {
      const ref = doc(id);
      ref.create = async () => {
        throw Object.assign(new Error("unavailable"), {code: 14});
      };
      return ref;
    }) as typeof result.doc;
    return result;
  });
  const build = async () => ({pipeline: "still" as const, source: {kind: "prism" as const, ids: ["W"]},
    media: [{jpeg: BYTES, alt: "alt", sensitive: false}], text: "wall", replyText: "link"});
  await assert.rejects(prepareDay(deps(null, NOW), {grid: build, panorama: build, still: build, set: build}), /unavailable/);
});

test("metrics still measure an old queue document reconciled recently", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({day: "2026-01-01", status: "posted", tweetId: "T",
    postedAt: ts(NOW.getTime() - 86400000)})});
  const {x} = fakeX();
  x.metrics = async () => ({T: {impressions: 10, likes: 2, reposts: 0, replies: 0, quotes: 0, bookmarks: 0,
    linkClicks: 0, profileClicks: 0}});
  assert.equal(await measurePosts(deps(x, NOW)), 1);
  const metrics = store.get(PATH)?.metrics as {post: {h24: {likes: number}}};
  assert.equal(metrics.post.h24.likes, 2);
});

test("publish never replies to a post older than the reply window", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({status: "posted", tweetId: "OLD",
    postedAt: ts(NOW.getTime() - 4 * 86_400_000)})});
  const {x, creates} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.replyStatus, undefined);
  assert.equal(creates.length, 0);
});

test("Sunday night waits for the run after Wall of the Day is picked", async (t) => {
  const store = installSocialDb(t);
  const slots: string[] = [];
  const build = async (_day: string, _exclude: Set<string>, slot: string) => {
    slots.push(slot);
    return {pipeline: "still" as const, source: {kind: "prism" as const, ids: [`W-${slot}`]},
      media: [{jpeg: BYTES, alt: "alt", sensitive: false}], text: "wall", replyText: "link"};
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  const sunday = (hour: string) => new Date(`2026-11-15T${hour}:00:00+05:30`);
  // Saturday's 22:00 run prepares Sunday, but not the Wall of the Day post.
  await prepareDay(deps(null, new Date("2026-11-14T22:00:00+05:30")), builders);
  assert.deepEqual(slots, ["am", "noon", "set", "eve"]);
  assert.equal(store.get("socialPosts/2026-11-15_am")?.day, "2026-11-15");
  await prepareDay(deps(null, sunday("07")), builders);
  assert.deepEqual(slots, ["am", "noon", "set", "eve"]);
  await prepareDay(deps(null, sunday("10")), builders);
  assert.deepEqual(slots, ["am", "noon", "set", "eve", "night"]);
  assert.equal(store.get("socialPosts/2026-11-15_night")?.slot, "night");
});

test("runs from 21:00 IST prepare tomorrow; earlier runs prepare today", () => {
  assert.equal(prepareFor(new Date("2026-11-12T07:00:00+05:30")), "2026-11-12");
  assert.equal(prepareFor(new Date("2026-11-12T20:59:00+05:30")), "2026-11-12");
  assert.equal(prepareFor(new Date("2026-11-12T22:00:00+05:30")), "2026-11-13");
  assert.equal(prepareFor(new Date("2026-11-30T23:59:00+05:30")), "2026-12-01");
  assert.equal(prepareFor(new Date("2026-12-31T21:00:00+05:30")), "2027-01-01");
  assert.equal(prepareFor(new Date("2028-02-28T21:00:00+05:30")), "2028-02-29");
  assert.equal(prepareFor(new Date("2026-11-13T00:00:00+05:30")), "2026-11-13");
  // UTC instants stay on the same IST rule through northern DST transitions.
  assert.equal(prepareFor(new Date("2026-03-08T15:30:00Z")), "2026-03-09");
  assert.equal(prepareFor(new Date("2026-11-01T15:29:59Z")), "2026-11-01");
});

test("next-day preparation reserves walls in unfinished posts across days", async (t) => {
  installSocialDb(t, Object.fromEntries(["pending_approval", "approved", "posting", "uncertain"].map((status, i) =>
    [`socialPosts/2026-11-12_${i}`, postDoc({status, source: {kind: "prism", ids: [status]}})])));
  const now = new Date("2026-11-12T22:00:00+05:30");
  const excluded: Set<string>[] = [];
  const build = async (_day: string, exclude: Set<string>) => {
    excluded.push(new Set(exclude));
    return null;
  };
  await prepareDay(deps(null, now), {grid: build, panorama: build, still: build, set: build});
  assert.equal(excluded.length, 5);
  for (const id of ["pending_approval", "approved", "posting", "uncertain"]) assert.ok(excluded[0].has(id), id);
});

test("morning catch-up retries empty or failed night-before builds, not owner skips or X failures", async (t) => {
  const store = installSocialDb(t);
  const cfg = config({slots: {am: true, noon: true, set: false, eve: false, night: false}});
  let fail = true;
  const build = async (_day: string, _exclude: Set<string>, slot: string) => {
    if (fail) {
      if (slot === "am") throw new Error("offline");
      return null;
    }
    return {pipeline: "still" as const, source: {kind: "prism" as const, ids: [slot]},
      media: [{jpeg: BYTES, alt: "wall", sensitive: false}], text: "wall", replyText: ""};
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  await prepareDay(deps(null, new Date("2026-11-11T22:00:00+05:30"), cfg), builders);
  assert.equal(store.get(PATH)?.error, "build_failed");
  assert.equal(store.get("socialPosts/2026-11-12_noon")?.error, "no_content");
  fail = false;
  assert.deepEqual(await prepareDay(deps(null, NOW, cfg), builders), ["2026-11-12_am", "2026-11-12_noon"]);
  store.set(PATH, postDoc({status: "skipped", error: "owner_skipped"}));
  store.set("socialPosts/2026-11-12_noon", postDoc({slot: "noon", status: "failed", error: "create_refused"}));
  assert.deepEqual(await prepareDay(deps(null, NOW, cfg), builders), []);
});

test("night-before previews retry without early publication or expiry", async (t) => {
  const now = new Date("2026-12-31T22:00:00+05:30");
  const due = scheduledAt("2027-01-01", "am", () => 0.5);
  const path = "socialPosts/2027-01-01_am";
  const post = postDoc({day: "2027-01-01", status: "pending_approval", scheduledAt: ts(due.getTime()),
    replyText: "", approval: {required: true}});
  const store = installSocialDb(t, {[path]: post});
  let photos = 0;
  const tg: Telegram = {sendPhotos: async () => {
    if (++photos === 1) throw new Error("offline");
  }, sendButtons: async () => undefined, sendText: async () => undefined, answer: async () => undefined,
  markDone: async () => undefined, setWebhook: async () => undefined};
  const {x, creates} = fakeX();
  await publishDue({...deps(x, now), telegram: tg});
  assert.equal(store.get(path)?.previewSentAt, undefined);
  await publishDue({...deps(x, now), telegram: tg});
  assert.ok(store.get(path)?.previewSentAt);
  assert.equal(photos, 2);
  assert.equal(creates.length, 0);
  assert.equal(await applyPress({...press("approve", String(post.contentHash).slice(0, 12)),
    postId: "2027-01-01_am"}), "Approved.");
  await publishDue(deps(x, new Date(due.getTime() - 1)));
  assert.equal(store.get(path)?.status, "approved");
  assert.equal(creates.length, 0);
  await publishDue(deps(x, due));
  assert.equal(store.get(path)?.status, "posted");
  assert.equal(creates.length, 1);
  store.set(path, post);
  await publishDue(deps(x, new Date(due.getTime() + 2 * 3_600_000 + 1)));
  assert.equal(store.get(path)?.error, "expired");
});

test("a post with no reply text never sends a reply", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({status: "posted", tweetId: "T", replyText: ""})});
  const {x, creates} = fakeX();
  await publishDue(deps(x, NOW));
  assert.equal(store.get(PATH)?.replyStatus, undefined);
  assert.equal(creates.length, 0);
});

const pressUpdate = (data: string, from = "42") =>
  ({update_id: 9, callback_query: {id: "cb", from: {id: Number(from)}, message: {message_id: 77, chat: {id: 42}}, data}});

test("a webhook press applies at once, answers, and replaces the buttons", async (t) => {
  const store = installSocialDb(t, {"socialPosts/p1": {status: "pending_approval", contentHash: HASH, approval: {required: true}}});
  const answers: string[] = [];
  const done: Array<[number, string]> = [];
  const tg: Telegram = {sendPhotos: async () => undefined, sendButtons: async () => undefined, sendText: async () => undefined,
    answer: async (_id, text) => {
      answers.push(text);
    },
    markDone: async (id, text) => {
      done.push([id, text]);
    },
    setWebhook: async () => undefined};
  await handleTelegramUpdate(pressUpdate(`a:p1:${HASH.slice(0, 12)}`), tg, "42");
  assert.equal(store.get("socialPosts/p1")?.status, "approved");
  assert.deepEqual(answers, ["Approved."]);
  assert.deepEqual(done, [[77, "p1: Approved ✅"]]);

  // Another user's press changes nothing and gets no answer.
  store.set("socialPosts/p2", {status: "pending_approval", contentHash: HASH, approval: {required: true}});
  await handleTelegramUpdate({...pressUpdate(`a:p2:${HASH.slice(0, 12)}`, "99")}, tg, "42");
  assert.equal(store.get("socialPosts/p2")?.status, "pending_approval");
  assert.equal(answers.length, 1);

  // A stale press answers but keeps the buttons.
  await handleTelegramUpdate(pressUpdate("a:p2:ffffffffffff"), tg, "42");
  assert.equal(store.get("socialPosts/p2")?.status, "pending_approval");
  assert.equal(done.length, 1);
});

test("the webhook secret is stable per token and differs between tokens", () => {
  assert.equal(webhookSecret("a"), webhookSecret("a"));
  assert.notEqual(webhookSecret("a"), webhookSecret("b"));
  assert.match(webhookSecret("a"), /^[a-f0-9]{48}$/);
});

const BOT_TOKEN = "test-bot-token";
function webhookSetup(t: TestContext, seed: Record<string, Doc> = {}) {
  const store = installSocialDb(t, seed);
  t.mock.method(socialBotToken, "value", () => BOT_TOKEN);
  t.mock.method(socialOwnerChatId, "value", () => "42");
  const calls: Array<{method: string; body: Record<string, unknown>}> = [];
  t.mock.method(globalThis, "fetch", async (url: string | URL | Request, options?: RequestInit) => {
    calls.push({method: String(url).split("/").pop() ?? "", body: JSON.parse(String(options?.body))});
    return new Response(JSON.stringify({ok: true, result: true}));
  });
  const send = async (body: unknown, secret: string | null = webhookSecret(BOT_TOKEN), method = "POST") => {
    const statuses: number[] = [];
    await socialTelegramWebhook({body, method, headers: {},
      get: (name: string) => name.toLowerCase() === "x-telegram-bot-api-secret-token" ? secret ?? undefined : undefined,
    } as Parameters<typeof socialTelegramWebhook>[0], {
      sendStatus: (status: number) => statuses.push(status),
    } as unknown as Parameters<typeof socialTelegramWebhook>[1]);
    assert.equal(statuses.length, 1);
    return statuses[0];
  };
  return {store, calls, send};
}

test("the HTTP webhook rejects wrong secrets and methods before applying a press", async (t) => {
  const {store, calls, send} = webhookSetup(t, {"socialPosts/p1": {status: "pending_approval", contentHash: HASH}});
  const update = pressUpdate(`a:p1:${HASH.slice(0, 12)}`);
  for (const secret of [null, "", "wrong", "0".repeat(48), "é".repeat(48), `${webhookSecret(BOT_TOKEN)}x`]) {
    assert.equal(await send(update, secret), 403);
  }
  assert.equal(await send(update, webhookSecret(BOT_TOKEN), "GET"), 403);
  assert.equal(store.get("socialPosts/p1")?.status, "pending_approval");
  assert.equal(calls.length, 0);
  assert.equal(await send(update), 200);
  assert.equal(store.get("socialPosts/p1")?.status, "approved");
  assert.deepEqual(calls.map((call) => call.method), ["answerCallbackQuery", "editMessageText"]);
  assert.deepEqual(calls[1].body, {chat_id: "42", message_id: 77, text: "p1: Approved ✅"});
});

test("an empty bot token cannot authenticate with its publicly computable hash", async (t) => {
  const {store, calls, send} = webhookSetup(t, {"socialPosts/p1": {status: "pending_approval", contentHash: HASH}});
  t.mock.method(socialBotToken, "value", () => "");
  assert.equal(await send(pressUpdate(`a:p1:${HASH.slice(0, 12)}`), webhookSecret("")), 403);
  assert.equal(store.get("socialPosts/p1")?.status, "pending_approval");
  assert.deepEqual(calls, []);
});

test("equal-length webhook secrets use the timing-safe comparison", async (t) => {
  const {send} = webhookSetup(t);
  const compare = t.mock.method(crypto, "timingSafeEqual");
  assert.equal(await send({}, "0".repeat(48)), 403);
  assert.equal(await send({}), 200);
  assert.equal(compare.mock.callCount(), 2);
  for (const call of compare.mock.calls) {
    assert.deepEqual(call.arguments.map((bytes) => bytes.byteLength), [48, 48]);
  }
});

test("the HTTP webhook ignores non-owner, wrong-chat, and malformed updates", async (t) => {
  const {store, calls, send} = webhookSetup(t, {"socialPosts/p1": {status: "pending_approval", contentHash: HASH}});
  const update = pressUpdate(`a:p1:${HASH.slice(0, 12)}`);
  for (const body of [null, {}, {message: {}}, pressUpdate(update.callback_query.data, "99"),
    {...update, callback_query: {...update.callback_query, message: {message_id: 77, chat: {id: 99}}}},
    pressUpdate("a:p1:bad")]) {
    assert.equal(await send(body), 200);
  }
  assert.equal(store.get("socialPosts/p1")?.status, "pending_approval");
  assert.deepEqual(calls, []);
});

test("a thrown transaction error still returns 200 without a decision", async (t) => {
  const {store, calls, send} = webhookSetup(t, {"socialPosts/p1": {status: "pending_approval", contentHash: HASH}});
  t.mock.method(db, "runTransaction", async () => {
    throw new Error("offline");
  });
  assert.equal(await send(pressUpdate(`a:p1:${HASH.slice(0, 12)}`)), 200);
  assert.equal(store.get("socialPosts/p1")?.status, "pending_approval");
  assert.deepEqual(calls, []);
});

test("stalled Telegram acknowledgements expire within the webhook deadline", async (t) => {
  const {store, send} = webhookSetup(t, {"socialPosts/p1": {status: "pending_approval", contentHash: HASH}});
  const timeouts: number[] = [];
  t.mock.method(AbortSignal, "timeout", (ms: number) => {
    timeouts.push(ms);
    return AbortSignal.abort(new Error("timeout"));
  });
  t.mock.method(globalThis, "fetch", async (_url: unknown, options?: RequestInit) => {
    options?.signal?.throwIfAborted();
    throw new Error("expected an aborted request");
  });
  assert.equal(await send(pressUpdate(`a:p1:${HASH.slice(0, 12)}`)), 200);
  assert.equal(store.get("socialPosts/p1")?.status, "approved");
  assert.deepEqual(timeouts, [5000, 5000]);
  assert.ok(timeouts.reduce((sum, ms) => sum + ms, 0) < Number(socialTelegramWebhook.__endpoint.timeoutSeconds) * 1000);
});

test("duplicate webhook deliveries cannot repeat approvals or main/reply retry decisions", async (t) => {
  const {store, send} = webhookSetup(t);
  for (const action of ["a", "s", "r", "d", "reply-r", "reply-d"]) {
    const reply = action.startsWith("reply-");
    const code = action.slice(-1);
    const uncertain = code === "r" || code === "d";
    store.set("socialPosts/p1", {contentHash: HASH, status: uncertain ? reply ? "posted" : "uncertain" : "pending_approval",
      ...(reply ? {replyStatus: "uncertain", replyAttemptId: "A"} : uncertain ? {attemptId: "A"} : {})});
    const hash = uncertain ? uncertaintyHash(HASH, "A", reply) : HASH;
    const update = pressUpdate(`${code}:p1:${hash.slice(0, 12)}`);
    await Promise.all([send(update), send(update)]);
    const decided = store.get("socialPosts/p1");
    assert.equal(decided?.status, reply ? "posted" : code === "s" || code === "d" ? "skipped" : "approved");
    if (reply) assert.equal(decided?.replyStatus, code === "d" ? "dropped" : undefined);
    await send(update);
    assert.deepEqual(store.get("socialPosts/p1"), decided, action);
    if (code === "r") {
      store.set("socialPosts/p1", {...decided, ...(reply ? {replyStatus: "uncertain", replyAttemptId: "B"} :
        {status: "uncertain", attemptId: "B"})});
      const nextAttempt = store.get("socialPosts/p1");
      await send(update);
      assert.deepEqual(store.get("socialPosts/p1"), nextAttempt, `${action}: stale retry cannot retry a new attempt`);
    }
  }
});

test("prepare registers the v2 regional alias on every run and survives registration failure", async (t) => {
  const {store, calls} = webhookSetup(t, {"socialConfig/current": {...config({dryRun: true, slots: {am: false, noon: false, set: false, eve: true, night: false}})}});
  const env = {...process.env};
  t.after(() => {
    process.env = env;
  });
  Object.assign(process.env, {GCLOUD_PROJECT: "test-project", FIREBASE_CONFIG: JSON.stringify({projectId: "fallback-project"}),
    R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access", R2_SECRET_ACCESS_KEY: "secret",
    R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview", R2_PREVIEW_BASE_URL: "https://images.example.com"});
  t.mock.method(logger, "info", () => undefined);
  t.mock.method(globalThis, "fetch", async (url: unknown, options?: RequestInit) => {
    calls.push({method: String(url).split("/").pop() ?? "", body: JSON.parse(String(options?.body))});
    return new Response(JSON.stringify({ok: false}), {status: 500});
  });
  t.mock.method(R2Storage.prototype, "put", async () => true);
  t.mock.method(defaultBuilders, "still", async () => ({pipeline: "still", source: {kind: "prism", ids: ["W"]},
    media: [{jpeg: BYTES, alt: "alt", sensitive: false}], text: "wall", replyText: ""}));
  t.mock.timers.enable({apis: ["Date"], now: new Date("2026-12-31T22:00:00+05:30").getTime()});
  await socialPrepare.run({scheduleTime: NOW.toISOString()});
  assert.equal(store.get("socialPosts/2027-01-01_eve")?.status, "approved");
  delete process.env.GCLOUD_PROJECT;
  await socialPrepare.run({scheduleTime: NOW.toISOString()});
  assert.equal(store.has("socialPosts/2026-12-31_eve"), false);
  assert.deepEqual(store.get("socialState/dryRunSeen"), {day: "2027-01-01", ids: ["W"]});
  assert.deepEqual(calls.filter((call) => call.method === "setWebhook"), ["test-project", "fallback-project"].map((project) => ({method: "setWebhook", body: {
    url: `https://asia-south1-${project}.cloudfunctions.net/socialTelegramWebhook`,
    secret_token: webhookSecret(BOT_TOKEN), allowed_updates: ["callback_query"],
  }})));
  assert.equal(socialPrepare.__endpoint.scheduleTrigger?.schedule, "0 7,10,22 * * *");
  assert.equal(socialPrepare.__endpoint.scheduleTrigger?.timeZone, "Asia/Kolkata");
  assert.equal(socialTelegramWebhook.__endpoint.platform, "gcfv2");
  assert.deepEqual(socialTelegramWebhook.__endpoint.region, ["asia-south1"]);
  assert.deepEqual(socialTelegramWebhook.__endpoint.httpsTrigger?.invoker, ["public"]);
  assert.equal(store.has("socialState/telegram"), false);
});

test("slot times spread evenly within 15 minutes either side", () => {
  const base = Date.parse("2026-11-12T09:30:00+05:30");
  assert.equal(scheduledAt("2026-11-12", "am", () => 0).getTime(), base - JITTER_MS);
  assert.equal(scheduledAt("2026-11-12", "am", () => 0.5).getTime(), base);
  assert.equal(scheduledAt("2026-11-12", "am", () => 0.999999).getTime() <= base + JITTER_MS, true);
  assert.equal(JITTER_MS, 15 * 60_000);
});

test("a dry-run trigger rebuilds unposted posts with new walls; a live run never does", async (t) => {
  const day = postDay(NOW);
  const store = installSocialDb(t, {
    [`socialPosts/${day}_am`]: postDoc({slot: "am", status: "dry_run", source: {kind: "prism", ids: ["OLD"]}}),
    [`socialPosts/${day}_noon`]: postDoc({slot: "noon", status: "posted", tweetId: "T", source: {kind: "prism", ids: ["LIVE"]}}),
  });
  const excluded: string[][] = [];
  const build = async (_day: string, exclude: Set<string>, slot: string) => {
    excluded.push([...exclude]);
    return {pipeline: "still" as const, source: {kind: "prism" as const, ids: [`NEW-${slot}`]},
      media: [{jpeg: BYTES, alt: "alt", sensitive: false}], text: "wall", replyText: ""};
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  await prepareDay(deps(null, NOW, config({dryRun: true})), builders);
  const am = store.get(`socialPosts/${day}_am`);
  assert.deepEqual((am?.source as {ids: string[]}).ids, ["NEW-am"]);
  assert.ok(excluded[0].includes("OLD"), "the replaced wall is not picked again");
  assert.equal(store.get(`socialPosts/${day}_noon`)?.status, "posted", "a posted doc is never rebuilt");

  const before = JSON.stringify(store.get(`socialPosts/${day}_am`));
  await prepareDay(deps(null, NOW, config({dryRun: false})), builders);
  assert.equal(JSON.stringify(store.get(`socialPosts/${day}_am`)), before, "a live run keeps existing posts");
});

test("dry-run rebuild preserves a post claimed after the prepare query", async (t) => {
  for (const unknown of [false, true]) {
    await t.test(unknown ? "unknown create" : "accepted create", async (t) => {
      const store = installSocialDb(t, {[PATH]: postDoc()});
      const {x, creates} = fakeX(unknown ? {create: async () => {
        throw new XError("unknown", 0, true);
      }} : {});
      const collection = db.collection.bind(db);
      t.mock.method(db, "collection", (name: string) => {
        const result = collection(name);
        if (name !== "socialPosts") return result;
        const where = result.where.bind(result);
        result.where = ((field, op, value) => {
          const query = where(field, op, value);
          if (field === "day") {
            const get = query.get.bind(query);
            query.get = async () => {
              const snapshot = await get();
              await publishDue(deps(x, NOW));
              return snapshot;
            };
          }
          return query;
        }) as typeof result.where;
        return result;
      });
      let builds = 0;
      const build = async () => {
        builds++;
        return null;
      };
      await prepareDay(deps(null, NOW, config({dryRun: true,
        slots: {am: true, noon: false, set: false, eve: false, night: false}})), {grid: build, panorama: build, still: build, set: build});
      assert.equal(creates.length, 1);
      assert.equal(store.get(PATH)?.status, unknown ? "posting" : "posted");
      assert.ok(store.get(PATH)?.dispatchedAt);
      assert.equal(builds, 0, "the claimed slot must not be rebuilt");
    });
  }
});

test("dry-run rebuild preserves uncertain history after owner drop or retry", async (t) => {
  for (const action of ["drop", "retry"] as const) {
    await t.test(action, async (t) => {
      const store = installSocialDb(t, {[PATH]: postDoc()});
      const {x} = fakeX({create: async () => {
        throw new XError("unknown", 0, true);
      }});
      await publishDue(deps(x, NOW));
      await publishDue(deps(x, later(31)));
      assert.equal(store.get(PATH)?.status, "uncertain");
      const post = store.get(PATH) as Doc;
      await applyPress({...press(action, uncertaintyHash(String(post.contentHash), String(post.attemptId)).slice(0, 12)),
        postId: PATH.split("/")[1]});
      assert.equal(store.get(PATH)?.status, action === "drop" ? "skipped" : "approved");
      const before = store.get(PATH);
      let builds = 0;
      const build = async () => {
        builds++;
        return null;
      };
      await prepareDay(deps(null, NOW, config({dryRun: true,
        slots: {am: true, noon: false, set: false, eve: false, night: false}})), {grid: build, panorama: build, still: build, set: build});
      assert.deepEqual(store.get(PATH), before);
      assert.equal(builds, 0);
    });
  }
});

test("repeated dry runs never show a wall from any earlier run that day", async (t) => {
  const store = installSocialDb(t);
  const pool = "ABCDEFGHIJKLMNOP".split("");
  // Like the toplist: always the first wall that is not excluded.
  const build = async (_day: string, exclude: Set<string>, slot: string) => {
    const id = pool.find((wall) => !exclude.has(wall));
    return id ? {pipeline: "still" as const, source: {kind: "prism" as const, ids: [id]},
      media: [{jpeg: BYTES, alt: slot, sensitive: false}], text: "wall", replyText: ""} : null;
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  const shown: string[] = [];
  // The repeat showed on the third run: A, B, A. Three runs prove every earlier run is remembered.
  for (let run = 0; run < 3; run++) {
    const now = new Date(run === 0 ? "2026-11-11T22:00:00+05:30" : "2026-11-12T07:00:00+05:30");
    await prepareDay(deps(null, now, config({dryRun: true})), builders);
    for (const [key, doc] of store) {
      if (key.startsWith("socialPosts/")) shown.push(...(doc.source as {ids: string[]}).ids);
    }
  }
  assert.equal(new Set(shown).size, shown.length, `a wall came back: ${shown.join(",")}`);
  assert.equal(shown.length, 15);
});

test("a failed dry-run history save cannot erase the previous preview's ids", async (t) => {
  const day = postDay(NOW);
  const store = installSocialDb(t, {
    [PATH]: postDoc({source: {kind: "prism", ids: ["A"]}}),
    "socialState/dryRunSeen": {day, ids: ["B"]},
  });
  const collection = db.collection.bind(db);
  let fail = true;
  t.mock.method(db, "collection", (name: string) => {
    const result = collection(name);
    if (name !== "socialState") return result;
    const doc = result.doc.bind(result);
    result.doc = ((id: string) => {
      const ref = doc(id);
      const set = ref.set.bind(ref);
      if (id === "dryRunSeen") {
        ref.set = (async (...args: Parameters<typeof set>) => {
          if (fail) {
            fail = false;
            throw new Error("history unavailable");
          }
          return set(...args);
        }) as typeof ref.set;
      }
      return ref;
    }) as typeof result.doc;
    return result;
  });
  const build = async (_day: string, exclude: Set<string>) => {
    const id = ["A", "B", "C"].find((wall) => !exclude.has(wall));
    return id ? {pipeline: "still" as const, source: {kind: "prism" as const, ids: [id]},
      media: [{jpeg: BYTES, alt: "wall", sensitive: false}], text: "wall", replyText: ""} : null;
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  const dry = deps(null, NOW, config({dryRun: true,
    slots: {am: true, noon: false, set: false, eve: false, night: false}}));
  await assert.rejects(prepareDay(dry, builders), /history unavailable/);
  await prepareDay(dry, builders);
  assert.deepEqual((store.get(PATH)?.source as {ids: string[]}).ids, ["C"]);
});

test("live preparation ignores dry-run history and does not change it", async (t) => {
  const history = {day: postDay(NOW), ids: ["A"]};
  const store = installSocialDb(t, {"socialState/dryRunSeen": history});
  const build = async (_day: string, exclude: Set<string>) => {
    assert.ok(!exclude.has("A"));
    return {pipeline: "still" as const, source: {kind: "prism" as const, ids: ["A"]},
      media: [{jpeg: BYTES, alt: "wall", sensitive: false}], text: "wall", replyText: ""};
  };
  await prepareDay(deps(null, NOW, config({slots: {am: true, noon: false, set: false, eve: false, night: false}})),
    {grid: build, panorama: build, still: build, set: build});
  assert.deepEqual((store.get(PATH)?.source as {ids: string[]}).ids, ["A"]);
  assert.deepEqual(store.get("socialState/dryRunSeen"), history);
});

test("dry-run history resets when the prepared day changes at 21:00 IST", async (t) => {
  const before = new Date("2026-11-12T15:29:59Z");
  const after = new Date("2026-11-12T15:30:00Z");
  assert.notEqual(prepareFor(before), prepareFor(after));
  const store = installSocialDb(t, {"socialState/dryRunSeen": {day: prepareFor(before), ids: ["A"]}});
  const build = async (_day: string, exclude: Set<string>) => {
    const id = exclude.has("A") ? "B" : "A";
    return {pipeline: "still" as const, source: {kind: "prism" as const, ids: [id]},
      media: [{jpeg: BYTES, alt: "wall", sensitive: false}], text: "wall", replyText: ""};
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  const cfg = config({dryRun: true, slots: {am: true, noon: false, set: false, eve: false, night: false}});
  await prepareDay(deps(null, before, cfg), builders);
  assert.deepEqual((store.get(`socialPosts/${prepareFor(before)}_am`)?.source as {ids: string[]}).ids, ["B"]);
  await prepareDay(deps(null, after, cfg), builders);
  assert.deepEqual((store.get(`socialPosts/${prepareFor(after)}_am`)?.source as {ids: string[]}).ids, ["A"]);
  await prepareDay(deps(null, after, cfg), builders);
  assert.deepEqual(store.get("socialState/dryRunSeen"), {day: prepareFor(after), ids: ["A"]});
});

test("Wallhaven reads four search pages, deduplicates, and keeps the detail budget", async (t) => {
  const requests: URL[] = [];
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    const url = new URL(String(input));
    assert.equal(url.origin, "https://wallhaven.cc");
    requests.push(url);
    // Page 1 of each range repeats the same ids, so deduplication is visible; page 2 adds new ones.
    const page2 = url.searchParams.get("page") === "2" ? `${url.searchParams.get("topRange")}x` : "";
    return {ok: true, json: async () => ({data: Array.from({length: 24}, (_, i) =>
      ({id: `w${page2}${i}`, purity: "sfw"}))})} as Response;
  });
  const candidates = await wallhavenCandidates();
  assert.equal(candidates.length, 72);
  assert.deepEqual(requests.map((url) => [url.searchParams.get("topRange"), url.searchParams.get("page")]),
    [["3d", "1"], ["1w", "1"], ["3d", "2"], ["1w", "2"]]);
  const budget = GRID_DETAIL_BUDGET;
  const d = await gridDeps(candidates, Object.fromEntries(candidates.slice(0, budget).map(({id}) => [id, ["loli"]])));
  const details = t.mock.fn(d.details);
  // Safe walls exist later, but rejection-heavy pools deliberately stop at the request budget.
  assert.equal(await gridContent("2026-11-12", new Set(), {sketchyPerPost: 2, blockedTags: []},
    {...d, details}), null);
  assert.equal(details.mock.callCount(), budget);
  details.mock.resetCalls();
  const content = await gridContent("2026-11-12", new Set(candidates.slice(0, budget).map(({id}) => id)),
    {sketchyPerPost: 2, blockedTags: []}, {...d, details});
  assert.deepEqual(content?.source.ids, candidates.slice(budget, budget + 3).map(({id}) => id));
  assert.equal(details.mock.callCount(), 3, "excluded ids do not consume the detail budget");
});

test("new toplist pages cannot starve the original weekly fallback of its detail budget", async (t) => {
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    const query = new URL(String(input)).searchParams;
    const weekly = query.get("topRange") === "1w";
    const second = query.get("page") === "2";
    const count = second ? 24 : weekly ? 3 : 12;
    const prefix = second ? "reject2" : weekly ? "safe" : "reject1";
    return {ok: true, json: async () => ({data: Array.from({length: count}, (_, i) =>
      ({id: `${prefix}${i}`, purity: "sfw"}))})} as Response;
  });
  const candidates = await wallhavenCandidates();
  const d = await gridDeps(candidates, Object.fromEntries(candidates.filter(({id}) => id.startsWith("reject"))
    .map(({id}) => [id, ["loli"]])));
  const details = t.mock.fn(d.details);
  const content = await gridContent("2026-11-12", new Set(), {sketchyPerPost: 2, blockedTags: []}, {...d, details});
  assert.deepEqual(content?.source.ids, ["safe0", "safe1", "safe2"]);
  assert.equal(details.mock.callCount(), 15);
});

test("caption lists rotate for two weeks, no grid or panorama line repeats, and every caption fits on X", () => {
  for (const lines of [GRID_LINES, PANORAMA_LINES]) {
    assert.equal(lines.length, 14);
    assert.equal(new Set(lines).size, 14);
  }
  // An odd length puts every tail in both arms of the hashtag test.
  for (const lines of [STILL_TAILS, DARK_STILL_TAILS, STILL_TAILS.filter((l) => !l.includes("prism"))]) assert.equal(lines.length % 2, 1);
  for (const line of [...GRID_LINES, ...PANORAMA_LINES]) assert.ok(xWeightedLength(line) <= 280, line);
  assert.ok(![...GRID_LINES, ...STILL_TAILS, ...DARK_STILL_TAILS].some((line) => /https?:|#/.test(line)), "only hashtagLine adds a hashtag");
});

test("still captions are the lowercase title over a tail, and a light wall never claims true black", () => {
  const days = Array.from({length: 14}, (_, i) => `2026-11-${String(10 + i).padStart(2, "0")}`);
  const light = days.map((day) => stillCaption("Rose Arch · Sunrise", day, 0, false));
  assert.ok(light.every((text) => text.startsWith("rose arch · sunrise")));
  assert.ok(!light.some((text) => /oled/i.test(text)));
  assert.ok(days.some((day) => stillCaption("Deep Lure · Jade", day, 0, true).includes("oled")));
  assert.ok(light.includes("rose arch · sunrise"), "some posts are the title alone");
});

test("the hashtag test tags one still a day, and every still theme falls in both arms", () => {
  assert.equal(THEMES.length % 2, 1);
  assert.equal(FRANCHISES.length % 2, 1);
  const arms = new Map<string, Set<boolean>>();
  for (let i = 0; i < 2 * THEMES.length * FRANCHISES.length; i++) {
    const day = new Date(Date.parse("2026-12-25T00:00:00Z") + i * 86_400_000).toISOString().slice(0, 10);
    const captions = [0, 1].map((salt) => themedStillCaption(stillTheme(day, salt).name, day, salt));
    assert.equal(captions.filter((text) => text.endsWith("\n#wallpaper")).length, 1, day);
    assert.equal(captions.filter((text) => text.includes("#")).length, 1, day);
    captions.forEach((text, salt) => {
      const key = `${salt} ${text.split("\n")[0]}`;
      arms.set(key, (arms.get(key) ?? new Set()).add(text.includes("#")));
    });
  }
  for (const [key, seen] of arms) assert.equal(seen.size, 2, key);
});

test("every day has a franchise still, and no still shares a theme with the set, its fallbacks or the day before", () => {
  const franchises = new Set(FRANCHISES.map((theme) => theme.name));
  const count: Record<string, number> = {};
  let before: string[] = [];
  for (let i = 0; i < 2 * THEMES.length * FRANCHISES.length; i++) {
    const day = new Date(Date.parse("2026-12-25T00:00:00Z") + i * 86_400_000).toISOString().slice(0, 10);
    const [eve, night] = [stillTheme(day, 0).name, stillTheme(day, 1).name];
    assert.ok(franchises.has(eve), day);
    assert.equal(new Set([eve, night, ...setThemes(day).map((theme) => theme.name)]).size, 5, day);
    assert.ok(eve !== before[0] && night !== before[1], `${day}: a theme never runs twice in a row in one slot`);
    before = [eve, night];
    count[eve] = (count[eve] ?? 0) + 1;
  }
  assert.ok(count["star wars"] > 1.5 * count["spider-man"], "the best franchises come more often");
});

test("walls that keep failing the tag checks do not use up a still's budget", async () => {
  const rejects = Array.from({length: 12}, (_, i) => ({id: `r${i}`, purity: "sfw"}));
  const d = await themeDeps([...rejects, {id: "good", purity: "sfw"}],
    {tags: Object.fromEntries(rejects.map(({id}) => [id, ["Batman", "cleavage"]]))});
  assert.deepEqual((await themedStillContent("2026-11-14", new Set(), {blockedTags: []}, 0, d))?.source.ids, ["good"]);
});

test("stillContent ignores malformed titles and supports non-Studio WOTD walls", async (t) => {
  const day = "2026-11-15";
  const store = installSocialDb(t);
  const jpeg = await sharp({create: {width: 4, height: 6, channels: 3, background: "black"}}).jpeg().toBuffer();
  t.mock.method(globalThis, "fetch", async () => new Response(new Uint8Array(jpeg)));
  for (const origin of ["studio", "user"]) {
    for (const title of [undefined, null, 42, {name: "Bad title"}, "", "  ", "Deep Lure · Jade"]) {
      store.set("walls/W1", {review: true, origin, title, aiPrompt: "Quiet water, at night", wallpaper_url: "https://example.test/wall.jpg"});
      store.set("wall_of_the_day/current", {wallId: "W1", date: ts(Date.parse(`${day}T00:00:00Z`))});
      const content = await stillContent(day, new Set(), {wotd: true, salt: 0});
      assert.ok(content);
      // An untitled community wall gets no second "wall of the day" line.
      const expected = typeof title === "string" && title.trim() ? `${title.toLowerCase()}\n` :
        origin === "studio" ? "quiet water\n" : "";
      assert.equal(content.text, `wall of the day ✨\n${expected}lock screen or home screen?`);
      assertFits(content);
    }
  }
});

test("still and WOTD captions bound long titles by weighted length without splitting code points", async (t) => {
  const day = "2026-11-15";
  const store = installSocialDb(t);
  const jpeg = await sharp({create: {width: 4, height: 6, channels: 3, background: "black"}}).jpeg().toBuffer();
  t.mock.method(globalThis, "fetch", async () => new Response(new Uint8Array(jpeg)));
  for (const title of ["A".repeat(300), "山".repeat(150), "🌌".repeat(150)]) {
    store.set("walls/W1", {review: true, title, wallpaper_url: "https://example.test/wall.jpg"});
    store.set("wall_of_the_day/current", {wallId: "W1", date: ts(Date.parse(`${day}T00:00:00Z`))});
    const content = await stillContent(day, new Set(), {wotd: true, salt: 0});
    assert.ok(content);
    assertFits(content);
    assert.ok(content.text.endsWith("\nlock screen or home screen?"));
    assert.ok(!/\p{Cs}/u.test(content.text), "no broken surrogate pair");
    for (let salt = 0; salt < 14; salt++) {
      for (const dark of [false, true]) {
        const text = stillCaption(title, day, salt, dark);
        assertFits({...content, text});
        assert.ok(!/\p{Cs}/u.test(text));
      }
    }
  }
});

test("approval hashes and reconciliation preserve multiline captions, punctuation, emoji and hashtags", async (t) => {
  const text = "deep lure · jade ✨ & <light>\n#amoled #wallpaper";
  const post = postDoc({text, replyText: "", approval: {required: true}});
  const store = installSocialDb(t, {[PATH]: {...post, status: "pending_approval"}});
  await applyPress({...press("approve", String(post.contentHash).slice(0, 12)), postId: PATH.split("/")[1]});
  assert.equal((store.get(PATH)?.approval as Doc).approvedHash, post.contentHash);
  const {x, creates} = fakeX({
    create: async () => {
      throw new XError("x", 0, true);
    },
    own: () => [{id: "T9", text: "deep lure · jade ✨ &amp; &lt;light&gt;\n#amoled #wallpaper\nhttps://t.co/xyz",
      createdAt: NOW.toISOString(), mediaCount: 1, mediaIds: ["M1"], replyTo: null}],
  });
  await publishDue(deps(x, NOW));
  await publishDue(deps(x, later(11)));
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(store.get(PATH)?.tweetId, "T9");
  assert.equal(creates.length, 1);
  assert.equal(creates[0].text, text);
  assert.notEqual(contentHash([sha(BYTES)], text.replace("\n", " "), ""), contentHash([sha(BYTES)], text, ""));
});

test("a failed page-2 search keeps the page-1 walls; a failed page-1 search still fails", async (t) => {
  let failPage = "2";
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    const query = new URL(String(input)).searchParams;
    if (query.get("page") === failPage) return {ok: false, status: 429, json: async () => ({})} as Response;
    return {ok: true, json: async () => ({data: [{id: `${query.get("topRange")}p${query.get("page")}`, purity: "sfw"}]})} as
      Response;
  });
  assert.deepEqual((await wallhavenCandidates()).map(({id}) => id), ["3dp1", "1wp1"]);
  failPage = "1";
  await assert.rejects(wallhavenCandidates());
});

test("a pool where the first 15 candidates fail still fills the grid", async () => {
  const candidates = Array.from({length: 20}, (_, i) => ({id: `c${i}`, purity: "sketchy"}));
  const d = await gridDeps(candidates, Object.fromEntries(candidates.slice(0, 16).map(({id}) => [id, ["loli"]])));
  const content = await gridContent("2026-11-12", new Set(), {sketchyPerPost: 3, blockedTags: []}, d);
  assert.deepEqual(content?.source.ids, ["c16", "c17", "c18"]);
});

test("Wallhaven never requests NSFW and caps a rejection-heavy run at 34 API calls", async (t) => {
  const requests: URL[] = [];
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    const url = new URL(String(input));
    assert.equal(url.origin, "https://wallhaven.cc");
    requests.push(url);
    if (url.pathname.endsWith("/search")) {
      assert.equal(url.searchParams.get("purity"), "110");
      return Response.json({data: [{id: "nsfw", purity: "nsfw"},
        ...Array.from({length: 40}, (_, i) => ({id: `w${i}`, purity: "sfw"}))]});
    }
    return Response.json({data: {purity: "sfw", tags: [{name: "loli"}]}});
  });
  const candidates = await wallhavenCandidates();
  assert.ok(!candidates.some(({id}) => id === "nsfw"));
  const d = await gridDeps(candidates);
  assert.equal(await gridContent("2026-11-12", new Set(), {sketchyPerPost: 2, blockedTags: []},
    {...d, details: wallhavenDetails}), null);
  assert.equal(requests.filter((url) => url.pathname.endsWith("/search")).length, 4);
  assert.equal(requests.filter((url) => url.pathname.includes("/w/")).length, 30);
  assert.equal(requests.length, 34);
  assert.ok(requests.length < 45);
});

test("grid rejects NSFW or changed detail purity before downloading", async (t) => {
  const d = await gridDeps([{id: "bad", purity: "sfw"}, {id: "s1", purity: "sketchy"},
    {id: "s2", purity: "sketchy"}, {id: "s3", purity: "sketchy"},
    {id: "w1", purity: "sfw"}, {id: "w2", purity: "sfw"}]);
  for (const purity of ["nsfw", "sketchy", "unknown"]) {
    const download = t.mock.fn(d.download);
    const content = await gridContent("2026-11-12", new Set(), {sketchyPerPost: 1, blockedTags: []}, {...d,
      download, details: async (id) => ({...await d.details(id), ...(id === "bad" ? {purity} : {})})});
    assert.deepEqual(content?.source.ids, ["s1", "w1", "w2"]);
    assert.equal(download.mock.callCount(), 3);
  }
});

test("the grid stops at its deadline, even with a check in flight", async () => {
  const candidates = Array.from({length: 10}, (_, i) => ({id: `s${i}`, purity: "sfw"}));
  const d = await gridDeps(candidates);
  let downloads = 0;
  const slow = {...d, deadlineMs: 50, download: async () => {
    // The first download passes; the second hangs far past the deadline.
    if (++downloads === 1) return d.download();
    return new Promise<Buffer>(() => undefined);
  }};
  const started = Date.now();
  assert.equal(await gridContent("2026-11-12", new Set(), {sketchyPerPost: 2, blockedTags: []}, slow), null);
  assert.ok(Date.now() - started < 2000, "returned at the deadline, not after the hanging download");
  assert.equal(downloads, 2);
});

// ---------- weekly themed set and themed stills ----------

/** Wallhaven deps where every id downloads its own noise image, except ids listed in `same` share one picture. */
async function themeDeps(candidates: Array<{id: string; purity: string}>, opts: {same?: string[];
  flagHint?: string[]; tags?: Record<string, string[]>} = {}) {
  const shared = await sharp({create: {width: 90, height: 160, channels: 3, background: {r: 0, g: 0, b: 0},
    noise: {type: "gaussian", mean: 128, sigma: 60}}}).jpeg().toBuffer();
  const images = new Map<string, Buffer>();
  for (const {id} of candidates) {
    images.set(id, opts.same?.includes(id) ? shared : await sharp({create: {width: 90, height: 160, channels: 3,
      background: {r: 0, g: 0, b: 0}, noise: {type: "gaussian", mean: 128, sigma: 60}}}).jpeg().toBuffer());
  }
  const queries: string[] = [];
  return {
    queries,
    candidates: async (query: string) => {
      queries.push(query);
      return candidates;
    },
    details: async (id: string): Promise<WallhavenWall> => ({id, purity: candidates.find((c) => c.id === id)?.purity ?? "sfw",
      path: `https://w.wallhaven.cc/full/${id}.jpg`, tags: opts.tags?.[id] ?? ["landscape", "digital art"]}),
    download: async (url: string) => images.get(url.split("/").pop()!.replace(".jpg", ""))!,
    annotate: async (jpeg: Buffer) => ({safeSearchAnnotation: {adult: opts.flagHint?.some((id) => images.get(id) === jpeg) ?
      "POSSIBLE" : "VERY_UNLIKELY", racy: "VERY_UNLIKELY", violence: "VERY_UNLIKELY", medical: "VERY_UNLIKELY"}}) as never,
  };
}

test("a set takes 12 SFW walls of one theme, without flag hints, sketchy walls or re-uploads", async () => {
  const candidates = [{id: "k1", purity: "sketchy"}, ...Array.from({length: 20}, (_, i) => ({id: `w${i}`, purity: "sfw"}))];
  const d = await themeDeps(candidates, {same: ["w0", "w1"], flagHint: ["w2"]});
  const content = await setContent("2026-11-14", new Set(["w3"]), {blockedTags: []}, d);
  assert.ok(content);
  assert.equal(content.pipeline, "set");
  assert.equal(content.media.length, SET_SIZE);
  for (const id of ["k1", "w1", "w2", "w3"]) assert.ok(!content.source.ids.includes(id), id);
  assert.ok(content.source.ids.includes("w0"), "the first copy of a re-upload stays");
  assert.ok(content.media.every((m) => m.sensitive === false));
  const theme = rotate(THEMES, "2026-11-14");
  assert.deepEqual(d.queries, [theme.query]);
  assert.equal(content.text, `12 ${theme.name} wallpapers, all digital art\nwhich one is yours? 👇`);
  assertFits(content);

  // Fewer than SET_MIN passing walls makes no set.
  const few = await themeDeps(Array.from({length: SET_MIN - 1}, (_, i) => ({id: `f${i}`, purity: "sfw"})));
  assert.equal(await setContent("2026-11-14", new Set(), {blockedTags: []}, few), null);
});

test("consecutive Saturdays still reach every theme", () => {
  const saturdays = Array.from({length: THEMES.length}, (_, i) =>
    new Date(Date.parse("2026-11-14T00:00:00Z") + i * 7 * 86_400_000).toISOString().slice(0, 10));
  assert.equal(new Set(saturdays.map((day) => rotate(THEMES, day).name)).size, THEMES.length);
});

test("theme searches read SFW favourites page by page until enough unposted walls", async (t) => {
  const requests: URL[] = [];
  let full = true;
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) => {
    const url = new URL(String(input));
    requests.push(url);
    const page = url.searchParams.get("page");
    const count = full ? 24 : 2;
    return {ok: true, json: async () => ({data: [...Array.from({length: count}, (_, i) => ({id: `p${page}w${i}`,
      purity: "sfw"})), {id: `n${page}`, purity: "nsfw"}]})} as Response;
  });
  // Page 1 is all posted, so page 2 is read; 48 walls leave 24 unposted, enough for the default want.
  const posted = new Set(Array.from({length: 24}, (_, i) => `p1w${i}`));
  const walls = await wallhavenThemeCandidates("sunset -women", Infinity, posted);
  assert.equal(walls.length, 48);
  assert.ok(walls.every((w) => w.purity === "sfw"));
  assert.deepEqual(requests.map((url) => [url.searchParams.get("q"), url.searchParams.get("purity"),
    url.searchParams.get("sorting"), url.searchParams.get("ratios"), url.searchParams.get("page")]),
  [["sunset -women", "100", "favorites", "portrait", "1"], ["sunset -women", "100", "favorites", "portrait", "2"]]);
  // A short page is the end of the theme.
  requests.length = 0;
  full = false;
  await wallhavenThemeCandidates("x", Infinity, new Set(), 100);
  assert.equal(requests.length, 1);
  // Never past THEME_PAGES, however much is posted.
  requests.length = 0;
  full = true;
  await wallhavenThemeCandidates("x", Infinity, new Set(), 10_000);
  assert.equal(requests.length, THEME_PAGES);
});

test("a themed still is the top unposted wall of a theme other than the set's", async () => {
  const d = await themeDeps([{id: "top", purity: "sfw"}, {id: "next", purity: "sfw"}], {flagHint: ["next"]});
  const day = "2026-11-14";
  const eve = await themedStillContent(day, new Set(), {blockedTags: []}, 0, d);
  assert.deepEqual(eve?.source, {kind: "wallhaven", ids: ["top"], tags: ["landscape", "digital art"]});
  assert.ok(eve?.text.startsWith(stillTheme(day, 0).name));
  assert.equal(await themedStillContent(day, new Set(["top"]), {blockedTags: []}, 1, d), null,
    "a wall with a flag hint never becomes a still");
  const themes = [rotate(THEMES, day).query, stillTheme(day, 0).query, stillTheme(day, 1).query];
  assert.equal(new Set(themes).size, 3);
  assert.deepEqual(d.queries, themes.slice(1));
});

test("the set slot runs every day, and posts wait for approval only when the config asks", async (t) => {
  const store = installSocialDb(t);
  const slots: string[] = [];
  const build = (kind: "prism" | "wallhaven") => async (_day: string, _exclude: Set<string>, slot: string) => {
    slots.push(slot);
    return {pipeline: "still" as const, source: {kind, ids: [`W-${slot}`]},
      media: [{jpeg: BYTES, alt: "alt", sensitive: false}], text: "wall", replyText: ""};
  };
  const builders = {grid: build("wallhaven"), panorama: build("prism"), still: build("wallhaven"), set: build("wallhaven")};
  await prepareDay(deps(null, NOW), builders);
  assert.deepEqual(slots, ["am", "noon", "set", "eve", "night"], "Thursday has a set too");
  slots.length = 0;
  // Friday's 22:00 run prepares Saturday.
  await prepareDay(deps(null, new Date("2026-11-13T22:00:00+05:30")), builders);
  assert.deepEqual(slots, ["am", "noon", "set", "eve", "night"]);
  for (const slot of slots) assert.equal(store.get(`socialPosts/2026-11-14_${slot}`)?.status, "approved", slot);
  await prepareDay(deps(null, new Date("2026-11-14T22:00:00+05:30"), config({requireApproval: true})), builders);
  assert.equal(store.get("socialPosts/2026-11-15_noon")?.status, "pending_approval");
  const at = (store.get("socialPosts/2026-11-14_set")?.scheduledAt as admin.firestore.Timestamp).toMillis();
  assert.ok(Math.abs(at - Date.parse("2026-11-14T15:00:00+05:30")) <= JITTER_MS);
});

test("the still builder falls back to a Studio wall when Wallhaven fails", async (t) => {
  const store = installSocialDb(t);
  const jpeg = await sharp({create: {width: 4, height: 6, channels: 3, background: "black"}}).jpeg().toBuffer();
  store.set("walls/S1", {review: true, origin: "studio", title: "Deep Lure · Jade", aiPrompt: "Quiet water",
    wallpaper_url: "https://example.test/wall.jpg"});
  t.mock.method(globalThis, "fetch", async (input: string | URL | Request) =>
    String(input).startsWith("https://wallhaven.cc") ? new Response("busy", {status: 429}) :
      new Response(new Uint8Array(jpeg)));
  const content = await defaultBuilders.still("2026-11-12", new Set(), "eve", config());
  assert.deepEqual(content?.source, {kind: "prism", ids: ["S1"]});
});

test("Telegram splits a set into even albums with the caption on the first", async () => {
  const calls: Array<{method: string; form: FormData}> = [];
  const client = telegramClient("T", "42", async (url, init) => {
    calls.push({method: String(url).split("/").pop() ?? "", form: init?.body as FormData});
    return new Response(JSON.stringify({ok: true, result: {}}));
  });
  const photos = Array.from({length: 11}, (_, i) => Buffer.from(`p${i}`));
  await client.sendPhotos("caption", photos);
  assert.deepEqual(calls.map((c) => c.method), ["sendMediaGroup", "sendMediaGroup"]);
  const media = calls.map((c) => JSON.parse(String(c.form.get("media"))));
  assert.deepEqual(media.map((m) => m.length), [6, 5]);
  assert.equal(media[0][0].caption, "caption");
  assert.ok(media.flat().filter((m) => m.caption).length === 1);
  calls.length = 0;
  await client.sendPhotos("one", [Buffer.from("x")]);
  assert.deepEqual(calls.map((c) => c.method), ["sendPhoto"]);
  assert.equal(calls[0].form.get("caption"), "one");
});

test("Wallhaven builder deadlines include candidate searches", async () => {
  const d = await gridDeps([]);
  const candidates = async () => new Promise<Array<{id: string; purity: string}>>(() => undefined);
  const options = {...d, candidates, deadlineMs: 20};
  const builds = [
    () => gridContent("2026-11-14", new Set(), {sketchyPerPost: 2, blockedTags: []}, options),
    () => setContent("2026-11-14", new Set(), {blockedTags: []}, options),
    () => themedStillContent("2026-11-14", new Set(), {blockedTags: []}, 0, options),
  ];
  for (const build of builds) {
    let timer: NodeJS.Timeout | undefined;
    const result = await Promise.race([build(), new Promise<string>((resolve) => {
      timer = setTimeout(() => resolve("deadline ignored"), 150);
    })]).finally(() => clearTimeout(timer));
    assert.equal(result, null);
  }
});

test("Telegram preserves every photo and captions once for all supported carousel sizes", async () => {
  for (let count = 0; count <= 20; count++) {
    const calls: Array<{method: string; form: FormData}> = [];
    const client = telegramClient("T", "42", async (url, init) => {
      calls.push({method: String(url).split("/").pop() ?? "", form: init?.body as FormData});
      return Response.json({ok: true, result: {}});
    });
    await client.sendPhotos("c".repeat(1100), Array.from({length: count}, (_, i) => Buffer.from(`photo${i}`)));
    const received: string[] = [];
    const captions: string[] = [];
    for (const {method, form} of calls) {
      assert.equal(form.get("chat_id"), "42");
      if (method === "sendPhoto") {
        assert.equal(count, 1);
        received.push(await (form.get("photo") as Blob).text());
        captions.push(String(form.get("caption")));
      } else {
        assert.equal(method, "sendMediaGroup");
        const media: Array<{media: string; caption?: string}> = JSON.parse(String(form.get("media")));
        assert.ok(media.length >= 2 && media.length <= 10);
        for (const photo of media) {
          received.push(await (form.get(photo.media.replace("attach://", "")) as Blob).text());
          if (photo.caption) captions.push(photo.caption);
        }
      }
    }
    assert.deepEqual(received, Array.from({length: count}, (_, i) => `photo${i}`));
    assert.deepEqual(captions, count ? ["c".repeat(1024)] : []);
  }
});

test("a 12-image set uploads every image and reconciles only the complete carousel", async (t) => {
  const base = postDoc({pipeline: "set", slot: "set", source: {kind: "wallhaven", ids: ["set-wall"]}, replyText: ""});
  const media = Array.from({length: 12}, (_, i) => ({...(base.media as Doc[])[0], alt: `wall ${i + 1}`}));
  const post = postDoc({...base, media, approval: {required: true}});
  (post.approval as Doc).approvedHash = post.contentHash;
  (post.approval as Doc).decision = "approve";
  const store = installSocialDb(t, {[PATH]: post});
  const ids = Array.from({length: 12}, (_, i) => `M${i}`);
  let uploaded = 0;
  let metadata = 0;
  const own: XOwnPost[] = [];
  const {x, creates} = fakeX({create: async () => {
    throw new XError("unknown", 0, true);
  }, own: () => own});
  x.uploadImage = async () => ids[uploaded++];
  x.setMediaMetadata = async (id, alt) => {
    assert.equal(id, ids[metadata]);
    assert.equal(alt, `wall ${++metadata}`);
  };
  await publishDue(deps(x, NOW));
  assert.equal(uploaded, 12);
  assert.equal(metadata, 12);
  assert.deepEqual(creates[0].options.mediaIds, ids);
  own.push({id: "wrong", text: TEXT, createdAt: NOW.toISOString(), mediaCount: 11, mediaIds: ids, replyTo: null});
  await publishDue(deps(x, later(11)));
  assert.equal(store.get(PATH)?.status, "posting");
  own.push({id: "complete", text: TEXT, createdAt: NOW.toISOString(), mediaCount: 12, mediaIds: ids, replyTo: null});
  await publishDue(deps(x, later(12)));
  assert.equal(store.get(PATH)?.status, "posted");
  assert.equal(store.get(PATH)?.tweetId, "complete");
  assert.equal(creates.length, 1);
});

test("set media uploads start together and retain carousel order", async (t) => {
  const base = postDoc({pipeline: "set", replyText: ""});
  const post = postDoc({...base, media: Array.from({length: 12}, (_, i) => ({...(base.media as Doc[])[0], alt: `wall${i}`}))});
  const store = installSocialDb(t, {[PATH]: post});
  const {x, creates} = fakeX();
  let started = 0;
  let release: () => void = () => undefined;
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  x.uploadImage = async () => {
    const id = `M${started++}`;
    await gate;
    return id;
  };
  const run = publishDue(deps(x, NOW));
  await new Promise((resolve) => setTimeout(resolve, 20));
  const concurrent = started;
  release();
  await run;
  assert.equal(concurrent, 12);
  assert.deepEqual(creates[0].options.mediaIds, Array.from({length: 12}, (_, i) => `M${i}`));
  assert.equal(store.get(PATH)?.status, "posted");
});

test("media preparation exceeding the publish budget never dispatches", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc()});
  const start = Date.now();
  let now = start;
  t.mock.method(Date, "now", () => now);
  const {x, creates} = fakeX();
  x.uploadImage = async () => {
    now += 211_000;
    return "M1";
  };
  await publishDue(deps(x, NOW));
  assert.equal(creates.length, 0);
  assert.equal(store.get(PATH)?.status, "approved");
  assert.equal(store.get(PATH)?.error, "media_failed");
  assert.equal(store.get(PATH)?.dispatchedAt, undefined);
});

test("Wallhaven requests share a rolling limit and expired waits do not poison retries", async () => {
  let now = 0;
  const waits: number[] = [];
  const {wallhavenLimiter} = await import("../social/content.js") as unknown as {wallhavenLimiter: (now: () => number,
    sleep: (ms: number) => Promise<void>) => (deadline?: number) => Promise<void>};
  const wait = wallhavenLimiter(() => now, async (ms) => {
    waits.push(ms);
    now += ms;
  });
  await Promise.all(Array.from({length: 45}, () => wait()));
  assert.deepEqual(waits, []);
  await assert.rejects(wait(1000), /deadline/);
  assert.equal(now, 1000);
  await wait();
  assert.deepEqual(waits, [1000, 59001]);
  assert.equal(now, 60001);
  await Promise.all(Array.from({length: 44}, () => wait()));
  assert.equal(waits.length, 2);
  await wait();
  assert.equal(now, 120002);
});

test("Wallhaven themed still captions never claim the image is in Prism", async () => {
  const d = await themeDeps([{id: "wall", purity: "sfw"}]);
  let promotionalDays = 0;
  const tails = new Set<string>();
  for (let i = 0; i < 14; i++) {
    const day = `2026-11-${String(10 + i).padStart(2, "0")}`;
    if (/prism/.test(stillCaption("theme", day, 0, false))) promotionalDays++;
    const content = await themedStillContent(day, new Set(), {blockedTags: []}, 0, d);
    assert.ok(content);
    assert.ok(!/prism/i.test(content.text), content.text);
    assert.ok(content.text.startsWith(stillTheme(day, 0).name), content.text);
    tails.add(content.text.split("\n")[1] ?? "");
  }
  assert.equal(promotionalDays, 2);
  assert.ok(tails.size >= 5, "themed stills keep a rotating tail line");
});

test("prepare stops at its run budget and leaves timed-out slots retryable", async (t) => {
  for (const slow of ["builder", "storage"]) {
    await t.test(slow, async (t) => {
      const store = installSocialDb(t);
      let now = Date.now();
      t.mock.method(Date, "now", () => now);
      let builds = 0;
      let timeout = true;
      const build = async () => {
        builds++;
        if (timeout && slow === "builder") now += 480001;
        return {pipeline: "still" as const, source: {kind: "prism" as const, ids: ["W1"]},
          media: [{jpeg: BYTES, alt: "wall", sensitive: false}], text: "wall", replyText: ""};
      };
      const options = deps(null, NOW);
      options.storage.put = async () => {
        if (timeout && slow === "storage") now += 480001;
        return true;
      };
      const builders = {grid: build, panorama: build, still: build, set: build};
      assert.deepEqual(await prepareDay(options, builders), []);
      assert.equal(builds, 1);
      assert.equal(store.get(PATH), undefined);
      timeout = false;
      const made = await prepareDay(options, builders);
      assert.ok(made.includes(PATH.split("/")[1]));
      assert.ok(store.get(PATH));
    });
  }
});

test("missing set config defaults on while false disables Saturday preparation", async (t) => {
  const store = installSocialDb(t, {"socialConfig/current": {enabled: true, dryRun: false,
    slots: {am: false, noon: false, eve: false, night: false}}});
  let cfg = await loadSocialConfig();
  assert.equal(cfg.slots.set, true);
  let builds = 0;
  const build = async () => {
    builds++;
    return null;
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  const saturday = new Date("2026-11-14T10:00:00+05:30");
  await prepareDay(deps(null, saturday, cfg), builders);
  assert.equal(builds, 1);
  store.set("socialConfig/current", {enabled: true, slots: {am: false, noon: false, set: false, eve: false, night: false}});
  cfg = await loadSocialConfig();
  assert.equal(cfg.slots.set, false);
  await prepareDay(deps(null, saturday, cfg), builders);
  assert.equal(builds, 1);
});

test("Saturday sets retry failed and empty builds and dry-run rebuilds reserve prior picks", async (t) => {
  const store = installSocialDb(t);
  const cfg = config({slots: {am: false, noon: false, set: true, eve: false, night: false}});
  const friday = new Date("2026-11-13T22:00:00+05:30");
  const saturday = new Date("2026-11-14T10:00:00+05:30");
  let attempts = 0;
  const build = async (_day: string, exclude: Set<string>) => {
    attempts++;
    if (attempts === 1) throw new Error("offline");
    if (attempts === 2) return null;
    const id = attempts === 3 ? "first" : "next";
    if (attempts === 4) assert.ok(exclude.has("first"));
    return {pipeline: "set" as const, source: {kind: "wallhaven" as const, ids: [id]},
      media: [{jpeg: BYTES, alt: "wall", sensitive: false}], text: "wall", replyText: ""};
  };
  const builders = {grid: build, panorama: build, still: build, set: build};
  const path = "socialPosts/2026-11-14_set";
  await prepareDay(deps(null, friday, cfg), builders);
  assert.equal(store.get(path)?.error, "build_failed");
  await prepareDay(deps(null, saturday, cfg), builders);
  assert.equal(store.get(path)?.error, "no_content");
  await prepareDay(deps(null, saturday, cfg), builders);
  assert.equal(store.get(path)?.status, "approved");
  await prepareDay(deps(null, saturday, {...cfg, dryRun: true}), builders);
  assert.deepEqual((store.get(path)?.source as Doc).ids, ["next"]);
  await prepareDay(deps(null, saturday, cfg), builders);
  assert.equal(attempts, 4);
});

test("a late preview cannot mark replacement content as previewed", async (t) => {
  const post = postDoc({status: "pending_approval", approval: {required: true}});
  const replacement = postDoc({status: "pending_approval", approval: {required: true}, text: "different wall"});
  const store = installSocialDb(t, {[PATH]: post});
  const telegram: Telegram = {sendPhotos: async () => void store.set(PATH, replacement),
    sendButtons: async () => undefined, sendText: async () => undefined, answer: async () => undefined,
    markDone: async () => undefined, setWebhook: async () => undefined};
  await publishDue({...deps(null, NOW), telegram});
  assert.equal(store.get(PATH)?.contentHash, replacement.contentHash);
  assert.equal(store.get(PATH)?.previewSentAt, undefined);
});

test("artStyle reads the medium from Wallhaven tags, specific styles first", () => {
  assert.equal(artStyle({tags: ["Batman", "comic art", "artwork"]}), "comic art");
  assert.equal(artStyle({tags: ["fantasy art", "minimalism", "Batman"]}), "minimal");
  assert.equal(artStyle({tags: ["Batman", "CGI"]}), "3d");
  assert.equal(artStyle({tags: ["Japan", "Photography"]}), "photography");
  assert.equal(artStyle({tags: ["Batman"], category: "anime"}), "anime");
  assert.equal(artStyle({tags: ["Batman", "DC Comics"]}), null, "a subject tag alone names no medium");
});

test("a subject set keeps the largest style group and never mixes media", async () => {
  // Favourites order mixes styles; comic art is the largest group, then photos, then untagged walls.
  const candidates = Array.from({length: 24}, (_, i) => ({id: `b${i}`, purity: "sfw"}));
  const tags: Record<string, string[]> = {};
  candidates.forEach(({id}, i) => {
    tags[id] = ["Batman", ...(i % 6 === 0 ? ["photography"] : i % 3 === 1 ? ["comic art", "artwork"] : [])];
  });
  const d = await themeDeps(candidates, {tags});
  const content = await setContent("2026-11-14", new Set(), {blockedTags: []}, d);
  assert.ok(content);
  assert.ok(content.source.ids.every((id) => tags[id].includes("comic art")), content.source.ids.join());
  assert.equal(content.media.length, 8, "8 comic walls in the pool");
  assert.match(content.text, /, all comic art\n/);

  // No group reaches SET_MIN on the day's theme: the first fallback theme is tried.
  const next = Array.from({length: 12}, (_, i) => ({id: `f${i}`, purity: "sfw"}));
  const thin = await themeDeps([...candidates, ...next], {tags: Object.fromEntries(candidates.map(({id}, i) =>
    [id, [i < 4 ? "comic art" : i < 8 ? "photography" : "Batman"]]))});
  const queries: string[] = [];
  const fallback = await setContent("2026-11-14", new Set(), {blockedTags: []}, {...thin,
    candidates: async (query: string) => {
      queries.push(query);
      return query === rotate(THEMES, "2026-11-14").query ? candidates : next;
    }});
  assert.deepEqual(queries, [rotate(THEMES, "2026-11-14").query, setThemes("2026-11-14")[1].query]);
  assert.equal(fallback?.media.length, 12);
  assert.ok(fallback?.text.startsWith(`12 ${setThemes("2026-11-14")[1].name} wallpapers`));
});

test("untagged walls make a set only in themes checked for it, and only when no tagged style can", async () => {
  const dayOf = (untagged: boolean) => {
    const index = THEMES.findIndex((theme) => (theme.untagged === true) === untagged);
    return new Date(Date.parse("2026-11-14T00:00:00Z") + (index - rotate(THEMES.map((_, i) => i), "2026-11-14")) *
      86_400_000).toISOString().slice(0, 10);
  };
  const plain = Array.from({length: 12}, (_, i) => ({id: `p${i}`, purity: "sfw"}));
  const tags = Object.fromEntries(plain.map(({id}) => [id, ["lake", "nature"]]));
  const only = (day: string, d: Awaited<ReturnType<typeof themeDeps>>) => ({...d, candidates: async (query: string) =>
    query === rotate(THEMES, day).query ? d.candidates(query) : []});
  const nature = dayOf(true);
  const content = await setContent(nature, new Set(), {blockedTags: []}, only(nature, await themeDeps(plain, {tags})));
  assert.equal(content?.media.length, 12);
  assert.equal(content?.text, `12 ${rotate(THEMES, nature).name} wallpapers\nwhich one is yours? 👇`, "no medium is claimed");
  const subject = dayOf(false);
  assert.equal(await setContent(subject, new Set(), {blockedTags: []}, only(subject, await themeDeps(plain, {tags}))), null);

  const art = Array.from({length: 8}, (_, i) => ({id: `a${i}`, purity: "sfw"}));
  const mixed = await themeDeps([...plain, ...art], {tags});
  const tagged = await setContent(nature, new Set(), {blockedTags: []}, only(nature, mixed));
  assert.deepEqual(tagged?.source.ids, art.map(({id}) => id), "a tagged style wins over a larger untagged group");
});

test("a set tries the day's theme, one far from it, then a nature theme with plenty of walls", () => {
  assert.equal(new Set(THEMES.map((theme) => theme.name)).size, THEMES.length);
  for (let i = 0; i < 60; i++) {
    const day = new Date(Date.parse("2026-12-25T00:00:00Z") + i * 86_400_000).toISOString().slice(0, 10);
    const themes = setThemes(day);
    assert.equal(themes[0], rotate(THEMES, day));
    assert.equal(themes[1], rotate(THEMES, day, 8));
    assert.ok(themes.some((theme) => theme.untagged), day);
    assert.equal(new Set(themes).size, 3, `${day}: three different themes, so there are always two fallbacks`);
  }
});

test("a Wallhaven wall may return after 90 days, not before", async (t) => {
  const day = 86_400_000;
  installSocialDb(t, {
    "socialSeen/wallhaven_old": {kind: "wallhaven", id: "old", lastPostedAt: ts(NOW.getTime() - 91 * day)},
    "socialSeen/wallhaven_new": {kind: "wallhaven", id: "new", lastPostedAt: ts(NOW.getTime() - 89 * day)},
  });
  let seen = new Set<string>();
  const build = async (_day: string, exclude: Set<string>) => {
    seen = new Set(exclude);
    return null;
  };
  await prepareDay(deps(null, NOW), {grid: build, panorama: build, still: build, set: build});
  assert.deepEqual([...seen], ["new"]);
});

test("sets skip pin-up tags and search each theme in its own categories", async () => {
  const candidates = Array.from({length: 16}, (_, i) => ({id: `s${i}`, purity: "sfw"}));
  const d = await themeDeps(candidates, {tags: {s0: ["Spider-Man", "digital art", "Looking At Viewer"],
    s1: ["Spider-Man", "digital art", "fantasy girl"]}});
  const calls: string[] = [];
  const subject = THEMES.findIndex((theme) => theme.categories === "100");
  const day = new Date(Date.parse("2026-11-14T00:00:00Z") + (subject - rotate(THEMES.map((_, i) => i), "2026-11-14")) *
    86_400_000).toISOString().slice(0, 10);
  assert.equal(rotate(THEMES, day), THEMES[subject]);
  const content = await setContent(day, new Set(), {blockedTags: []}, {...d,
    candidates: async (query: string, _deadline?: number, _exclude?: Set<string>, _want?: number, categories?: string) => {
      calls.push(`${query}|${categories}`);
      return candidates;
    }});
  assert.deepEqual(calls, [`${THEMES[subject].query}|100`]);
  assert.ok(content && !content.source.ids.includes("s0") && !content.source.ids.includes("s1"));
  assert.ok(THEMES.some((theme) => theme.categories === "110"), "landscape themes keep anime-style skies");
});

test("a specific style beats a larger catch-all digital art group, and collage posters never join", async () => {
  const candidates = Array.from({length: 24}, (_, i) => ({id: `c${i}`, purity: "sfw"}));
  const tags: Record<string, string[]> = {};
  // 14 generic digital art walls, then 9 comic walls and one 40-tag collage tagged comic art.
  candidates.forEach(({id}, i) => {
    tags[id] = i < 14 ? ["Batman", "digital art"] : ["Batman", "comic art"];
  });
  tags.c23 = ["comic art", ...Array.from({length: 40}, (_, i) => `franchise ${i}`)];
  const content = await setContent("2026-11-14", new Set(), {blockedTags: []}, await themeDeps(candidates, {tags}));
  assert.ok(content);
  assert.ok(content.source.ids.every((id) => tags[id].includes("comic art")), content.source.ids.join());
  assert.ok(!content.source.ids.includes("c23"), "a collage poster is not one subject");
  assert.equal(content.media.length, 9);
});

test("a thin first theme that uses its whole detail budget still leaves the fallback a full one", async () => {
  const first = Array.from({length: 50}, (_, i) => ({id: `u${i}`, purity: "sfw"}));
  const next = Array.from({length: 12}, (_, i) => ({id: `v${i}`, purity: "sfw"}));
  const d = await themeDeps([...first, ...next], {tags: Object.fromEntries(first.map(({id}) => [id, ["Batman"]]))});
  let reads = 0;
  const content = await setContent("2026-11-14", new Set(), {blockedTags: []}, {...d,
    candidates: async (query) => query === rotate(THEMES, "2026-11-14").query ? first : next,
    details: async (id) => {
      reads++;
      return d.details(id);
    }});
  assert.ok(content);
  assert.deepEqual(content.source.ids, next.map(({id}) => id));
  assert.equal(reads, SET_DETAIL_BUDGET + next.length);
});

test("a failed first theme search falls back without resetting the set deadline", async () => {
  const next = Array.from({length: 12}, (_, i) => ({id: `f${i}`, purity: "sfw"}));
  const d = await themeDeps(next);
  const deadlines: number[] = [];
  const content = await setContent("2026-11-14", new Set(), {blockedTags: []}, {...d,
    candidates: async (query, deadline) => {
      deadlines.push(deadline ?? 0);
      if (query === rotate(THEMES, "2026-11-14").query) throw new Error("search unavailable");
      return next;
    }});
  assert.ok(content);
  assert.deepEqual(content.source.ids, next.map(({id}) => id));
  assert.ok(content.text.startsWith("12 " + setThemes("2026-11-14")[1].name));
  assert.equal(deadlines.length, 2);
  assert.equal(deadlines[1], deadlines[0]);
});

test("a set past its deadline cannot start another theme", async (t) => {
  const d = await themeDeps([]);
  let now = Date.now();
  t.mock.method(Date, "now", () => now);
  const queries: string[] = [];
  const content = await setContent("2026-11-14", new Set(), {blockedTags: []}, {...d,
    candidates: async (query) => {
      queries.push(query);
      if (queries.length === 1) now += SET_DEADLINE_MS + 1;
      return [];
    }});
  assert.equal(content, null);
  assert.deepEqual(queries, [rotate(THEMES, "2026-11-14").query]);
});

test("expired in-flight details and downloads never start later network stages", async (t) => {
  for (const stage of ["details", "download"]) {
    await t.test(stage, async () => {
      const walls = Array.from({length: 8}, (_, i) => ({id: `l${i}`, purity: "sfw"}));
      const d = await themeDeps(walls);
      let release: () => void = () => undefined;
      const pending = new Promise<void>((resolve) => {
        release = resolve;
      });
      let downloads = 0;
      let annotations = 0;
      const content = await gridContent("2026-11-14", new Set(), {blockedTags: [], sketchyPerPost: 0}, {...d,
        candidates: async () => walls, deadlineMs: 20,
        details: async (id) => {
          if (stage === "details") await pending;
          return d.details(id);
        },
        download: async (url) => {
          downloads++;
          if (stage === "download") await pending;
          return d.download(url);
        },
        annotate: async (jpeg) => {
          annotations++;
          return d.annotate(jpeg);
        }});
      assert.equal(content, null);
      release();
      await new Promise((resolve) => setTimeout(resolve, 30));
      // On a busy machine the 20 ms can end before the first download starts, so 0 is right too.
      assert.ok(downloads <= (stage === "details" ? 0 : 1), `${downloads} downloads started`);
      assert.equal(annotations, 0);
    });
  }
});

test("a completed image check cannot return a grid after its absolute deadline", async (t) => {
  const d = await gridDeps(Array.from({length: 3}, (_, i) => ({id: `q${i}`, purity: "sfw"})));
  let now = Date.now();
  let annotations = 0;
  t.mock.method(Date, "now", () => now);
  const content = await gridContent("2026-11-14", new Set(), {blockedTags: [], sketchyPerPost: 0}, {...d,
    deadlineMs: 100,
    annotate: async () => {
      if (++annotations === 3) now += 101;
      return d.annotate();
    }});
  assert.equal(content, null);
});

test("a rejected style group cannot poison duplicate hashes in the fallback group", async () => {
  const walls = Array.from({length: 17}, (_, i) => ({id: `r${i}`, purity: "sfw"}));
  const d = await themeDeps(walls, {flagHint: ["r7", "r8"], tags: Object.fromEntries(walls.map(({id}, i) =>
    [id, [i < 9 ? "comic art" : "digital art"]]))});
  const content = await setContent("2026-11-14", new Set(), {blockedTags: []}, {...d,
    download: async (url) => {
      const index = Number((url.split("/").pop() ?? "").replace("r", "").replace(".jpg", ""));
      return d.download(index < 7 ? `https://w.wallhaven.cc/full/r${index + 9}.jpg` : url);
    }});
  assert.ok(content);
  assert.deepEqual(content.source.ids, walls.slice(9).map(({id}) => id));
  assert.match(content.text, /all digital art/);
});

test("one failing wall is skipped and keeps the walls already picked", async () => {
  const candidates = Array.from({length: 5}, (_, i) => ({id: `g${i}`, purity: "sfw"}));
  const d = await gridDeps(candidates);
  const content = await gridContent("2026-11-12", new Set(), {sketchyPerPost: 2, blockedTags: []}, {...d,
    details: async (id: string) => {
      if (id === "g1") throw new Error("Wallhaven /w failed: 404");
      return d.details(id);
    }});
  assert.deepEqual(content?.source.ids, ["g0", "g2", "g3"]);
});

// ---------- previews and alerts ----------

function recorder() {
  const log: string[] = [];
  const buttons: string[][] = [];
  const telegram: Telegram = {sendPhotos: async (caption) => void log.push(`photos ${caption}`),
    sendButtons: async (text, choices) => {
      log.push(`buttons ${text}`);
      buttons.push(choices.map((b) => b.action));
    },
    sendText: async (text) => void log.push(`text ${text}`), answer: async () => undefined, markDone: async () => undefined,
    setWebhook: async () => undefined};
  return {telegram, log, buttons};
}

test("a post previews an hour before it goes out, with Skip only, then posts with no press", async (t) => {
  const due = NOW.getTime() + 90 * MIN;
  const store = installSocialDb(t, {[PATH]: postDoc({pipeline: "grid", source: {kind: "wallhaven", ids: ["w"], tags: []},
    replyText: "", scheduledAt: ts(due)})});
  const {telegram, log, buttons} = recorder();
  const {x, creates} = fakeX();
  const at = (minutesBefore: number) => ({...deps(x, new Date(due - minutesBefore * MIN)), telegram});
  await publishDue(at(61));
  assert.deepEqual(log, [], "nothing arrives early");
  await publishDue(at(60));
  await publishDue(at(55));
  assert.equal(log.length, 2, "one preview and one button message");
  assert.match(log[1], /posts at 11:30 IST unless you skip it/);
  assert.deepEqual(buttons, [["skip"]]);
  assert.equal(creates.length, 0);
  await publishDue(at(0));
  assert.equal(store.get(PATH)?.status, "posted");
});

test("Skip on the preview stops the post", async (t) => {
  const post = postDoc({replyText: "", scheduledAt: ts(NOW.getTime() + 30 * MIN)});
  const store = installSocialDb(t, {[PATH]: post});
  const {x, creates} = fakeX();
  await publishDue({...deps(x, NOW), telegram: recorder().telegram});
  assert.equal(await applyPress({...press("skip", String(post.contentHash).slice(0, 12)), postId: PATH.split("/")[1]}), "Skipped.");
  await publishDue(deps(x, later(31)));
  assert.equal(store.get(PATH)?.status, "skipped");
  assert.equal(creates.length, 0);
});

test("the live prepare run sends no preview; a dry run still does", async (t) => {
  installSocialDb(t);
  const build = async (_day: string, _exclude: Set<string>, slot: string) => ({pipeline: "still" as const,
    source: {kind: "wallhaven" as const, ids: [slot]}, media: [{jpeg: BYTES, alt: "a", sensitive: false}], text: "w", replyText: ""});
  const builders = {grid: build, panorama: build, still: build, set: build};
  const live = recorder();
  await prepareDay({...deps(null, NOW), telegram: live.telegram}, builders);
  assert.deepEqual(live.log, []);
  const dry = recorder();
  await prepareDay({...deps(null, NOW, config({dryRun: true})), telegram: dry.telegram}, builders);
  assert.equal(dry.log.filter((line) => line.startsWith("photos")).length, 5);
});

test("a post that will not go out tells the owner once, with the reason", async (t) => {
  const cases: Array<[string, Doc, Partial<XClient>, RegExp]> = [
    ["create", {}, {createPost: async () => {
      throw new XError("X POST /2/tweets failed: 403", 403);
    }}, /X refused it \(X POST \/2\/tweets failed: 403\)/],
    ["media", {}, {uploadImage: async () => {
      throw new XError("X POST /2/media/upload failed: 401", 401);
    }}, /an image was refused .*401/],
    ["expired", {scheduledAt: ts(NOW.getTime() - 3 * 60 * MIN), error: "create_rate_limited"}, {}, /window passed \(create_rate_limited\)/],
    ["unapproved", {status: "pending_approval", approval: {required: true}, scheduledAt: ts(NOW.getTime() - 3 * 60 * MIN)}, {},
      /nobody approved it in time/],
  ];
  for (const [name, patch, fail, reason] of cases) {
    await t.test(name, async (t) => {
      installSocialDb(t, {[PATH]: postDoc(patch)});
      const {telegram, log} = recorder();
      const x = {...fakeX().x, ...fail};
      await publishDue({...deps(x, NOW), telegram});
      await publishDue({...deps(x, later(5)), telegram});
      assert.equal(log.length, 1);
      assert.match(log[0], reason);
      assert.ok(log[0].includes(PATH.split("/")[1]));
    });
  }
  await t.test("a slot the owner turned off expires quietly", async (t) => {
    const store = installSocialDb(t, {[PATH]: postDoc({scheduledAt: ts(NOW.getTime() - 3 * 60 * MIN)})});
    const {telegram, log} = recorder();
    const cfg = config();
    cfg.slots.am = false;
    await publishDue({...deps(fakeX().x, NOW, cfg), telegram});
    assert.equal(store.get(PATH)?.error, "expired");
    assert.deepEqual(log, []);
  });
});

test("a failure alert that Telegram did not take is sent again, once", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({scheduledAt: ts(NOW.getTime() - 3 * 60 * MIN)})});
  const {telegram, log} = recorder();
  const offline = {...telegram, sendText: async () => {
    throw new Error("offline");
  }};
  await publishDue({...deps(fakeX().x, NOW), telegram: offline});
  assert.equal(store.get(PATH)?.error, "expired");
  for (const min of [5, 10]) await publishDue({...deps(fakeX().x, later(min)), telegram});
  assert.equal(log.length, 1);
  assert.match(log[0], /was not posted/);
});

test("a due post goes out before any alert is sent, so a slow Telegram cannot delay it", async (t) => {
  installSocialDb(t, {"socialPosts/old": postDoc({scheduledAt: ts(NOW.getTime() - 3 * 60 * MIN)}),
    [PATH]: postDoc({replyText: ""})});
  const {x, calls} = fakeX();
  await publishDue({...deps(x, NOW), telegram: {...recorder().telegram, sendText: async () => void calls.push("alert")}});
  assert.deepEqual(calls, ["upload", "meta", "create", "alert"]);
});

test("a failed button message is retried without sending the album again", async (t) => {
  const store = installSocialDb(t, {[PATH]: postDoc({scheduledAt: ts(NOW.getTime() + 30 * MIN)})});
  const {telegram, log, buttons} = recorder();
  await publishDue({...deps(fakeX().x, NOW), telegram: {...telegram, sendButtons: async () => {
    throw new Error("offline");
  }}});
  assert.equal(store.get(PATH)?.previewSentAt, undefined);
  for (const min of [5, 10]) await publishDue({...deps(fakeX().x, later(min)), telegram});
  assert.equal(log.filter((line) => line.startsWith("photos")).length, 1);
  assert.deepEqual(buttons, [["skip"]]);
  assert.ok(store.get(PATH)?.previewSentAt);
});

test("a post previewed in a dry run gets its Skip preview again when it goes live", async (t) => {
  installSocialDb(t, {[PATH]: postDoc({scheduledAt: ts(NOW.getTime() + 30 * MIN)})});
  const {telegram, log, buttons} = recorder();
  const run = (min: number, dryRun: boolean) => publishDue({...deps(fakeX().x, later(min), config({dryRun})), telegram});
  await run(0, true);
  await run(5, true);
  assert.equal(log.length, 1, "one dry-run preview");
  assert.deepEqual(buttons, []);
  await run(10, false);
  await run(15, false);
  assert.equal(log.filter((line) => line.startsWith("photos")).length, 2);
  assert.deepEqual(buttons, [["skip"]]);
});

test("a prepare run that dies on storage still reports the empty slots, and a lost report fails the run", async (t) => {
  const {calls} = webhookSetup(t, {"socialConfig/current": {...config({slots: {am: false, noon: false, set: false, eve: true, night: false}})}});
  const env = {...process.env};
  t.after(() => {
    process.env = env;
  });
  Object.assign(process.env, {GCLOUD_PROJECT: "test-project",
    R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access", R2_SECRET_ACCESS_KEY: "secret",
    R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview", R2_PREVIEW_BASE_URL: "https://images.example.com"});
  t.mock.method(logger, "info", () => undefined);
  let telegramUp = true;
  t.mock.method(globalThis, "fetch", async (url: unknown, options?: RequestInit) => {
    calls.push({method: String(url).split("/").pop() ?? "", body: JSON.parse(String(options?.body))});
    return new Response(JSON.stringify({ok: telegramUp}), {status: telegramUp ? 200 : 500});
  });
  t.mock.method(defaultBuilders, "still", async () => ({pipeline: "still", source: {kind: "prism", ids: ["W"]},
    media: [{jpeg: BYTES, alt: "alt", sensitive: false}], text: "wall", replyText: ""}));
  const put = t.mock.method(R2Storage.prototype, "put", async () => {
    throw new Error("R2 down");
  });
  t.mock.timers.enable({apis: ["Date"], now: NOW.getTime()});
  const run = () => socialPrepare.run({scheduleTime: NOW.toISOString()});
  await assert.rejects(async () => run(), /R2 down/);
  assert.match(JSON.stringify(calls.filter((call) => call.method === "sendMessage")), /eve: not built in time/);

  put.mock.mockImplementation((async () => true) as never);
  t.mock.method(defaultBuilders, "still", async () => null);
  telegramUp = false;
  await assert.rejects(async () => run(), /Telegram sendMessage failed/, "the scheduler retries the run");
});

test("missing posts are reported once a day, after the last run that could build them", async (t) => {
  const slot = (name: string, patch: Doc) => [`socialPosts/2026-11-12_${name}`, postDoc({slot: name, ...patch})];
  installSocialDb(t, Object.fromEntries([slot("am", {status: "posted"}), slot("noon", {status: "skipped", error: "expired"}),
    slot("set", {status: "skipped", error: "no_content"}), slot("night", {status: "failed", error: "build_failed"})]));
  const {telegram, log} = recorder();
  const run = (time: string, cfg = config()) => alertMissing({...deps(null, new Date(`2026-11-12T${time}:00+05:30`), cfg), telegram});
  await run("07:00");
  await run("22:00");
  await run("10:00", config({enabled: false}));
  assert.deepEqual(log, []);
  await run("10:00");
  assert.deepEqual(log, ["text ⚠️ 2026-11-12: no X post for\nset: no wallpapers found\neve: not built in time\nnight: build failed"]);
});

test("the image of a wall is signed by its id field, not its document id", async (t) => {
  // A community wall: document DOC1, wall id 7ZBP. The signer looks the wall up by `id`.
  installSocialDb(t, {"walls/DOC1": {id: "7ZBP", originalProtected: true, review: true}});
  const manifests: string[] = [];
  const real = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => {
    const ref = real(name);
    if (name !== "ownedAssets") return ref;
    return {doc: (id: string) => {
      manifests.push(id);
      return ref.doc(id);
    }};
  });
  await assert.rejects(studioImageUrl("DOC1", {id: "7ZBP", originalProtected: true}));
  assert.deepEqual(manifests, ["7ZBP"]);
});

function setupPublish(t: TestContext, seed: Record<string, Doc>, ownPosts: XOwnPost[] = [],
  onXCreate?: () => Promise<void>) {
  const observed = {reads: 0, writes: 0, outsideReads: 0, outsideWrites: 0, readRounds: 0};
  const store = installFakeDb(t, seed, observed);
  t.mock.method(logger, "error", () => undefined);
  t.mock.method(logger, "warn", () => undefined);
  const env = {...process.env};
  t.after(() => {
    process.env = env;
  });
  Object.assign(process.env, {
    R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access", R2_SECRET_ACCESS_KEY: "secret",
    R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview", R2_PREVIEW_BASE_URL: "https://images.example.com",
  });
  t.mock.method(socialBotToken, "value", () => BOT_TOKEN);
  t.mock.method(socialOwnerChatId, "value", () => "42");
  t.mock.method(xApiKey, "value", () => "k");
  t.mock.method(xApiSecret, "value", () => "s");
  t.mock.method(xAccessToken, "value", () => "t");
  t.mock.method(xAccessSecret, "value", () => "ts");
  t.mock.method(R2Storage.prototype, "get", async () => BYTES);
  const xCalls: string[] = [];
  const tgCalls: string[] = [];
  let tweetSeq = 0;
  t.mock.method(globalThis, "fetch", async (url: string | URL | Request) => {
    const u = String(url);
    if (u.startsWith("https://api.telegram.org/")) {
      tgCalls.push(u.split("/").pop() ?? "");
      return new Response(JSON.stringify({ok: true, result: true}), {status: 200});
    }
    if (u.includes("/2/media/upload")) {
      xCalls.push("upload");
      return new Response(JSON.stringify({data: {id: "M1"}}), {status: 200});
    }
    if (u.includes("/2/media/metadata")) {
      xCalls.push("meta");
      return new Response("", {status: 200});
    }
    if (u.includes("/2/users/me")) {
      xCalls.push("me");
      return new Response(JSON.stringify({data: {id: "ME"}}), {status: 200});
    }
    if (u.includes("/tweets?")) {
      xCalls.push("own");
      return new Response(JSON.stringify({data: ownPosts.map((p) => ({
        id: p.id, text: p.text, created_at: p.createdAt,
        referenced_tweets: p.replyTo ? [{type: "replied_to", id: p.replyTo}] : undefined,
        attachments: p.mediaIds ? {media_keys: p.mediaIds} : undefined,
      }))}), {status: 200});
    }
    if (u.includes("/2/tweets")) {
      xCalls.push("create");
      if (onXCreate) await onXCreate();
      return new Response(JSON.stringify({data: {id: `T${++tweetSeq}`}}), {status: 200});
    }
    throw new Error(`unexpected fetch: ${u}`);
  });
  t.mock.timers.enable({apis: ["Date"], now: NOW.getTime()});
  return {store, observed, xCalls, tgCalls, run: () => socialPublish.run({scheduleTime: NOW.toISOString()})};
}

test("socialPublish skips lease writes when nothing can act", async (t) => {
  const future = (min: number) => ts(NOW.getTime() + min * MIN);
  const postedAt = ts(NOW.getTime() - MIN);
  const cases: Array<[string, Record<string, Doc>]> = [
    ["future approved posts only", {
      "socialConfig/current": {...config()},
      "socialPosts/2026-11-12_noon": postDoc({slot: "noon", scheduledAt: future(180)}),
      "socialPosts/2026-11-12_set": postDoc({slot: "set", scheduledAt: future(300)}),
      "socialPosts/2026-11-12_eve": postDoc({slot: "eve", scheduledAt: future(420)}),
    }],
    ["pending approval already previewed", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "pending_approval", approval: {required: true}, scheduledAt: future(180), previewSentAt: NOW}),
    }],
    ["approved in preview window already previewed", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({scheduledAt: ts(NOW.getTime() + PREVIEW_LEAD_MS - MIN), previewSentAt: NOW}),
    }],
    ["approved in dry run already dry previewed", {
      "socialConfig/current": {...config({dryRun: true})},
      [PATH]: postDoc({scheduledAt: future(180), dryPreviewSentAt: NOW}),
    }],
    ["approved in preview window with slot off", {
      "socialConfig/current": {...config({slots: {am: false, noon: true, set: true, eve: true, night: true}})},
      [PATH]: postDoc({scheduledAt: ts(NOW.getTime() + PREVIEW_LEAD_MS - MIN)}),
    }],
    ["uncertain main already alerted", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "uncertain", attemptId: "A",
        alertHash: uncertaintyHash(String(postDoc().contentHash), "A")}),
    }],
    ["uncertain reply already alerted", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posted", postedAt, replyStatus: "uncertain", replyAttemptId: "R",
        replyAlertHash: uncertaintyHash(String(postDoc().contentHash), "R", true)}),
    }],
    ["posting not stale yet", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posting", attemptId: "A", attemptAt: ts(NOW.getTime() - STALE_POSTING_MS)}),
    }],
    ["reply posting not stale yet", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posted", postedAt, replyStatus: "posting", replyAttemptId: "R",
        replyDispatchedAt: ts(NOW.getTime() - STALE_POSTING_MS)}),
    }],
    ["posted with reply in dry run", {
      "socialConfig/current": {...config({dryRun: true})},
      [PATH]: postDoc({status: "posted", postedAt, replyText: "link"}),
    }],
    ["posted with reply already sent", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posted", postedAt, replyText: "link", replyStatus: "posted", replyId: "R1"}),
    }],
  ];
  for (const [name, seed] of cases) {
    await t.test(name, async (t) => {
      const {observed, xCalls, tgCalls, run} = setupPublish(t, seed);
      await run();
      assert.equal(observed.writes, 0);
      assert.equal(observed.reads, 0);
      assert.equal(observed.outsideWrites, 0);
      assert.equal(observed.readRounds, 1);
      assert.deepEqual(xCalls, []);
      assert.deepEqual(tgCalls, []);
    });
  }
});

test("socialPublish takes the lease for each due condition and acts as before", async (t) => {
  const postedAt = ts(NOW.getTime() - MIN);
  const cases: Array<[string, Record<string, Doc>, (ctx: ReturnType<typeof setupPublish>) => void]> = [
    ["live preview", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({scheduledAt: ts(NOW.getTime() + PREVIEW_LEAD_MS)}),
    }, ({store, tgCalls}) => {
      assert.ok(store.get(PATH)?.previewSentAt);
      assert.deepEqual(tgCalls, ["sendPhoto", "sendMessage"]);
    }],
    ["pending approval preview", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "pending_approval", approval: {required: true}, scheduledAt: ts(NOW.getTime() + 180 * MIN)}),
    }, ({store, tgCalls}) => {
      assert.ok(store.get(PATH)?.previewSentAt);
      assert.deepEqual(tgCalls, ["sendPhoto", "sendMessage"]);
    }],
    ["dry run preview", {
      "socialConfig/current": {...config({dryRun: true})},
      [PATH]: postDoc({scheduledAt: ts(NOW.getTime() + 180 * MIN)}),
    }, ({store, tgCalls}) => {
      assert.ok(store.get(PATH)?.dryPreviewSentAt);
      assert.deepEqual(tgCalls, ["sendPhoto"]);
    }],
    ["live preview after dry preview", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({scheduledAt: ts(NOW.getTime() + 30 * MIN), dryPreviewSentAt: NOW}),
    }, ({store, tgCalls}) => {
      assert.ok(store.get(PATH)?.previewSentAt);
      assert.deepEqual(tgCalls, ["sendPhoto", "sendMessage"]);
    }],
    ["expired post", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({scheduledAt: ts(NOW.getTime() - EXPIRE_AFTER_MS - 1)}),
    }, ({store, tgCalls}) => {
      assert.equal(store.get(PATH)?.status, "skipped");
      assert.equal(store.get(PATH)?.error, "expired");
      assert.deepEqual(tgCalls, ["sendMessage"]);
    }],
    ["expired post with slot off", {
      "socialConfig/current": {...config({slots: {am: false, noon: true, set: true, eve: true, night: true}})},
      [PATH]: postDoc({scheduledAt: ts(NOW.getTime() - EXPIRE_AFTER_MS - 1)}),
    }, ({store, tgCalls}) => {
      assert.equal(store.get(PATH)?.status, "skipped");
      assert.equal(store.get(PATH)?.error, "expired");
      assert.deepEqual(tgCalls, []);
    }],
    ["due live post", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({replyText: ""}),
    }, ({store, xCalls}) => {
      assert.equal(store.get(PATH)?.status, "posted");
      assert.equal(store.get(PATH)?.tweetId, "T1");
      assert.deepEqual(xCalls, ["upload", "meta", "create"]);
    }],
    ["due dry run post", {
      "socialConfig/current": {...config({dryRun: true})},
      [PATH]: postDoc({replyText: ""}),
    }, ({store, xCalls}) => {
      assert.equal(store.get(PATH)?.status, "dry_run");
      assert.deepEqual(xCalls, []);
    }],
    ["uncertain main alert", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "uncertain", attemptId: "A"}),
    }, ({store, tgCalls}) => {
      assert.equal(store.get(PATH)?.alertHash, uncertaintyHash(String(postDoc().contentHash), "A"));
      assert.deepEqual(tgCalls, ["sendMessage"]);
    }],
    ["uncertain reply alert", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posted", postedAt, replyStatus: "uncertain", replyAttemptId: "R"}),
    }, ({store, tgCalls}) => {
      assert.equal(store.get(PATH)?.replyAlertHash, uncertaintyHash(String(postDoc().contentHash), "R", true));
      assert.deepEqual(tgCalls, ["sendMessage"]);
    }],
    ["stale posting reconcile", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posting", attemptId: "A", attemptAt: ts(NOW.getTime() - STALE_POSTING_MS - 1)}),
    }, ({store}) => {
      assert.equal(store.get(PATH)?.status, "approved");
      assert.equal(store.get(PATH)?.attemptId, undefined);
    }],
    ["due reply", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posted", postedAt, tweetId: "TW", replyText: "reply"}),
    }, ({store, xCalls}) => {
      assert.equal(store.get(PATH)?.replyStatus, "posted");
      assert.deepEqual(xCalls, ["create"]);
    }],
    ["stale reply reconcile", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "posted", postedAt, tweetId: "TW", replyText: "reply",
        replyStatus: "posting", replyAttemptId: "R", replyDispatchedAt: ts(NOW.getTime() - STALE_POSTING_MS - 1)}),
    }, ({store, xCalls}) => {
      assert.equal(store.get(PATH)?.replyStatus, "posted");
      assert.equal(store.get(PATH)?.replyId, "REP1");
      assert.deepEqual(xCalls, ["me", "own"]);
    }],
    ["waiting ownerAlert", {
      "socialConfig/current": {...config()},
      [PATH]: postDoc({status: "failed", ownerAlert: "failed"}),
    }, ({store, tgCalls}) => {
      assert.equal(store.get(PATH)?.ownerAlert, undefined);
      assert.deepEqual(tgCalls, ["sendMessage"]);
    }],
  ];
  const ownPosts: XOwnPost[] = [{
    id: "REP1", text: "reply", createdAt: new Date(NOW.getTime() - STALE_POSTING_MS).toISOString(),
    mediaCount: 0, replyTo: "TW",
  }];
  for (const [name, seed, check] of cases) {
    await t.test(name, async (t) => {
      const ctx = setupPublish(t, seed, ownPosts);
      await ctx.run();
      assert.ok(ctx.observed.writes >= 2, "took and released lease");
      check(ctx);
    });
  }
});

test("socialPublish with a disabled config does nothing and skips lease writes", async (t) => {
  const {store, observed, xCalls, tgCalls, run} = setupPublish(t, {
    "socialConfig/current": {...config({enabled: false})},
    [PATH]: postDoc({ownerAlert: "waiting"}),
  });
  await run();
  assert.equal(observed.writes, 0);
  assert.equal(observed.reads, 0);
  assert.equal(observed.readRounds, 1);
  assert.equal(store.get(PATH)?.status, "approved");
  assert.equal(store.get(PATH)?.ownerAlert, "waiting");
  assert.deepEqual(xCalls, []);
  assert.deepEqual(tgCalls, []);
});

test("an idle socialPublish run still fails when storage is not configured or a read fails", async (t) => {
  const seed = {"socialConfig/current": {...config()}, [PATH]: postDoc({scheduledAt: ts(NOW.getTime() + 180 * MIN)})};
  await t.test("storage", async (t) => {
    const {observed, run} = setupPublish(t, seed);
    delete process.env.R2_ACCOUNT_ID;
    await assert.rejects(async () => run(), /R2 storage configuration is incomplete/);
    assert.equal(observed.writes, 0);
  });
  await t.test("read", async (t) => {
    const {run} = setupPublish(t, seed);
    const collection = db.collection.bind(db);
    const failed = {get: async () => {
      throw new Error("firestore down");
    }};
    t.mock.method(db, "collection", (name: string) =>
      name === "socialPosts" ? {where: () => ({...failed, limit: () => failed})} : collection(name));
    await assert.rejects(async () => run(), /firestore down/);
  });
});

test("two concurrent socialPublish runs post and preview only once", async (t) => {
  let release!: () => void;
  const hold = new Promise<void>((resolve) => {
    release = resolve;
  });
  const {store, xCalls, tgCalls, run} = setupPublish(t, {
    "socialConfig/current": {...config()},
    [PATH]: postDoc({replyText: ""}),
    // The post itself is also guarded by its own transaction. Only the lease stops a second preview.
    "socialPosts/2026-11-12_noon": postDoc({slot: "noon", scheduledAt: ts(NOW.getTime() + 30 * MIN)}),
  }, [], () => hold);
  const first = run();
  const second = run();
  await new Promise((resolve) => setImmediate(resolve));
  release();
  await Promise.all([first, second]);
  assert.equal(xCalls.filter((c) => c === "create").length, 1);
  assert.equal(store.get(PATH)?.status, "posted");
  assert.deepEqual(tgCalls, ["sendPhoto", "sendMessage"]);
});
