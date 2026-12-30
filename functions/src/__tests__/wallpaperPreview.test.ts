import assert from "node:assert/strict";
import test from "node:test";
import {createHash} from "node:crypto";
import sharp from "sharp";
import {
  acceptsWebp,
  ifNoneMatchMatches,
  loadWallpaperPreview,
  previewCacheObject,
  previewEtag,
  renderWallpaperPreview,
  snapPreviewWidth,
  wallpaperPreview,
} from "../wallpaperPreview";
import {R2Storage, r2ObjectId} from "../r2Storage";
import {db} from "../common";
import {verifyStoredUpload} from "../ownedAssetDelivery";
import {webCatalogDeps} from "../webCatalog";
import {installFakeDb} from "./fakeDb";

const digest = (bytes: Buffer) => createHash("sha256").update(bytes).digest("hex");

test("preview is a bounded JPEG, preserves aspect ratio, and strips metadata", async () => {
  const original = await sharp({create: {width: 2160, height: 3840, channels: 3, background: "blue"}})
    .withMetadata().png().toBuffer();
  const preview = await renderWallpaperPreview(original);
  const metadata = await sharp(preview).metadata();
  assert.equal(metadata.format, "jpeg");
  assert.equal(metadata.width, 1440);
  assert.equal(metadata.height, 2560);
  assert.equal(metadata.exif, undefined);
  assert.notDeepEqual(preview, original);
});

test("preview does not upscale low resolution sources and rejects non-images", async () => {
  const bytes = await sharp({create: {width: 320, height: 180, channels: 3, background: "red"}}).png().toBuffer();
  const metadata = await sharp(await renderWallpaperPreview(bytes)).metadata();
  assert.equal(metadata.width, 320);
  assert.equal(metadata.height, 180);
  await assert.rejects(renderWallpaperPreview(Buffer.from("not an image")));
});

async function setup(t: Parameters<typeof installFakeDb>[0], observed?: Parameters<typeof installFakeDb>[2]) {
  const env = {...process.env};
  t.after(() => {
    process.env = env;
  });
  Object.assign(process.env, {R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access",
    R2_SECRET_ACCESS_KEY: "secret", R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview",
    R2_PREVIEW_BASE_URL: "https://images.example.com", GH_REPO_WALLS: "walls"});
  const bytes = await sharp({create: {width: 1200, height: 2000, channels: 3, background: "blue"}}).png().toBuffer();
  const asset = (path: string, sha256: string, preview = false) => {
    const identity = {uid: "owner", repo: "walls", path, sha: "c".repeat(40), sourceKind: "owned" as const};
    const objectId = r2ObjectId(identity, sha256);
    return {...identity, bucket: "private", object: `private-originals/${objectId}`, objectId, sha256,
      ...(preview ? {previewObjectId: objectId} : {})};
  };
  const original = asset("wall.png", digest(bytes));
  const thumb = asset("thumb_wall.png", "d".repeat(64), true);
  const url = `https://images.example.com/previews/${thumb.objectId}.img`;
  const store = installFakeDb(t, {
    "walls/document": {id: "asset", review: true, originalProtected: true, originalObjectId: original.objectId,
      wallpaper_url: "", wallpaper_thumb: url, wallpaper_path: "", wallpaper_sha: "", thumb_path: "", thumb_sha: ""},
    "ownedAssets/asset": {status: "ready", canonicalPath: "walls/document", incarnation: 1,
      incarnationNanos: 1000000, original, thumb},
    [`r2ObjectRegistry/${original.objectId}`]: {...original, status: "active", uploadId: "imported"},
  }, observed);
  const stored = new Map<string, {bytes: Buffer; sha256: string; contentType: string}>();
  let sourceBytes: Buffer = bytes;
  let originalHead = {...original, gitSha: original.sha, uploadId: "imported", size: bytes.length};
  const head = t.mock.method(R2Storage.prototype, "head", async (bucket: string, object: string) => {
    assert.equal(bucket, "private");
    if (object === original.object) return originalHead;
    const cached = stored.get(object);
    return cached ? {...original, sha256: cached.sha256, size: cached.bytes.length} : null;
  });
  const get = t.mock.method(R2Storage.prototype, "get", async (bucket: string, object: string) => {
    assert.equal(bucket, "private");
    if (object === original.object) return sourceBytes;
    const cached = stored.get(object);
    if (!cached) throw new Error("R2 GET failed (404)");
    return cached.bytes;
  });
  const getWithMeta = t.mock.method(R2Storage.prototype, "getWithMeta", async (bucket: string, object: string) => {
    assert.equal(bucket, "private");
    const cached = stored.get(object);
    return cached ? {bytes: cached.bytes, sha256: cached.sha256, contentType: cached.contentType} : null;
  });
  const put = t.mock.method(R2Storage.prototype, "put",
    async (bucket: string, object: string, body: Buffer, metadata: Record<string, string>, contentType = "image/jpeg") => {
      assert.equal(bucket, "private");
      stored.set(object, {bytes: body, sha256: metadata.sha256, contentType});
      return true;
    });
  const originalReads = () => get.mock.calls.filter((call) => call.arguments[1] === original.object).length;
  const cacheReads = () => getWithMeta.mock.calls.length;
  const cacheHeads = () => head.mock.calls.filter((call) => call.arguments[1] !== original.object).length;
  return {store, url, head, get, getWithMeta, put, stored, original, originalReads, cacheReads, cacheHeads,
    setSourceBytes: (next: Buffer) => {
      sourceBytes = next;
    },
    setOriginalHead: (patch: Partial<typeof originalHead>) => {
      originalHead = {...originalHead, ...patch};
    }};
}

test("an approved protected wall returns display pixels without charging or signing an original", async (t) => {
  const {store, url} = await setup(t);
  const before = structuredClone([...store.entries()]);
  const preview = await loadWallpaperPreview("asset", url);
  const metadata = await sharp(preview).metadata();
  assert.equal(metadata.width, 1200);
  assert.equal(metadata.height, 2000);
  assert.equal(metadata.format, "jpeg");
  assert.deepEqual([...store.entries()], before);
});

test("the first request stores the rendered preview and later cache hits skip reading the R2 original",
  async (t) => {
    const {url, stored, original, originalReads, cacheHeads, cacheReads, put} = await setup(t);
    const first = await loadWallpaperPreview("asset", url);
    const object = previewCacheObject("asset", original.sha256);
    assert.equal(object, `display-previews/asset/${original.sha256}.jpg`);
    assert.deepEqual(stored.get(object)?.bytes, first);
    assert.equal(stored.get(object)?.sha256, digest(first));
    assert.equal(put.mock.callCount(), 1);
    assert.equal(originalReads(), 1);
    assert.equal(cacheReads(), 1);
    assert.equal(cacheHeads(), 0, "storedPreview uses a single GET with metadata instead of HEAD + GET");
    const second = await loadWallpaperPreview("asset", url);
    assert.deepEqual(second, first);
    assert.equal(originalReads(), 1, "cache hit must not download the private original from R2");
    assert.equal(cacheReads(), 2);
    assert.equal(cacheHeads(), 0);
    assert.equal(put.mock.callCount(), 1);
  });

test("a stored preview that does not match its digest is rendered again from the verified original", async (t) => {
  const {url, stored, original, originalReads} = await setup(t);
  stored.set(previewCacheObject("asset", original.sha256),
    {bytes: Buffer.from("tampered"), sha256: "e".repeat(64), contentType: "image/jpeg"});
  const preview = await loadWallpaperPreview("asset", url);
  assert.equal((await sharp(preview).metadata()).format, "jpeg");
  assert.equal(originalReads(), 1);
});

test("a cached preview is refused when original metadata no longer matches the registered SHA, and corrupt cache-miss bytes fail closed", async (t) => {
  const {url, stored, original, setOriginalHead, setSourceBytes} = await setup(t);
  const cacheObject = previewCacheObject("asset", original.sha256);
  await loadWallpaperPreview("asset", url);
  const cachedBytes = stored.get(cacheObject)?.bytes;
  assert.ok(cachedBytes);

  setOriginalHead({sha256: "f".repeat(64)});
  await assert.rejects(loadWallpaperPreview("asset", url), /mismatch/);
  assert.deepEqual(stored.get(cacheObject)?.bytes, cachedBytes);

  // On a cache miss (e.g. different format), tampered original bytes are still rejected by SHA-256 verification.
  setOriginalHead({sha256: original.sha256});
  setSourceBytes(Buffer.from("tampered original"));
  await assert.rejects(loadWallpaperPreview("asset", url, "phone", "", {format: "webp"}), /source mismatch/);
});

test("a failed store still returns the rendered preview", async (t) => {
  const {url, put} = await setup(t);
  put.mock.mockImplementation(async () => {
    throw new Error("R2 PUT failed (500)");
  });
  const preview = await loadWallpaperPreview("asset", url);
  assert.equal((await sharp(preview).metadata()).format, "jpeg");
});

test("a failed stored preview read renders again from the verified original", async (t) => {
  const {url, getWithMeta, originalReads} = await setup(t);
  const first = await loadWallpaperPreview("asset", url);
  getWithMeta.mock.mockImplementation(async () => {
    throw new Error("R2 GET failed (500)");
  });
  assert.deepEqual(await loadWallpaperPreview("asset", url), first);
  assert.equal(originalReads(), 2);
});

test("a withdrawn wall is refused even when its preview is stored", async (t) => {
  const {store, url, get, getWithMeta} = await setup(t);
  await loadWallpaperPreview("asset", url);
  const reads = get.mock.callCount();
  const metaReads = getWithMeta.mock.callCount();
  const wall = store.get("walls/document");
  assert.ok(wall);
  for (const patch of [{review: false}, {is_streak_exclusive: true}, {dropReserved: true}, {dropWeek: "future"}]) {
    store.set("walls/document", {...wall, ...patch});
    await assert.rejects(loadWallpaperPreview("asset", url));
  }
  assert.equal(get.mock.callCount(), reads);
  assert.equal(getWithMeta.mock.callCount(), metaReads);
});

test("the registry read, the original HEAD, and the stored preview GET overlap", {timeout: 5000}, async (t) => {
  const {url, head, getWithMeta, stored, original} = await setup(t);
  const first = await loadWallpaperPreview("asset", url);
  // Each read waits until all three have started, so reads in sequence never finish.
  let started = 0;
  let open: () => void = () => undefined;
  const allStarted = new Promise<void>((resolve) => {
    open = resolve;
  });
  const arrive = () => {
    if (++started === 3) open();
    return allStarted;
  };
  const collection = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => name !== "r2ObjectRegistry" ? collection(name) :
    {doc: (id: string) => ({get: async () => {
      await arrive();
      return collection(name).doc(id).get();
    }})});
  head.mock.mockImplementation(async () => {
    await arrive();
    return {...original, gitSha: original.sha, uploadId: "imported", size: 1};
  });
  getWithMeta.mock.mockImplementation(async (_bucket: string, object: string) => {
    await arrive();
    return stored.get(object) ?? null;
  });
  assert.deepEqual(await loadWallpaperPreview("asset", url), first);
  assert.equal(started, 3);
});

test("a preview reads the wall once, together with its manifest", async (t) => {
  const observed = {reads: 0, writes: 0, readRounds: 0, outsideReads: 0};
  const {url} = await setup(t, observed);
  await loadWallpaperPreview("asset", url);
  assert.equal(observed.outsideReads, 3, "wall, manifest and registry");
  assert.equal(observed.readRounds, 2);
});

test("duplicate wall identities are rejected before a cached preview is read", async (t) => {
  const {store, url, cacheReads} = await setup(t);
  await loadWallpaperPreview("asset", url);
  const readsAfterWarmup = cacheReads();
  store.set("walls/duplicate", store.get("walls/document")!);
  await assert.rejects(loadWallpaperPreview("asset", url));
  assert.equal(cacheReads(), readsAfterWarmup);
});

test("withheld, stale, ambiguous, or invalid wall identities never read original bytes", async (t) => {
  const {store, url, get} = await setup(t);
  const wall = store.get("walls/document");
  assert.ok(wall);
  for (const patch of [{review: false}, {is_streak_exclusive: true}, {dropReserved: true}, {dropWeek: "future"},
    {wallpaper_thumb: "changed"}, {originalObjectId: "changed"}]) {
    store.set("walls/document", {...wall, ...patch});
    await assert.rejects(loadWallpaperPreview("asset", url));
  }
  store.set("walls/document", wall);
  await assert.rejects(loadWallpaperPreview("../asset", url));
  await assert.rejects(loadWallpaperPreview("asset", ""));
  store.set("walls/duplicate", wall);
  await assert.rejects(loadWallpaperPreview("asset", url));
  assert.equal(get.mock.callCount(), 0);
});

test("tombstoned storage and corrupt original bytes fail closed", async (t) => {
  const {store, url, original} = await setup(t);
  t.mock.method(R2Storage.prototype, "get", async () => Buffer.from("wrong bytes"));
  await assert.rejects(loadWallpaperPreview("asset", url), /source mismatch/);
  store.delete(`r2ObjectRegistry/${original.objectId}`);
  await assert.rejects(loadWallpaperPreview("asset", url));
});

test("preview endpoint is available in both app regions with bounded concurrency", () => {
  assert.deepEqual(wallpaperPreview.__endpoint.region, ["asia-south1", "us-central1"]);
  assert.equal(wallpaperPreview.__endpoint.concurrency, 8);
  assert.equal(wallpaperPreview.__endpoint.availableMemoryMb, 1024);
});

function mockHttpResponse() {
  const headers: Record<string, string> = {};
  let status = 200;
  let contentType: string | undefined;
  let body: Buffer | string | undefined;
  const response = {
    set(key: string, value: string) {
      headers[key] = value;
      return this;
    },
    status(value: number) {
      status = value;
      return this;
    },
    type(value: string) {
      contentType = value;
      return this;
    },
    send(value?: Buffer | string) {
      body = value;
      return this;
    },
  };
  return {response, get result() {
    return {status, headers, contentType, body};
  }};
}

test("a served preview uses short private caching, emits ETag + Vary, and returns 304 on matching If-None-Match", async (t) => {
  const {store, url, original, originalReads, cacheReads} = await setup(t);
  const first = mockHttpResponse();
  await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url}} as unknown as
    Parameters<typeof wallpaperPreview>[0], first.response as unknown as Parameters<typeof wallpaperPreview>[1]);
  assert.equal(first.result.status, 200);
  assert.equal(first.result.headers["Cache-Control"], "private, max-age=300, stale-while-revalidate=86400");
  assert.equal(first.result.headers["Vary"], "Accept");
  assert.equal(first.result.contentType, "image/jpeg");
  const expectedEtag = previewEtag(previewCacheObject("asset", original.sha256));
  assert.equal(first.result.headers["ETag"], expectedEtag);
  assert.ok(Buffer.isBuffer(first.result.body) && first.result.body.length > 0);
  const readsAfterFirst = originalReads();
  const cacheReadsAfterFirst = cacheReads();

  // Matching strong and weak If-None-Match return 304 with 0 body bytes and 0 R2 GET calls.
  for (const inm of [expectedEtag, `W/${expectedEtag}`, `"other", ${expectedEtag}`]) {
    const conditional = mockHttpResponse();
    await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url},
      headers: {"if-none-match": inm}} as unknown as Parameters<typeof wallpaperPreview>[0],
    conditional.response as unknown as Parameters<typeof wallpaperPreview>[1]);
    assert.equal(conditional.result.status, 304);
    assert.equal(conditional.result.headers["Cache-Control"], "private, max-age=300, stale-while-revalidate=86400");
    assert.equal(conditional.result.headers["ETag"], expectedEtag);
    assert.equal(conditional.result.headers["Vary"], "Accept");
    assert.equal(conditional.result.body, undefined);
  }
  assert.equal(originalReads(), readsAfterFirst);
  assert.equal(cacheReads(), cacheReadsAfterFirst);

  // Access policy change (withdrawn/priced) STILL returns 404 with no-store even when If-None-Match matches.
  const wall = store.get("walls/document");
  assert.ok(wall);
  for (const patch of [{review: false}, {creatorPrice: 50}, {is_streak_exclusive: true}]) {
    store.set("walls/document", {...wall, ...patch});
    const denied = mockHttpResponse();
    await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url},
      headers: {"if-none-match": expectedEtag}} as unknown as Parameters<typeof wallpaperPreview>[0],
    denied.response as unknown as Parameters<typeof wallpaperPreview>[1]);
    assert.equal(denied.result.status, 404);
    assert.equal(denied.result.headers["Cache-Control"], "no-store");
  }
});

test("WebP negotiation via Accept or ?fmt=webp returns smaller valid WebP while preserving JPEG default", async (t) => {
  const {url, stored, original, setSourceBytes, setOriginalHead, store} = await setup(t);
  // Use a realistic gradient + silhouette wallpaper so WebP vs JPEG size reduction reflects production assets.
  const wallpaperSvg = `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="2000">
    <defs>
      <linearGradient id="sky" x1="0" y1="0" x2="0.3" y2="1">
        <stop offset="0%" stop-color="#0b1026"/>
        <stop offset="45%" stop-color="#2a2d6b"/>
        <stop offset="75%" stop-color="#b84a62"/>
        <stop offset="100%" stop-color="#f2a65a"/>
      </linearGradient>
      <radialGradient id="sun" cx="62%" cy="38%" r="32%">
        <stop offset="0%" stop-color="#fff3c4" stop-opacity="0.95"/>
        <stop offset="50%" stop-color="#f59e0b" stop-opacity="0.35"/>
        <stop offset="100%" stop-color="#2a2d6b" stop-opacity="0"/>
      </radialGradient>
    </defs>
    <rect width="1200" height="2000" fill="url(#sky)"/>
    <circle cx="744" cy="760" r="380" fill="url(#sun)"/>
    <path d="M0 1300 Q300 1020 620 1240 T1200 1160 L1200 2000 L0 2000 Z" fill="#1b1c3a"/>
    <path d="M0 1540 Q360 1320 760 1510 T1200 1430 L1200 2000 L0 2000 Z" fill="#101126"/>
    <path d="M0 1760 Q450 1630 880 1780 T1200 1700 L1200 2000 L0 2000 Z" fill="#070812"/>
  </svg>`;
  const textured = await sharp(Buffer.from(wallpaperSvg)).png().toBuffer();
  const sha = digest(textured);
  const nextOriginal = {...original, sha256: sha};
  const nextObjId = r2ObjectId({uid: "owner", repo: "walls", path: "wall.png", sha: "c".repeat(40),
    sourceKind: "owned"}, sha);
  nextOriginal.objectId = nextObjId;
  nextOriginal.object = `private-originals/${nextObjId}`;
  const wallDoc = store.get("walls/document");
  assert.ok(wallDoc);
  store.set("walls/document", {...wallDoc, originalObjectId: nextObjId});
  const owned = store.get("ownedAssets/asset");
  assert.ok(owned);
  store.set("ownedAssets/asset", {...owned, original: nextOriginal});
  store.set(`r2ObjectRegistry/${nextObjId}`, {...nextOriginal, status: "active", uploadId: "imported"});
  t.mock.method(R2Storage.prototype, "head", async () => ({...nextOriginal, gitSha: nextOriginal.sha,
    uploadId: "imported", size: textured.length}));
  setSourceBytes(textured);
  t.mock.method(R2Storage.prototype, "get", async (_bucket: string, object: string) => {
    if (object === nextOriginal.object) return textured;
    throw new Error("R2 GET failed (404)");
  });
  setOriginalHead({sha256: sha, objectId: nextObjId, size: textured.length});

  // Default (no Accept: image/webp) stays JPEG.
  const jpegRes = mockHttpResponse();
  await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url}, headers: {accept: "image/jpeg,*/*"}} as unknown as
    Parameters<typeof wallpaperPreview>[0], jpegRes.response as unknown as Parameters<typeof wallpaperPreview>[1]);
  assert.equal(jpegRes.result.status, 200);
  assert.equal(jpegRes.result.contentType, "image/jpeg");
  const jpegBuf = jpegRes.result.body as Buffer;
  assert.equal((await sharp(jpegBuf).metadata()).format, "jpeg");

  // Accept: image/webp negotiates WebP and stores under .webp cache key.
  const acceptWebpRes = mockHttpResponse();
  await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url},
    headers: {accept: "image/avif, image/webp, image/apng, */*;q=0.8"}} as unknown as Parameters<typeof wallpaperPreview>[0],
  acceptWebpRes.response as unknown as Parameters<typeof wallpaperPreview>[1]);
  assert.equal(acceptWebpRes.result.status, 200);
  assert.equal(acceptWebpRes.result.contentType, "image/webp");
  assert.equal(acceptWebpRes.result.headers["Vary"], "Accept");
  const webpBuf = acceptWebpRes.result.body as Buffer;
  assert.equal((await sharp(webpBuf).metadata()).format, "webp");
  assert.ok(webpBuf.length < jpegBuf.length, `expected WebP (${webpBuf.length}) < JPEG (${jpegBuf.length})`);
  assert.ok(stored.has(previewCacheObject("asset", sha, {format: "webp"})));

  // Explicit ?fmt=webp returns WebP even without Accept header.
  const explicitWebpRes = mockHttpResponse();
  await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url, fmt: "webp"}} as unknown as
    Parameters<typeof wallpaperPreview>[0], explicitWebpRes.response as unknown as Parameters<typeof wallpaperPreview>[1]);
  assert.equal(explicitWebpRes.result.status, 200);
  assert.equal(explicitWebpRes.result.contentType, "image/webp");
  assert.deepEqual(explicitWebpRes.result.body, webpBuf);

  // Explicit ?fmt=jpeg overrides Accept: image/webp.
  const forcedJpegRes = mockHttpResponse();
  await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url, fmt: "jpeg"},
    headers: {accept: "image/webp"}} as unknown as Parameters<typeof wallpaperPreview>[0],
  forcedJpegRes.response as unknown as Parameters<typeof wallpaperPreview>[1]);
  assert.equal(forcedJpegRes.result.status, 200);
  assert.equal(forcedJpegRes.result.contentType, "image/jpeg");
  assert.deepEqual(forcedJpegRes.result.body, jpegBuf);
});

test("width presets snap safely, bound cache keys, and preserve portrait aspect ratios", async (t) => {
  assert.equal(snapPreviewWidth(300), 600);
  assert.equal(snapPreviewWidth(600), 600);
  assert.equal(snapPreviewWidth(1080), 1170);
  assert.equal(snapPreviewWidth(1290), 1440);
  assert.equal(snapPreviewWidth(4000), 2560);
  assert.equal(acceptsWebp("image/webp;q=0, image/jpeg"), false);
  assert.equal(acceptsWebp("image/webp;q=0.8"), true);
  assert.equal(ifNoneMatchMatches("*", "\"abc\""), true);
  assert.equal(ifNoneMatchMatches("\"xyz\"", "\"abc\""), false);

  const {url, stored, original} = await setup(t);
  const res = mockHttpResponse();
  await wallpaperPreview({method: "GET", query: {id: "asset", thumb: url, w: "540", fmt: "webp"}} as unknown as
    Parameters<typeof wallpaperPreview>[0], res.response as unknown as Parameters<typeof wallpaperPreview>[1]);
  assert.equal(res.result.status, 200);
  assert.equal(res.result.contentType, "image/webp");
  const meta = await sharp(res.result.body as Buffer).metadata();
  assert.equal(meta.format, "webp");
  assert.equal(meta.width, 600);
  assert.equal(meta.height, 1000);
  const expectedKey = previewCacheObject("asset", original.sha256, {format: "webp", width: 600});
  assert.equal(expectedKey, `display-previews/asset/${original.sha256}-w600.webp`);
  assert.ok(stored.has(expectedKey));
});


test("HTTP rejects unsupported methods and query shapes without cacheable errors", async () => {
  for (const [method, query, expected] of [
    ["POST", {}, 405], ["GET", {}, 400], ["GET", {id: ["asset"], thumb: "url"}, 400],
    ["GET", {id: "asset", thumb: "url", url: "https://private"}, 400],
    ["GET", {id: "asset", thumb: "url", fmt: "png"}, 400],
    ["GET", {id: "asset", thumb: "url", w: "0"}, 400],
    ["GET", {id: "asset", thumb: "url", w: "abc"}, 400],
    ["GET", {id: "../asset", thumb: "url"}, 404],
  ] as const) {
    let status = 200;
    const headers: Record<string, string> = {};
    const response = {
      set(key: string, value: string) {
        headers[key] = value;
        return this;
      },
      status(value: number) {
        status = value;
        return this;
      },
      send() {
        return this;
      },
    };
    await wallpaperPreview({method, query} as unknown as Parameters<typeof wallpaperPreview>[0],
      response as unknown as Parameters<typeof wallpaperPreview>[1]);
    assert.equal(status, expected);
    assert.equal(headers["Cache-Control"], "no-store");
  }
});

test("a priced creator wall is never previewed, even when its original is approved and protected", async (t) => {
  const {store, url, get} = await setup(t);
  store.set("walls/document", {...store.get("walls/document"), creatorPrice: 40});
  await assert.rejects(loadWallpaperPreview("asset", url), {message: "Preview unavailable"});
  assert.equal(get.mock.callCount(), 0);
});

test("an access refusal over HTTP sends no image and reads nothing from R2, even with a stored preview", async (t) => {
  const {store, url, original, head, get, getWithMeta} = await setup(t);
  await loadWallpaperPreview("asset", url);
  const reads = () => head.mock.callCount() + get.mock.callCount() + getWithMeta.mock.callCount();
  const before = reads();
  const wall = store.get("walls/document");
  assert.ok(wall);
  for (const patch of [{creatorPrice: 40}, {review: false}, {is_streak_exclusive: true}, {dropReserved: true},
    {dropWeek: "2026-W52"}, {wallpaper_thumb: "https://images.example.com/previews/changed.img"}]) {
    store.set("walls/document", {...wall, ...patch});
    for (const headers of [{}, {"if-none-match": previewEtag(previewCacheObject("asset", original.sha256))}] as
      Array<Record<string, string>>) {
      assertRefused(await request(url, headers), JSON.stringify(patch));
    }
  }
  store.set("walls/document", wall);
  assertRefused(await request(`${url}?old`), "a thumbnail that is not the wall's current one");
  assert.equal(reads(), before);
});

test("an integrity refusal over HTTP drops a stored preview whose early read already finished", {timeout: 5000}, async (t) => {
  const {store, url, original, head, getWithMeta, stored} = await setup(t);
  await loadWallpaperPreview("asset", url);
  let finished: () => void = () => undefined;
  let previewRead = new Promise<void>(() => undefined);
  getWithMeta.mock.mockImplementation(async (_bucket: string, object: string) => {
    setImmediate(finished);
    return stored.get(object) ?? null;
  });
  const goodHead = {...original, gitSha: original.sha, uploadId: "imported", size: 1};
  let originalHead: () => typeof goodHead | null = () => goodHead;
  head.mock.mockImplementation(async () => {
    await previewRead;
    return originalHead() as typeof goodHead;
  });
  const registryPath = `r2ObjectRegistry/${original.objectId}`;
  const registry = store.get(registryPath);
  assert.ok(registry);
  const collection = db.collection.bind(db);
  t.mock.method(db, "collection", (name: string) => name !== "r2ObjectRegistry" ? collection(name) :
    {doc: (id: string) => ({get: async () => {
      await previewRead;
      return collection(name).doc(id).get();
    }})});
  const attempt = () => {
    previewRead = new Promise<void>((resolve) => {
      finished = resolve;
    });
    return request(url);
  };
  const etag = previewEtag(previewCacheObject("asset", original.sha256));
  const refusedBothWays = async (reason: string) => {
    assertRefused(await attempt(), reason);
    previewRead = Promise.resolve();
    assertRefused(await request(url, {"if-none-match": etag}), `${reason}, matching If-None-Match`);
  };
  assert.equal((await attempt()).status, 200, "the same setup serves the image when every check passes");

  store.set(registryPath, {...registry, status: "tombstoned"});
  await refusedBothWays("tombstoned registry");
  store.delete(registryPath);
  await refusedBothWays("missing registry");
  store.set(registryPath, registry);
  for (const [reason, next] of [
    ["changed original", () => ({...goodHead, sha256: "e".repeat(64)})],
    ["missing original", () => null],
    ["R2 HEAD error", () => {
      throw new Error("R2 HEAD failed (500)");
    }],
  ] as Array<[string, typeof originalHead]>) {
    originalHead = next;
    await refusedBothWays(reason);
  }
});

test("a failed check refuses at once while the stored preview is still being read", {timeout: 5000}, async (t) => {
  const {url, getWithMeta, setOriginalHead} = await setup(t);
  await loadWallpaperPreview("asset", url);
  getWithMeta.mock.mockImplementation(() => new Promise<never>(() => undefined));
  setOriginalHead({sha256: "e".repeat(64)});
  assertRefused(await request(url), "pending read");
});

test("a duplicate wall id or an old thumbnail is refused for a desktop variant before any other read", async (t) => {
  const {store, url, head} = await setup(t);
  const premium = t.mock.method(webCatalogDeps, "premium", async () => []);
  const version = "a".repeat(16);
  await assert.rejects(loadWallpaperPreview("asset", `${url}?old`, "desktop", version), {message: "Preview unavailable"});
  store.set("walls/duplicate", store.get("walls/document") ?? {});
  await assert.rejects(loadWallpaperPreview("asset", url, "desktop", version), {message: "Preview unavailable"});
  assert.equal(premium.mock.callCount(), 0);
  assert.equal(head.mock.callCount(), 0);
});

test("verifyStoredUpload checks the registry and stored object together, prefers registry errors, then checks bytes", async (t) => {
  const {store, original, head, get, setOriginalHead, setSourceBytes} = await setup(t);
  const size = 4096;
  setOriginalHead({size});
  await verifyStoredUpload(original, size, true);
  setSourceBytes(Buffer.from("tampered"));
  await assert.rejects(verifyStoredUpload(original, size, true), {message: "Retained upload content mismatch"});
  get.mock.resetCalls();
  await assert.rejects(verifyStoredUpload(original, size + 1, true), {message: "Retained upload mismatch"});
  setOriginalHead({sha256: "e".repeat(64)});
  await assert.rejects(verifyStoredUpload(original, undefined, true), {message: "Retained upload mismatch"});
  assert.equal(get.mock.callCount(), 0);
  head.mock.resetCalls();
  store.delete(`r2ObjectRegistry/${original.objectId}`);
  await assert.rejects(verifyStoredUpload(original, undefined, true), {message: "Retained upload registry mismatch"});
  assert.equal(head.mock.callCount(), 1);
  assert.equal(get.mock.callCount(), 0);

  let releaseRegistry!: () => void;
  const registryGate = new Promise<void>((resolve) => {
    releaseRegistry = resolve;
  });
  const origCollection = db.collection.bind(db);
  const regMock = t.mock.method(db, "collection", (name: string) => {
    const col = origCollection(name);
    if (name !== "r2ObjectRegistry") return col;
    return {
      ...col,
      doc: (id: string) => {
        const docRef = col.doc(id);
        return {
          ...docRef,
          get: async () => {
            await registryGate;
            throw new Error("registry boom");
          },
        };
      },
    };
  });
  head.mock.mockImplementationOnce(async () => {
    releaseRegistry();
    throw new Error("head boom");
  });
  await assert.rejects(verifyStoredUpload(original, undefined, true), {message: "registry boom"});
  assert.equal(get.mock.callCount(), 0);
  regMock.mock.restore();
  head.mock.resetCalls();
  await assert.rejects(verifyStoredUpload({...original, objectId: "not-an-object-id"}),
    {message: "Retained upload identity is invalid"});
  assert.equal(head.mock.callCount(), 0);
});

async function request(thumb: string, headers: Record<string, string> = {}) {
  const mock = mockHttpResponse();
  await wallpaperPreview({method: "GET", query: {id: "asset", thumb}, headers} as unknown as
    Parameters<typeof wallpaperPreview>[0], mock.response as unknown as Parameters<typeof wallpaperPreview>[1]);
  return mock.result;
}

function assertRefused(result: Awaited<ReturnType<typeof request>>, reason: string) {
  assert.deepEqual(result, {status: 404, headers: {"Cache-Control": "no-store"}, contentType: undefined,
    body: "Preview unavailable"}, reason);
}
