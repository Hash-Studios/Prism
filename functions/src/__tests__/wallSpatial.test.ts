import assert from "node:assert/strict";
import test from "node:test";
import sharp from "sharp";
import {
  spatialClockProfile,
  spatialClockSafeTierFor,
  spatialMap,
  spatialScore,
  spatialTierFor,
  storeSpatialMap,
  type SpatialScore,
  type WallSpatialDeps,
  wallSpatialFor,
} from "../wallSpatial";
import {R2Storage} from "../r2Storage";

const WALL_URL = "https://raw.githubusercontent.com/o/r/main/a.jpg";
const MAP_URL = "https://v3b.fal.media/files/x.png";

/** A 64x128 grey image: the top half is 20 and the bottom half is 220. */
function twoLevelRaw(): Buffer {
  const raw = Buffer.alloc(64 * 128);
  raw.fill(220);
  raw.fill(20, 0, 64 * 64);
  return raw;
}

async function twoLevelPng(): Promise<Buffer> {
  return sharp(twoLevelRaw(), {raw: {width: 64, height: 128, channels: 1}}).png().toBuffer();
}

function falFetch(calls: Array<{url: string; init: RequestInit}>, map: Buffer, mapUrl = MAP_URL, source = map) {
  return async (url: string, init: RequestInit): Promise<Response> => {
    calls.push({url, init});
    if (url.startsWith("https://fal.run/")) return Response.json({image: {url: mapUrl}});
    if (url === WALL_URL) return new Response(new Uint8Array(source), {headers: {"content-type": "image/png"}});
    return new Response(new Uint8Array(map));
  };
}

function deps(overrides: Partial<WallSpatialDeps> = {}): WallSpatialDeps {
  return {
    fetch: async () => {
      throw new Error("fetch not expected");
    },
    key: () => "k",
    store: async (object) => `https://img.example/${object}`,
    prefix: "spatial-test/v1",
    ...overrides,
  };
}

test("a two-level image splits fully into near and far parts", () => {
  const pixels = new Uint8Array(1000);
  pixels.fill(20, 0, 600);
  pixels.fill(220, 600);
  const expected: SpatialScore = {split: 1, gap: 0.784, near: 0.4};
  assert.deepEqual(spatialScore(pixels), expected);
});

test("a flat image has no split", () => {
  assert.deepEqual(spatialScore(new Uint8Array(1000).fill(128)), {split: 0, gap: 0, near: 0});
});

test("an empty image has no split", () => {
  assert.deepEqual(spatialScore(new Uint8Array(0)), {split: 0, gap: 0, near: 0});
});

test("a repeated linear ramp gives a split near 0.75", () => {
  const pixels = new Uint8Array(256 * 4);
  for (let i = 0; i < pixels.length; i++) pixels[i] = i % 256;
  const {split} = spatialScore(pixels);
  assert.ok(split > 0.74 && split < 0.76, `split was ${split}`);
});

test("a strong split with a near part of the right size is great", () => {
  assert.equal(spatialTierFor({split: 0.9, gap: 0.6, near: 0.3}), "great");
});

test("a split just under the great bar is ok", () => {
  assert.equal(spatialTierFor({split: 0.8, gap: 0.5, near: 0.3}), "ok");
});

test("a near part above the allowed share is none", () => {
  assert.equal(spatialTierFor({split: 0.9, gap: 0.6, near: 0.9}), "none");
});

test("a split below the ok bar is none", () => {
  assert.equal(spatialTierFor({split: 0.7, gap: 0.6, near: 0.3}), "none");
});

test("a wall image gets its tier and a 256 px grey WebP map stored under a content-addressed key", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  const stored: Array<{object: string; bytes: Buffer}> = [];
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: falFetch(calls, await twoLevelPng(), MAP_URL, await twoLevelPng()),
    store: async (object, bytes) => {
      stored.push({object, bytes});
      return `https://img.example/${object}`;
    },
  }));
  assert.equal(result?.tier, "great");
  assert.equal(result?.v, 1);
  assert.equal(stored.length, 1);
  assert.match(stored[0].object, /^spatial-test\/v1\/w1-[a-f0-9]{64}\.webp$/);
  assert.equal(result?.map, `https://img.example/${stored[0].object}`);
  const meta = await sharp(stored[0].bytes).metadata();
  assert.equal(meta.format, "webp");
  assert.equal(meta.depth, "uchar");
  assert.equal(Math.max(meta.width ?? 0, meta.height ?? 0), 256);
  assert.equal(calls.length, 3);
  assert.equal(calls[0].url, WALL_URL);
  assert.equal((calls[0].init as RequestInit).redirect, "manual");
  assert.equal(calls[1].url, "https://fal.run/fal-ai/image-preprocessors/depth-anything/v2");
  const request = JSON.parse(calls[1].init.body as string) as {image_url: string};
  assert.match(request.image_url, /^data:image\/jpeg;base64,/);
  assert.deepEqual((calls[1].init.headers as Record<string, string>).Authorization, "Key k");
  assert.equal(calls[2].init.redirect, "error");
});

test("a changed map gets a new object key so force and retry cannot reuse stale bytes", async () => {
  const first = await twoLevelPng();
  const second = await sharp(Buffer.alloc(64 * 128, 128), {raw: {width: 64, height: 128, channels: 1}}).png().toBuffer();
  const objects: string[] = [];
  const store = async (object: string) => {
    objects.push(object);
    return `https://img.example/${object}`;
  };
  const firstResult = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: falFetch([], first, MAP_URL, first), store,
  }));
  const secondResult = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: falFetch([], second, MAP_URL, first), store,
  }));
  assert.notEqual(firstResult?.map, secondResult?.map);
  assert.equal(new Set(objects).size, 2);
});

test("a source JPEG is auto-oriented before fal receives its data URI", async () => {
  const sharp = (await import("sharp")).default;
  const source = await sharp({create: {width: 64, height: 128, channels: 3, background: "red"}})
    .jpeg().withMetadata({orientation: 6}).toBuffer();
  const sourceMetadata = await sharp(source).metadata();
  assert.equal(sourceMetadata.orientation, 6);
  const calls: Array<{url: string; init: RequestInit}> = [];
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: async (url, init) => {
      calls.push({url, init});
      if (url === WALL_URL) return new Response(new Uint8Array(source), {headers: {"content-type": "image/jpeg"}});
      if (url.startsWith("https://fal.run/")) return Response.json({image: {url: MAP_URL}});
      return new Response(new Uint8Array(await twoLevelPng()));
    },
  }));
  assert.ok(result);
  const request = JSON.parse(calls[1].init.body as string) as {image_url: string};
  const normalized = Buffer.from(request.image_url.slice("data:image/jpeg;base64,".length), "base64");
  const normalizedMetadata = await sharp(normalized).metadata();
  assert.equal(normalizedMetadata.width, 128);
  assert.equal(normalizedMetadata.height, 64);
  assert.equal(normalizedMetadata.orientation, undefined);
});

test("a non-allowed wall host is rejected before any fetch", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  const fetch = falFetch(calls, await twoLevelPng());
  assert.equal(await wallSpatialFor("w1", {url: "https://evil.example.com/a.jpg"}, deps({fetch})), undefined);
  assert.equal(await wallSpatialFor("w1", {url: "http://raw.githubusercontent.com/a.jpg"}, deps({fetch})), undefined);
  assert.equal(calls.length, 0);
});

test("an allowed wall URL redirecting to a non-allowed host is rejected before fal", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  let stores = 0;
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: async (url, init) => {
      calls.push({url, init});
      return new Response(null, {status: 302, headers: {location: "https://evil.example/secret"}});
    },
    store: async () => {
      stores++;
      return "";
    },
  }));
  assert.equal(result, undefined);
  assert.deepEqual(calls.map((call) => call.url), [WALL_URL]);
  assert.equal(stores, 0);
});

test("a fal map host that is not fal.media is rejected and never stored", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  let stores = 0;
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: falFetch(calls, await twoLevelPng(), "https://evil.example.com/x.png"),
    store: async () => {
      stores++;
      return "";
    },
  }));
  assert.equal(result, undefined);
  assert.equal(stores, 0);
});

test("a fal map redirect is not followed and the map is never stored", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  let stores = 0;
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: async (url, init) => {
      calls.push({url, init});
      if (url === WALL_URL) return new Response(new Uint8Array(await twoLevelPng()));
      if (url.startsWith("https://fal.run/")) return Response.json({image: {url: MAP_URL}});
      return new Response(null, {status: 302, headers: {location: "https://evil.example/map.png"}});
    },
    store: async () => {
      stores++;
      return "";
    },
  }));
  assert.equal(result, undefined);
  assert.deepEqual(calls.map((call) => call.url), [WALL_URL,
    "https://fal.run/fal-ai/image-preprocessors/depth-anything/v2", MAP_URL]);
  assert.equal(calls[2].init.redirect, "error");
  assert.equal(stores, 0);
});

test("a fal error status gives undefined and stores nothing", async () => {
  let stores = 0;
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: async () => new Response("nope", {status: 500}),
    store: async () => {
      stores++;
      return "";
    },
  }));
  assert.equal(result, undefined);
  assert.equal(stores, 0);
});

test("an empty fal key gives undefined without any fetch", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: falFetch(calls, await twoLevelPng()),
    key: () => "",
  }));
  assert.equal(result, undefined);
  assert.equal(calls.length, 0);
});

test("a store that throws gives undefined", async () => {
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: falFetch([], await twoLevelPng()),
    store: async () => {
      throw new Error("r2 down");
    },
  }));
  assert.equal(result, undefined);
});

test("a wall id with a slash or invalid dots gives undefined without any fetch", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  const fetch = falFetch(calls, await twoLevelPng());
  for (const badId of [".", "..", "a..b", ".hidden", "foo.", "a/b", "a\\b", "a b", "a".repeat(201)]) {
    const result = await wallSpatialFor(badId, {url: WALL_URL}, deps({fetch}));
    assert.equal(result, undefined, `expected ${JSON.stringify(badId)} to be refused`);
  }
  assert.equal(calls.length, 0);
});

test("an upload-style wall id ending in .jpg is scored and stored as a .webp object", async (t) => {
  const uploadId = `wall_${"Ab12_".repeat(6)}1735586529000_${"scaled_1000012345_".repeat(4)}final.jpg`;
  assert.equal(uploadId.length, 130);
  const calls: Array<{url: string; init: RequestInit}> = [];
  const stored: Array<{object: string; bytes: Buffer}> = [];
  const result = await wallSpatialFor(uploadId, {url: WALL_URL}, deps({
    fetch: falFetch(calls, await twoLevelPng(), MAP_URL, await twoLevelPng()),
    store: async (object, bytes) => {
      stored.push({object, bytes});
      return `https://img.example/${object}`;
    },
  }));
  assert.equal(result?.tier, "great");
  assert.equal(result?.v, 1);
  assert.ok(result?.clockProfile);
  assert.equal(stored.length, 1);
  const escapedId = uploadId.replace(/\./g, "\\.");
  assert.match(stored[0].object, new RegExp(`^spatial-test/v1/${escapedId}-[a-f0-9]{64}\\.webp$`));
  assert.equal(result?.map, `https://img.example/${stored[0].object}`);

  const env = {...process.env};
  t.after(() => {
    process.env = env;
  });
  Object.assign(process.env, {R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access",
    R2_SECRET_ACCESS_KEY: "secret", R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview",
    R2_PREVIEW_BASE_URL: "https://images.example.com"});
  const contentTypes: string[] = [];
  t.mock.method(R2Storage.prototype, "put", async (...args: Parameters<R2Storage["put"]>) => {
    contentTypes.push(args[4]);
    return true;
  });
  const url = await storeSpatialMap(stored[0].object, stored[0].bytes);
  assert.equal(url, `https://images.example.com/${stored[0].object}`);
  assert.deepEqual(contentTypes, ["image/webp"]);
});

test("a JPEG input is sent to fal as a data URI", async () => {
  const calls: Array<{url: string; init: RequestInit}> = [];
  const jpeg = await sharp(twoLevelRaw(), {raw: {width: 64, height: 128, channels: 1}}).jpeg().toBuffer();
  const result = await wallSpatialFor("w1", {jpeg}, deps({fetch: falFetch(calls, await twoLevelPng())}));
  assert.notEqual(result, undefined);
  const body = JSON.parse(calls[0].init.body as string) as {image_url: string};
  assert.equal(body.image_url, `data:image/jpeg;base64,${jpeg.toString("base64")}`);
});

test("a large source is shrunk to 1536 px on the long side before fal receives it", async () => {
  const sharp = (await import("sharp")).default;
  const source = await sharp({create: {width: 2000, height: 4000, channels: 3, background: "red"}}).jpeg().toBuffer();
  const calls: Array<{url: string; init: RequestInit}> = [];
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: async (url, init) => {
      calls.push({url, init});
      if (url === WALL_URL) return new Response(new Uint8Array(source), {headers: {"content-type": "image/jpeg"}});
      if (url.startsWith("https://fal.run/")) return Response.json({image: {url: MAP_URL}});
      return new Response(new Uint8Array(await twoLevelPng()));
    },
  }));
  assert.ok(result);
  const request = JSON.parse(calls[1].init.body as string) as {image_url: string};
  const sent = await sharp(Buffer.from(request.image_url.slice("data:image/jpeg;base64,".length), "base64")).metadata();
  assert.deepEqual([sent.width, sent.height], [768, 1536]);
});

test("256 px WebP depth map shrinks realistic depth maps dramatically vs 512 px PNG while preserving greyscale output", async (t) => {
  const w = 512;
  const h = 910;
  const raw = Buffer.alloc(w * h);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const d = Math.hypot((x - w * 0.5) / (w * 0.3), (y - h * 0.45) / (h * 0.3));
      const val = d < 1 ?
        Math.round(180 + 70 * (1 - d) + Math.sin(x * 0.2) * 4 + Math.cos(y * 0.15) * 4) :
        Math.round(20 + (y / h) * 80 + Math.sin(x * 0.1 + y * 0.1) * 3);
      raw[y * w + x] = Math.max(0, Math.min(255, val));
    }
  }
  const sourceDepth = await sharp(raw, {raw: {width: w, height: h, channels: 1}}).png().toBuffer();
  const old512Png = await sharp(sourceDepth)
    .resize(512, 512, {fit: "inside"}).flatten({background: "#000000"}).toColourspace("b-w").normalise()
    .png({compressionLevel: 9}).toBuffer();
  const {bytes, pixels} = await spatialMap(sourceDepth);
  const meta = await sharp(bytes).metadata();
  assert.equal(meta.format, "webp");
  assert.equal(Math.max(meta.width ?? 0, meta.height ?? 0), 256);
  assert.ok(bytes.length < old512Png.length * 0.25,
    `expected >75% reduction, got ${bytes.length} vs ${old512Png.length}`);
  assert.equal(spatialTierFor(spatialScore(pixels)), "great");

  // Verify storeSpatialMap sends image/webp content-type for .webp objects
  const env = {...process.env};
  t.after(() => {
    process.env = env;
  });
  Object.assign(process.env, {R2_ACCOUNT_ID: "a".repeat(32), R2_ACCESS_KEY_ID: "access",
    R2_SECRET_ACCESS_KEY: "secret", R2_PRIVATE_BUCKET: "private", R2_PREVIEW_BUCKET: "preview",
    R2_PREVIEW_BASE_URL: "https://images.example.com"});
  const contentTypes: string[] = [];
  t.mock.method(R2Storage.prototype, "put", async (...args: Parameters<R2Storage["put"]>) => {
    contentTypes.push(args[4]);
    return true;
  });
  const url = await storeSpatialMap("spatial/v1/w1-abc.webp", bytes);
  assert.equal(url, "https://images.example.com/spatial/v1/w1-abc.webp");
  assert.deepEqual(contentTypes, ["image/webp"]);
});

test("spatialClockSafeTierFor classifies clear, layered, and crowded boundaries", () => {
  assert.equal(spatialClockSafeTierFor(0, 0), "clear");
  assert.equal(spatialClockSafeTierFor(0.039, 0.05), "clear");
  assert.equal(spatialClockSafeTierFor(0.02, 0.12), "layered");
  assert.equal(spatialClockSafeTierFor(0.04, 0), "layered");
  assert.equal(spatialClockSafeTierFor(0.24, 0.5), "layered");
  assert.equal(spatialClockSafeTierFor(0.241, 0.5), "crowded");
  assert.equal(spatialClockSafeTierFor(0.95, 1), "crowded");
});

test("spatialClockProfile scores clear sky above the clock as clear with zero shift", () => {
  const width = 118;
  const height = 256;
  const pixels = new Uint8Array(width * height);
  // Top half far sky (20), bottom half near foreground (230). Clock sits at y ~ 22%..31%.
  pixels.fill(20, 0, Math.floor(height * 0.5) * width);
  pixels.fill(230, Math.floor(height * 0.5) * width);
  const profile = spatialClockProfile(pixels, width, height);
  assert.equal(profile.clockSafeTier, "clear");
  assert.equal(profile.clockNearRatio, 0);
  assert.equal(profile.clockEdgeOverlap, 0);
  assert.equal(profile.suggestedOffsetY, 0);
  assert.ok(profile.fgThreshold > 0.4 && profile.fgThreshold < 0.6);
});

test("spatialClockProfile scores near foreground touching bottom 25% of clock as layered", () => {
  const width = 118;
  const height = 256;
  const pixels = new Uint8Array(width * height);
  // Canonical clock top is 190/852 (22.3%), split is 242.5/852 (28.5%), bottom is 260/852 (30.5%).
  // Put foreground starting right at 29% height so top 75% is clear and bottom 25% overlaps cleanly.
  const startRow = Math.floor(height * 0.29);
  pixels.fill(20, 0, startRow * width);
  pixels.fill(235, startRow * width);
  const profile = spatialClockProfile(pixels, width, height);
  assert.equal(profile.clockSafeTier, "layered");
  assert.ok(profile.clockNearRatio < 0.04, `expected clean top75, got ${profile.clockNearRatio}`);
  assert.ok(profile.clockEdgeOverlap >= 0.5, `expected strong bottom25 edge, got ${profile.clockEdgeOverlap}`);
});

test("spatialClockProfile flags near-plane clutter behind the clock as crowded and suggests a shift", () => {
  const width = 118;
  const height = 256;
  const pixels = new Uint8Array(width * height);
  // Far sky at top 18%, near subject starting at 20% height (covering entire clock box).
  const startRow = Math.floor(height * 0.20);
  pixels.fill(20, 0, startRow * width);
  pixels.fill(235, startRow * width);
  const profile = spatialClockProfile(pixels, width, height);
  assert.equal(profile.clockSafeTier, "crowded");
  assert.ok(profile.clockNearRatio > 0.8, `expected high near ratio, got ${profile.clockNearRatio}`);
  assert.ok(profile.suggestedOffsetY < 0, `expected negative shift to pull sky over clock, got ${profile.suggestedOffsetY}`);
  assert.ok(profile.suggestedOffsetY >= -0.18 && profile.suggestedOffsetY <= 0.18);
});

test("spatialClockProfile treats flat or empty depth maps as clear without throwing", () => {
  const flat = spatialClockProfile(new Uint8Array(100 * 200).fill(128), 100, 200);
  assert.deepEqual(flat, {
    clockNearRatio: 0,
    clockEdgeOverlap: 0,
    fgThreshold: 0.75,
    clockSafeTier: "clear",
    suggestedOffsetY: 0,
  });
  const empty = spatialClockProfile(new Uint8Array(0), 0, 0);
  assert.equal(empty.clockSafeTier, "clear");
  assert.equal(empty.suggestedOffsetY, 0);
});

test("wallSpatialFor attaches additive clockProfile while keeping tier, map, and v unchanged", async () => {
  const result = await wallSpatialFor("w1", {url: WALL_URL}, deps({
    fetch: falFetch([], await twoLevelPng(), MAP_URL, await twoLevelPng()),
  }));
  assert.ok(result);
  assert.equal(result.tier, "great");
  assert.equal(result.v, 1);
  assert.ok(result.clockProfile);
  assert.equal(result.clockProfile.clockSafeTier, "clear");
  assert.equal(result.clockProfile.clockNearRatio, 0);
});
