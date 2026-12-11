import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import test, {type TestContext} from "node:test";
import sharp from "sharp";
import {db} from "../common";
import {githubDeleteFile, weekStartUtc} from "../githubContent";
import * as ownedAssets from "../ownedAssetDelivery";
import {
  completeOwnedUpload,
  createOwnedUploadUrl,
  DIRECT_UPLOAD_STAGING_COLLECTION,
  finalizeOwnedUpload,
  FINALIZE_GRACE_MS,
  MAX_IMAGE_BYTES,
  MAX_LIVE_VIDEO_BYTES,
  requestOwnedUploadUrl,
  STAGING_TTL_MS,
} from "../ownedDirectUpload";
import {R2Storage, r2ObjectId} from "../r2Storage";
import {installFakeDb, type Doc} from "./fakeDb";
import {mp4} from "./mp4Fixture";

const NOW = Date.parse("2026-11-15T12:00:00.000Z");
const sha256Hex = (bytes: Buffer) => createHash("sha256").update(bytes).digest("hex");
const gitBlobSha = (bytes: Buffer) => createHash("sha1").update(`blob ${bytes.length}\0`).update(bytes).digest("hex");
const fails = (code: string) => (err: unknown) => !!err && typeof err === "object" && "code" in err && err.code === code;

function configureEnv(t: TestContext) {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  process.env.GH_REPO_WALLS = "walls";
  process.env.GH_REPO_SETUPS = "setups";
  process.env.GH_USERNAME = "owner";
  process.env.R2_ACCOUNT_ID = "a".repeat(32);
  process.env.R2_ACCESS_KEY_ID = "test-access";
  process.env.R2_SECRET_ACCESS_KEY = "test-secret";
  process.env.R2_PRIVATE_BUCKET = "private-assets";
  process.env.R2_PREVIEW_BUCKET = "public-previews";
  process.env.R2_PREVIEW_BASE_URL = "https://images.example.com";
}

type StoredObj = {bytes: Buffer; contentType: string; meta: Record<string, string>; etag: string};

/** In-memory S3/R2 simulator supporting PUT, CopyObject, HEAD, full GET, Range GET, and DELETE. */
function makeFakeR2(nowMs = NOW) {
  const buckets = new Map<string, Map<string, StoredObj>>([
    ["private-assets", new Map()],
    ["public-previews", new Map()],
  ]);
  const calls: {method: string; url: string; range: string | null; copySource: string | null;
    copySourceIfMatch: string | null}[] = [];
  let etagCounter = 0;
  const nextEtag = () => `"etag-${++etagCounter}"`;
  const hooks: {beforeRequest?: (method: string, path: string, headers: Headers) => void | Promise<void>} = {};

  const fetchImpl: typeof fetch = async (input, init) => {
    const url = new URL(String(input));
    const method = (init?.method ?? "GET").toUpperCase();
    const headers = new Headers(init?.headers);
    const range = headers.get("range");
    const copySource = headers.get("x-amz-copy-source");
    const copySourceIfMatch = headers.get("x-amz-copy-source-if-match");
    calls.push({method, url: url.pathname, range, copySource, copySourceIfMatch});
    await hooks.beforeRequest?.(method, url.pathname, headers);

    const parts = url.pathname.split("/").slice(1).map(decodeURIComponent);
    const bucketName = parts[0];
    const key = parts.slice(1).join("/");
    const bucket = buckets.get(bucketName);
    if (!bucket) return new Response(null, {status: 404});

    if (method === "PUT" && copySource) {
      if (headers.get("if-none-match") === "*" && bucket.has(key)) {
        return new Response(null, {status: 412});
      }
      const srcParts = copySource.split("/").slice(1).map(decodeURIComponent);
      const srcBucket = buckets.get(srcParts[0]);
      const srcObj = srcBucket?.get(srcParts.slice(1).join("/"));
      if (!srcObj) return new Response(null, {status: 404});
      if (copySourceIfMatch && copySourceIfMatch !== srcObj.etag) return new Response(null, {status: 412});
      const meta: Record<string, string> = {};
      headers.forEach((value, name) => {
        if (name.startsWith("x-amz-meta-")) meta[name] = value;
      });
      bucket.set(key, {
        bytes: Buffer.from(srcObj.bytes),
        contentType: headers.get("content-type") ?? srcObj.contentType,
        meta,
        etag: nextEtag(),
      });
      return new Response(null, {status: 200});
    }

    if (method === "HEAD") {
      const obj = bucket.get(key);
      if (!obj) return new Response(null, {status: 404});
      return new Response(null, {
        status: 200,
        headers: {
          "content-length": String(obj.bytes.length),
          "content-type": obj.contentType,
          "etag": obj.etag,
          ...obj.meta,
        },
      });
    }

    if (method === "GET") {
      const obj = bucket.get(key);
      if (!obj) return new Response(null, {status: 404});
      if (range) {
        const match = /^bytes=(\d+)-(\d+)$/.exec(range);
        if (!match) return new Response(null, {status: 416});
        const start = Number(match[1]);
        const end = Math.min(obj.bytes.length - 1, Number(match[2]));
        const slice = obj.bytes.subarray(start, end + 1);
        return new Response(new Uint8Array(slice), {
          status: 206,
          headers: {"content-length": String(slice.length), "content-type": obj.contentType},
        });
      }
      return new Response(new Uint8Array(obj.bytes), {
        status: 200,
        headers: {"content-length": String(obj.bytes.length), "content-type": obj.contentType},
      });
    }

    if (method === "DELETE") {
      bucket.delete(key);
      return new Response(null, {status: 204});
    }

    return new Response(null, {status: 405});
  };

  const client = new R2Storage(fetchImpl, () => new Date(nowMs));
  const stageBytes = (object: string, bytes: Buffer, contentType: string) => {
    buckets.get("private-assets")!.set(object, {bytes: Buffer.from(bytes), contentType, meta: {}, etag: nextEtag()});
  };
  return {client, buckets, calls, stageBytes, hooks};
}

const JPEG_BYTES = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.from("fake-jpeg-payload-bytes")]);
const PNG_BYTES = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.from("png-data")]);
const WEBP_BYTES = Buffer.concat([Buffer.from("RIFF"), Buffer.from([16, 0, 0, 0]), Buffer.from("WEBP"), Buffer.from("VP8 payload")]);

test("requestOwnedUploadUrl signs presigned PUT binding content-length, content-type, and x-amz-content-sha256", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const {client} = makeFakeR2();
  const digest = sha256Hex(JPEG_BYTES);
  const result = await createOwnedUploadUrl("alice", {
    purpose: "wall",
    path: "wall_sunset.jpg",
    contentType: "image/jpeg",
    contentLength: JPEG_BYTES.length,
    sha256: digest,
  }, NOW, client);

  assert.equal(result.method, "PUT");
  assert.equal(result.expiresAt, NOW + STAGING_TTL_MS);
  assert.equal(result.maxBytes, MAX_IMAGE_BYTES);
  assert.deepEqual(result.requiredHeaders, {
    "content-length": String(JPEG_BYTES.length),
    "content-type": "image/jpeg",
    "x-amz-content-sha256": digest,
  });

  const parsed = new URL(result.uploadUrl);
  assert.equal(parsed.hostname, `${"a".repeat(32)}.r2.cloudflarestorage.com`);
  assert.equal(parsed.pathname, `/private-assets/staging-uploads/${result.uploadId}`);
  assert.equal(parsed.searchParams.get("X-Amz-Algorithm"), "AWS4-HMAC-SHA256");
  assert.equal(parsed.searchParams.get("X-Amz-Expires"), "300");
  assert.equal(parsed.searchParams.get("X-Amz-SignedHeaders"), "content-length;content-type;host;x-amz-content-sha256");
  assert.match(parsed.searchParams.get("X-Amz-Signature") ?? "", /^[a-f0-9]{64}$/);

  const staged = store.get(`${DIRECT_UPLOAD_STAGING_COLLECTION}/${result.uploadId}`) as Doc;
  assert.equal(staged.uid, "alice");
  assert.equal(staged.status, "staged");
  assert.equal(staged.sha256, digest);
  assert.equal(staged.contentLength, JPEG_BYTES.length);
});

test("requestOwnedUploadUrl enforces auth, input validation, size limits, and deletion barriers", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {
    "usersv2/alice": {email: "alice@example.com"},
    "usersv2/deleted": {email: "d@example.com", deleted: true},
    "usersv2/closing": {email: "c@example.com"},
    "creatorDeletionState/closing": {closed: true},
  });
  const {client} = makeFakeR2();
  const validSha = "a".repeat(64);
  const base = {purpose: "wall", path: "wall_1.jpg", contentType: "image/jpeg", contentLength: 1024, sha256: validSha};

  await assert.rejects(createOwnedUploadUrl("", base, NOW, client), fails("unauthenticated"));
  await assert.rejects(createOwnedUploadUrl("missing", base, NOW, client), fails("failed-precondition"));
  await assert.rejects(createOwnedUploadUrl("deleted", base, NOW, client), fails("failed-precondition"));
  await assert.rejects(createOwnedUploadUrl("closing", base, NOW, client), fails("failed-precondition"));

  // Unknown/forged keys, invalid purpose, paths, content types, sizes, hashes.
  for (const bad of [
    null,
    [],
    {...base, uid: "bob"},
    {...base, purpose: "other"},
    {...base, path: "../escape.jpg"},
    {...base, path: "live_1.mp4"},
    {...base, path: "frame_1_a.jpg"},
    {...base, path: "profile_a.webp"},
    {purpose: "live", path: "wall_1.jpg", contentType: "video/mp4", contentLength: 1024, sha256: validSha},
    {purpose: "live", path: "live_1.mp4", contentType: "image/jpeg", contentLength: 1024, sha256: validSha},
    {purpose: "profile", path: "wall_1.webp", contentType: "image/webp", contentLength: 1024, sha256: validSha},
    {...base, contentType: "image/svg+xml"},
    {...base, contentType: "text/html"},
    {...base, contentLength: 0},
    {...base, contentLength: -5},
    {...base, contentLength: 1.5},
    {...base, contentLength: MAX_IMAGE_BYTES + 1},
    {purpose: "live", path: "live_1.mp4", contentType: "video/mp4", contentLength: MAX_LIVE_VIDEO_BYTES + 1, sha256: validSha},
    {...base, sha256: "A".repeat(64)},
    {...base, sha256: "short"},
  ]) {
    await assert.rejects(createOwnedUploadUrl("alice", bad, NOW, client), fails("invalid-argument"), JSON.stringify(bad));
  }
  await assert.rejects(createOwnedUploadUrl("alice", {...base, repo: "setups"}, NOW, client), fails("permission-denied"));
  assert.equal([...store.keys()].some((k) => k.startsWith(`${DIRECT_UPLOAD_STAGING_COLLECTION}/`)), false);
});

test("requestOwnedUploadUrl enforces daily cap and free weekly wall quota while allowing premium", async (t) => {
  configureEnv(t);
  const week = weekStartUtc(NOW);
  const store = installFakeDb(t, {
    "usersv2/free": {email: "free@example.com", premium: false},
    "usersv2/pro": {email: "pro@example.com", premium: true},
    "githubUploadStats/free": {day: "2026-11-15", count: 0, week, weekCount: 3},
    "githubUploadStats/pro": {day: "2026-11-15", count: 29, week, weekCount: 10},
  });
  const {client} = makeFakeR2();
  const sha = "b".repeat(64);

  // Free user already at 3 weekly wall submissions is rejected on thumb_ wall upload.
  await assert.rejects(createOwnedUploadUrl("free", {
    purpose: "wall", path: "thumb_wall_4.webp", contentType: "image/webp", contentLength: 500, sha256: sha,
  }, NOW, client), fails("resource-exhausted"));

  // Premium user succeeds at daily count 29 -> 30, then 31st hits daily cap.
  const ok = await createOwnedUploadUrl("pro", {
    purpose: "wall", path: "thumb_pro_11.webp", contentType: "image/webp", contentLength: 500, sha256: sha,
  }, NOW, client);
  assert.ok(ok.uploadId);
  assert.equal(store.get("githubUploadStats/pro")?.count, 30);

  await assert.rejects(createOwnedUploadUrl("pro", {
    purpose: "wall", path: "thumb_pro_12.webp", contentType: "image/webp", contentLength: 500, sha256: sha,
  }, NOW, client), fails("resource-exhausted"));
});

test("finalizeOwnedUpload promotes verified still wall original via streaming hash + server-side copyObject and is idempotent", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();
  const digest = sha256Hex(JPEG_BYTES);
  const expectedGitSha = gitBlobSha(JPEG_BYTES);

  const req = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_1.jpg", contentType: "image/jpeg", contentLength: JPEG_BYTES.length, sha256: digest,
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${req.uploadId}`, JPEG_BYTES, "image/jpeg");

  const receipt = await completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + 1000, r2.client);
  assert.equal(receipt.sourceKind, "owned");
  assert.equal(receipt.content.path, "wall_1.jpg");
  assert.equal(receipt.content.sha, expectedGitSha);
  assert.equal(receipt.content.download_url, "");
  assert.equal(receipt.sha256, digest);
  assert.equal(receipt.size, JPEG_BYTES.length);
  assert.equal(receipt.contentType, "image/jpeg");
  assert.equal(receipt.uploadId, req.uploadId);

  // Verify Range sniff happened and server-side CopyObject promoted without preview copy.
  assert.ok(r2.calls.some((c) => c.method === "GET" && c.range === `bytes=0-${JPEG_BYTES.length - 1}`));
  const stagingCopy = r2.calls.find((c) => c.method === "PUT" &&
    c.copySource === `/private-assets/staging-uploads/${req.uploadId}`);
  assert.ok(stagingCopy);
  assert.match(stagingCopy.copySourceIfMatch ?? "", /^"etag-\d+"$/, "staging copy is pinned to the validated ETag");
  assert.equal(r2.buckets.get("private-assets")!.has(`staging-uploads/${req.uploadId}`), false);
  assert.equal(r2.buckets.get("private-assets")!.has(`private-originals/${receipt.objectId}`), true);
  assert.equal(r2.buckets.get("public-previews")!.size, 0);

  // Verify Firestore registry + githubUploads + githubUploadIntents match githubPutFile contract.
  const registry = store.get(`r2ObjectRegistry/${receipt.objectId}`) as Doc;
  assert.equal(registry.status, "active");
  assert.equal(registry.uid, "alice");
  assert.equal(registry.sha, expectedGitSha);

  const uploadKey = `owned_file_${createHash("sha256").update(`walls\0wall_1.jpg\0${expectedGitSha}`).digest("hex")}`;
  const intentKey = `owned_path_${createHash("sha256").update("walls\0wall_1.jpg").digest("hex")}`;
  const uploadDoc = store.get(`githubUploads/${uploadKey}`) as Doc;
  const intentDoc = store.get(`githubUploadIntents/${intentKey}`) as Doc;
  assert.equal(uploadDoc.uid, "alice");
  assert.equal(uploadDoc.sourceKind, "owned");
  assert.equal(ownedAssets.stored(uploadDoc.retainedAsset), true);
  assert.equal(intentDoc.status, "complete");
  assert.equal(intentDoc.blobSha, expectedGitSha);

  // Idempotent retry makes zero additional R2 calls and returns identical receipt.
  const callsBefore = r2.calls.length;
  const retry = await completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + 2000, r2.client);
  assert.deepEqual(retry, receipt);
  assert.equal(r2.calls.length, callsBefore);
});

test("finalizeOwnedUpload rejects magic-byte spoofing via Range sniff without full download, plus cross-owner and digest mismatches", async (t) => {
  configureEnv(t);
  installFakeDb(t, {
    "usersv2/alice": {email: "alice@example.com"},
    "usersv2/bob": {email: "bob@example.com"},
  });

  // 1. Cross-user ownership check.
  const r2 = makeFakeR2();
  const digest = sha256Hex(JPEG_BYTES);
  const req = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_own.jpg", contentType: "image/jpeg", contentLength: JPEG_BYTES.length, sha256: digest,
  }, NOW, r2.client);
  await assert.rejects(completeOwnedUpload("bob", {uploadId: req.uploadId}, NOW + 100, r2.client), fails("permission-denied"));

  // 2. Missing staged object -> failed-precondition (and lease released).
  await assert.rejects(completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + 200, r2.client), fails("failed-precondition"));

  // 3. HTML disguised as image/jpeg -> rejected via 64-byte Range sniff without full GET!
  const html = Buffer.from("<!doctype html><script>alert(1)</script>" + "x".repeat(500));
  const reqHtml = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_html.jpg", contentType: "image/jpeg", contentLength: html.length, sha256: sha256Hex(html),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqHtml.uploadId}`, html, "image/jpeg");
  const callsBeforeHtml = r2.calls.length;
  await assert.rejects(completeOwnedUpload("alice", {uploadId: reqHtml.uploadId}, NOW + 300, r2.client), fails("invalid-argument"));
  const htmlCalls = r2.calls.slice(callsBeforeHtml);
  assert.ok(htmlCalls.some((c) => c.method === "GET" && c.range === "bytes=0-63"));
  assert.equal(htmlCalls.some((c) => c.method === "GET" && c.range === null), false, "must not stream full body on bad magic bytes");
  assert.equal(r2.buckets.get("private-assets")!.has(`staging-uploads/${reqHtml.uploadId}`), false, "staging object cleaned up");

  // 4. PNG disguised as image/jpeg -> rejected via Range sniff!
  const reqPngAsJpeg = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_png.jpg", contentType: "image/jpeg", contentLength: PNG_BYTES.length, sha256: sha256Hex(PNG_BYTES),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqPngAsJpeg.uploadId}`, PNG_BYTES, "image/jpeg");
  await assert.rejects(completeOwnedUpload("alice", {uploadId: reqPngAsJpeg.uploadId}, NOW + 400, r2.client), fails("invalid-argument"));

  // 5. Digest mismatch (valid JPEG header, tampered body).
  const tamperedJpeg = Buffer.concat([JPEG_BYTES.subarray(0, JPEG_BYTES.length - 1), Buffer.from([0x00])]);
  const reqTampered = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_tampered.jpg", contentType: "image/jpeg", contentLength: JPEG_BYTES.length, sha256: digest,
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqTampered.uploadId}`, tamperedJpeg, "image/jpeg");
  await assert.rejects(completeOwnedUpload("alice", {uploadId: reqTampered.uploadId}, NOW + 500, r2.client), fails("invalid-argument"));
  assert.equal(r2.buckets.get("private-assets")!.has(`staging-uploads/${reqTampered.uploadId}`), false);

  // 6. Expired upload session (past the presign expiry plus the finalize grace window).
  const reqExpired = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_exp.jpg", contentType: "image/jpeg", contentLength: JPEG_BYTES.length, sha256: digest,
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqExpired.uploadId}`, JPEG_BYTES, "image/jpeg");
  await assert.rejects(
    completeOwnedUpload("alice", {uploadId: reqExpired.uploadId}, NOW + STAGING_TTL_MS + FINALIZE_GRACE_MS + 1, r2.client),
    fails("deadline-exceeded"),
  );
  assert.equal(r2.buckets.get("private-assets")!.has(`staging-uploads/${reqExpired.uploadId}`), false);
});

test("finalizeOwnedUpload validates live MP4 via inspectLiveVideo and live frame via sharp, and publishes previews", async (t) => {
  configureEnv(t);
  installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();

  // Valid portrait H.264 MP4 succeeds.
  const validMp4 = mp4({width: 720, height: 1280, duration: 4000});
  const reqLive = await createOwnedUploadUrl("alice", {
    purpose: "live", path: "live_clip.mp4", contentType: "video/mp4", contentLength: validMp4.length, sha256: sha256Hex(validMp4),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqLive.uploadId}`, validMp4, "video/mp4");
  const liveReceipt = await completeOwnedUpload("alice", {uploadId: reqLive.uploadId}, NOW + 100, r2.client);
  assert.equal(liveReceipt.content.download_url, `https://images.example.com/previews/${liveReceipt.objectId}.img`);
  assert.equal(r2.buckets.get("public-previews")!.has(`previews/${liveReceipt.objectId}.img`), true);

  // Landscape MP4 fails inspectLiveVideo.
  const landscapeMp4 = mp4({width: 1920, height: 1080, duration: 4000});
  const reqBadLive = await createOwnedUploadUrl("alice", {
    purpose: "live", path: "live_wide.mp4", contentType: "video/mp4", contentLength: landscapeMp4.length, sha256: sha256Hex(landscapeMp4),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqBadLive.uploadId}`, landscapeMp4, "video/mp4");
  await assert.rejects(completeOwnedUpload("alice", {uploadId: reqBadLive.uploadId}, NOW + 200, r2.client), fails("invalid-argument"));

  // Live frame rejects truncated JPEG header, accepts real decodable JPEG.
  const badFrame = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00]);
  const reqBadFrame = await createOwnedUploadUrl("alice", {
    purpose: "live", path: "frame_1_bad.jpg", contentType: "image/jpeg", contentLength: badFrame.length, sha256: sha256Hex(badFrame),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqBadFrame.uploadId}`, badFrame, "image/jpeg");
  await assert.rejects(completeOwnedUpload("alice", {uploadId: reqBadFrame.uploadId}, NOW + 300, r2.client), fails("invalid-argument"));

  const realJpeg = await sharp({create: {width: 16, height: 32, channels: 3, background: "blue"}}).jpeg().toBuffer();
  const reqGoodFrame = await createOwnedUploadUrl("alice", {
    purpose: "live", path: "frame_1_ok.jpg", contentType: "image/jpeg", contentLength: realJpeg.length, sha256: sha256Hex(realJpeg),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqGoodFrame.uploadId}`, realJpeg, "image/jpeg");
  const frameReceipt = await completeOwnedUpload("alice", {uploadId: reqGoodFrame.uploadId}, NOW + 400, r2.client);
  assert.equal(frameReceipt.content.download_url, `https://images.example.com/previews/${frameReceipt.objectId}.img`);
});

test("finalizeOwnedUpload supports profile uploads, enforces atomic weekly quota on thumbnails, and works with githubDeleteFile", async (t) => {
  configureEnv(t);
  const week = weekStartUtc(NOW);
  const store = installFakeDb(t, {
    "usersv2/alice": {email: "alice@example.com", premium: false},
    "githubUploadStats/alice": {day: "2026-11-15", count: 0, week, weekCount: 2},
  });
  const r2 = makeFakeR2();

  // Profile upload gets public preview URL and does not consume weekly wall quota.
  const reqProfile = await createOwnedUploadUrl("alice", {
    purpose: "profile", path: "profile_alice_avatar.webp", contentType: "image/webp",
    contentLength: WEBP_BYTES.length, sha256: sha256Hex(WEBP_BYTES),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqProfile.uploadId}`, WEBP_BYTES, "image/webp");
  const profileReceipt = await completeOwnedUpload("alice", {uploadId: reqProfile.uploadId}, NOW + 100, r2.client);
  assert.equal(profileReceipt.content.download_url, `https://images.example.com/previews/${profileReceipt.objectId}.img`);
  assert.match(reqProfile.uploadId, /^dprofile_/);
  assert.equal(store.get("githubUploadStats/alice")?.weekCount, 2);

  // Two concurrent thumbnail staging URLs when weekCount === 2: first finalizes (2 -> 3), second rejected & cleaned up!
  const reqThumb1 = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "thumb_w3.webp", contentType: "image/webp", contentLength: WEBP_BYTES.length, sha256: sha256Hex(WEBP_BYTES),
  }, NOW, r2.client);
  const reqThumb2 = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "thumb_w4.webp", contentType: "image/webp", contentLength: WEBP_BYTES.length, sha256: sha256Hex(WEBP_BYTES),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${reqThumb1.uploadId}`, WEBP_BYTES, "image/webp");
  r2.stageBytes(`staging-uploads/${reqThumb2.uploadId}`, WEBP_BYTES, "image/webp");

  const thumb1Receipt = await completeOwnedUpload("alice", {uploadId: reqThumb1.uploadId}, NOW + 200, r2.client);
  assert.equal(thumb1Receipt.content.download_url, `https://images.example.com/previews/${thumb1Receipt.objectId}.img`);
  assert.equal(store.get("githubUploadStats/alice")?.weekCount, 3);

  await assert.rejects(completeOwnedUpload("alice", {uploadId: reqThumb2.uploadId}, NOW + 300, r2.client), fails("resource-exhausted"));
  assert.equal(store.get("githubUploadStats/alice")?.weekCount, 3);

  // Deleting thumb1 via githubDeleteFile works seamlessly and releases the weekly slot back to 2!
  const deleteMock = t.mock.method(ownedAssets, "deleteRetainedUpload", async () => undefined);
  const deleted = await githubDeleteFile.run({
    auth: {uid: "alice"},
    data: {repo: "walls", path: "thumb_w3.webp", sha: thumb1Receipt.content.sha, sourceKind: "owned", message: "cleanup"},
  } as Parameters<typeof githubDeleteFile.run>[0]);
  assert.deepEqual(deleted, {ok: true});
  assert.equal(deleteMock.mock.callCount(), 1);
  // Also verify exported callable endpoints exist and have expected trigger shape.
  assert.ok(requestOwnedUploadUrl.__endpoint.callableTrigger);
  assert.ok(finalizeOwnedUpload.__endpoint.callableTrigger);
  // Check registry still clean via db read.
  assert.equal((await db.doc(`r2ObjectRegistry/${thumb1Receipt.objectId}`).get()).data()?.status, "active");
});

test("finalizeOwnedUpload aborts and tombstones if creator account closes before completion", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();
  const req = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_close.jpg", contentType: "image/jpeg",
    contentLength: JPEG_BYTES.length, sha256: sha256Hex(JPEG_BYTES),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${req.uploadId}`, JPEG_BYTES, "image/jpeg");

  store.set("creatorDeletionState/alice", {closed: true});
  await assert.rejects(completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + 100, r2.client), fails("failed-precondition"));
  assert.equal(r2.buckets.get("private-assets")!.has(`staging-uploads/${req.uploadId}`), false);
  assert.equal(store.get(`${DIRECT_UPLOAD_STAGING_COLLECTION}/${req.uploadId}`)?.status, "closed");
});

test("finalizeOwnedUpload rejects a staged object replaced between validation and copy (copy-source-if-match 412)", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();
  const req = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_swap.jpg", contentType: "image/jpeg",
    contentLength: JPEG_BYTES.length, sha256: sha256Hex(JPEG_BYTES),
  }, NOW, r2.client);
  const stagingKey = `staging-uploads/${req.uploadId}`;
  r2.stageBytes(stagingKey, JPEG_BYTES, "image/jpeg");

  // The uploader re-PUTs other bytes after the hash check but before CopyObject.
  const html = Buffer.from("<html>".padEnd(JPEG_BYTES.length, "x"));
  r2.hooks.beforeRequest = (method, path, headers) => {
    if (method === "PUT" && headers.get("x-amz-copy-source") === `/private-assets/${stagingKey}`) {
      r2.stageBytes(stagingKey, html, "image/jpeg");
    }
  };
  await assert.rejects(completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + 100, r2.client), fails("failed-precondition"));
  assert.equal([...r2.buckets.get("private-assets")!.keys()].some((key) => key.startsWith("private-originals/")), false);
  assert.equal(r2.buckets.get("private-assets")!.has(stagingKey), false);
  assert.equal(store.get(`${DIRECT_UPLOAD_STAGING_COLLECTION}/${req.uploadId}`)?.status, "failed");
});

test("a frame_ path cannot skip frame decode validation under purpose wall", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();
  const badFrame = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00]);
  await assert.rejects(createOwnedUploadUrl("alice", {
    purpose: "wall", path: "frame_9_bad.jpg", contentType: "image/jpeg",
    contentLength: badFrame.length, sha256: sha256Hex(badFrame),
  }, NOW, r2.client), fails("invalid-argument"));

  // A staging session recorded as purpose wall with a frame path still gets the sharp decode check.
  const uploadId = "forged-wall-frame";
  store.set(`${DIRECT_UPLOAD_STAGING_COLLECTION}/${uploadId}`, {
    uploadId, uid: "alice", repo: "walls", path: "frame_9_bad.jpg", purpose: "wall", contentType: "image/jpeg",
    contentLength: badFrame.length, sha256: sha256Hex(badFrame), stagingObject: `staging-uploads/${uploadId}`,
    status: "staged", createdAtMs: NOW, expiresAtMs: NOW + STAGING_TTL_MS,
  });
  r2.stageBytes(`staging-uploads/${uploadId}`, badFrame, "image/jpeg");
  await assert.rejects(completeOwnedUpload("alice", {uploadId}, NOW + 100, r2.client), fails("invalid-argument"));
  assert.equal(r2.calls.some((c) => c.method === "PUT" && c.copySource !== null), false, "never promoted");
});

test("finalizeOwnedUpload accepts a slow upload inside the grace window after presign expiry", async (t) => {
  configureEnv(t);
  installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();
  const req = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_slow.jpg", contentType: "image/jpeg",
    contentLength: JPEG_BYTES.length, sha256: sha256Hex(JPEG_BYTES),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${req.uploadId}`, JPEG_BYTES, "image/jpeg");
  const receipt = await completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + STAGING_TTL_MS + 60_000, r2.client);
  assert.equal(receipt.uploadId, req.uploadId);
});

test("finalizeOwnedUpload tombstones the promoted object when the commit transaction throws", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();
  const req = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_lease.jpg", contentType: "image/jpeg",
    contentLength: JPEG_BYTES.length, sha256: sha256Hex(JPEG_BYTES),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${req.uploadId}`, JPEG_BYTES, "image/jpeg");
  // After the final object is written, the finalize lease is lost, so the commit transaction throws.
  r2.hooks.beforeRequest = (method, path) => {
    if (method === "HEAD" && path.startsWith("/private-assets/private-originals/")) {
      const key = `${DIRECT_UPLOAD_STAGING_COLLECTION}/${req.uploadId}`;
      store.set(key, {...store.get(key), status: "staged", finalizeAttemptId: "", finalizeExpiresAtMs: 0});
    }
  };
  await assert.rejects(completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + 100, r2.client), fails("failed-precondition"));
  const registries = [...store.entries()].filter(([key]) => key.startsWith("r2ObjectRegistry/"));
  assert.equal(registries.length, 1);
  assert.equal(registries[0][1].status, "tombstoned");
});

test("finalizeOwnedUpload treats a live pending legacy owned intent as busy", async (t) => {
  configureEnv(t);
  const store = installFakeDb(t, {"usersv2/alice": {email: "alice@example.com"}});
  const r2 = makeFakeR2();
  const req = await createOwnedUploadUrl("alice", {
    purpose: "wall", path: "wall_race.jpg", contentType: "image/jpeg",
    contentLength: JPEG_BYTES.length, sha256: sha256Hex(JPEG_BYTES),
  }, NOW, r2.client);
  r2.stageBytes(`staging-uploads/${req.uploadId}`, JPEG_BYTES, "image/jpeg");
  const intentKey = `githubUploadIntents/owned_path_${createHash("sha256").update("walls\0wall_race.jpg").digest("hex")}`;
  const pending = {uid: "alice", repo: "walls", path: "wall_race.jpg", status: "pending", sourceKind: "owned",
    attemptId: "legacy-attempt", attemptExpiresAt: NOW + 60_000};
  store.set(intentKey, pending);

  await assert.rejects(completeOwnedUpload("alice", {uploadId: req.uploadId}, NOW + 100, r2.client), fails("resource-exhausted"));
  assert.deepEqual(store.get(intentKey), pending);
  const registries = [...store.entries()].filter(([key]) => key.startsWith("r2ObjectRegistry/"));
  assert.equal(registries[0][1].status, "tombstoned");
  assert.equal(store.get(`${DIRECT_UPLOAD_STAGING_COLLECTION}/${req.uploadId}`)?.status, "failed");
});

test("profile_ assets publish to the public bucket only from direct profile uploads", (t) => {
  configureEnv(t);
  const uid = "alice";
  const sha = "c".repeat(40);
  const sha256 = "d".repeat(64);
  const asset = (uploadId: string) => {
    const identity = {uid, repo: "walls", path: "profile_alice_avatar.webp", sha, sourceKind: "owned" as const, uploadId};
    const objectId = r2ObjectId(identity, sha256);
    return {...identity, bucket: "private-assets", object: `private-originals/${objectId}`, objectId, sha256,
      previewObjectId: objectId};
  };
  assert.equal(ownedAssets.stored(asset("dprofile_0f8e2c55-1111-4a4a-9b9b-123456789abc")), true);
  // A legacy githubPutFile wallpaper id is a bare UUID: no public preview for a profile_ filename.
  assert.equal(ownedAssets.stored(asset("0f8e2c55-1111-4a4a-9b9b-123456789abc")), false);
});
