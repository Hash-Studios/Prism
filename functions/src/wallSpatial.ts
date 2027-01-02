import {createHash} from "node:crypto";
import {logger} from "firebase-functions/v2";
import {checkedImageUrl, fetchImageBuffer} from "./wallColors";
import {CLOCK_TOP_SHARE, DEPTH_CLOCK, DEPTH_SCREEN, type DepthImage, falKey} from "./wallDepth";
import {R2Storage, r2Env} from "./r2Storage";

export const SPATIAL_VERSION = 1;
export type SpatialTier = "great" | "ok" | "none";
export type SpatialClockSafeTier = "clear" | "layered" | "crowded";

/** Clock-zone depth metrics derived from the in-memory depth map on a canonical 9:19.5 Lock Screen crop. */
export interface SpatialClockProfile {
  /** Fraction [0..1] of top 75% of the canonical clock box in the near plane. */
  clockNearRatio: number;
  /** Fraction [0..1] of bottom 25% of the canonical clock box in the near plane. */
  clockEdgeOverlap: number;
  /** Near-plane depth cutoff [0..1] separating foreground from background. */
  fgThreshold: number;
  /** Whether the near plane stays clear of, layers nicely with, or crowds the Lock Screen clock. */
  clockSafeTier: SpatialClockSafeTier;
  /** Precomputed best vertical shift [-0.18..0.18] normalized height from an 11-step 1D scan. */
  suggestedOffsetY: number;
}

export interface WallSpatial {
  tier: SpatialTier;
  /** Public R2 URL of a grey depth map (WebP, 256 px on the long side; older walls may keep a 512 px PNG). Bright is near. */
  map: string;
  v: number;
  /** Additive clock-zone depth evaluation; absent on older documents written before clock awareness. */
  clockProfile?: SpatialClockProfile;
}

/** How clearly the depth map splits into a near part and a far part. */
export interface SpatialScore {
  /** Otsu's between-class variance over the total variance, 0 to 1. A flat gradient gives 0.75. */
  split: number;
  /** Mean brightness of the near part minus the far part, 0 to 1. */
  gap: number;
  /** Share of pixels in the near part, 0 to 1. */
  near: number;
}

export const SPATIAL_MAP_SIZE = 256;
export const SPATIAL_MAP_PREFIX = "spatial/v1";

// ponytail: first-guess thresholds from a 10-wall sample. Tune them against real iPhone Spatial Scene results.
const SPATIAL_TIERS: ReadonlyArray<{tier: Exclude<SpatialTier, "none">; split: number; gap: number; near: [number, number]}> = [
  {tier: "great", split: 0.85, gap: 0.4, near: [0.08, 0.65]},
  {tier: "ok", split: 0.78, gap: 0.28, near: [0.04, 0.8]},
];

const CLOCK_CROWDED_THRESHOLD = 0.24;
const CLOCK_LAYERED_TOP_MIN = 0.04;
const CLOCK_LAYERED_EDGE_MIN = 0.08;
const FLAT_DEPTH_GAP_MIN = 0.12;
const AUTO_FRAME_MAX_ZOOM = 1.18;
const OFFSET_SCAN_HALF_RANGE = 0.18;
const OFFSET_SCAN_STEPS = 11;

const FAL_DEPTH_URL = "https://fal.run/fal-ai/image-preprocessors/depth-anything/v2";
const FAL_TIMEOUT_MS = 60_000;
const MAX_MAP_BYTES = 10 * 1024 * 1024;
/** The map is only SPATIAL_MAP_SIZE, so fal never needs the full wall. */
const FAL_INPUT_SIZE = 1536;
const WALL_ID = /^(?=.{1,200}$)[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*$/;

export type SpatialFetch = (url: string, init: RequestInit) => Promise<Response>;
/** Saves a depth map under `object` and returns its public URL. */
export type SpatialStore = (object: string, bytes: Buffer) => Promise<string>;

export interface WallSpatialDeps {
  fetch: SpatialFetch;
  /** Read at call time, because a secret has a value only while the function runs. */
  key: () => string;
  store: SpatialStore;
  /** R2 folder of the map. Tests and the proof run use their own. */
  prefix?: string;
}

const round3 = (value: number): number => {
  const rounded = Math.round(value * 1000) / 1000;
  return Object.is(rounded, -0) ? 0 : rounded;
};

interface OtsuResult {
  score: SpatialScore;
  cutoff: number;
}

function otsuAnalysis(pixels: Uint8Array): OtsuResult {
  const total = pixels.length;
  if (total === 0) return {score: {split: 0, gap: 0, near: 0}, cutoff: 192};
  const histogram = new Array<number>(256).fill(0);
  for (const value of pixels) histogram[value]++;
  let sum = 0;
  for (let i = 0; i < 256; i++) sum += i * histogram[i];
  const mean = sum / total;
  let variance = 0;
  for (let i = 0; i < 256; i++) variance += histogram[i] * (i - mean) ** 2;
  variance /= total;
  if (variance === 0) return {score: {split: 0, gap: 0, near: 0}, cutoff: 192};

  let best = {between: -1, gap: 0, near: 0, farMean: 0, nearMean: 255};
  let farCount = 0;
  let farSum = 0;
  for (let t = 0; t < 255; t++) {
    farCount += histogram[t];
    farSum += t * histogram[t];
    const nearCount = total - farCount;
    if (farCount === 0 || nearCount === 0) continue;
    const farMean = farSum / farCount;
    const nearMean = (sum - farSum) / nearCount;
    const between = farCount * nearCount * (nearMean - farMean) ** 2 / (total * total);
    if (between > best.between) {
      best = {between, gap: (nearMean - farMean) / 255, near: nearCount / total, farMean, nearMean};
    }
  }
  const cutoff = (best.farMean + best.nearMean) / 2;
  return {
    score: {split: round3(best.between / variance), gap: round3(best.gap), near: round3(best.near)},
    cutoff,
  };
}

/** Otsu split of 8-bit depth values, where bright is near. */
export function spatialScore(pixels: Uint8Array): SpatialScore {
  return otsuAnalysis(pixels).score;
}

export function spatialTierFor(score: SpatialScore): SpatialTier {
  const match = SPATIAL_TIERS.find((rule) => score.split >= rule.split && score.gap >= rule.gap &&
    score.near >= rule.near[0] && score.near <= rule.near[1]);
  return match?.tier ?? "none";
}

/** Classifies Lock Screen clock-zone near-plane overlap into clear, layered, or crowded. */
export function spatialClockSafeTierFor(clockNearRatio: number, clockEdgeOverlap: number): SpatialClockSafeTier {
  if (clockNearRatio > CLOCK_CROWDED_THRESHOLD) return "crowded";
  if (clockNearRatio >= CLOCK_LAYERED_TOP_MIN || clockEdgeOverlap >= CLOCK_LAYERED_EDGE_MIN) return "layered";
  return "clear";
}

/**
 * Evaluates near-plane coverage over the canonical iPhone 15 Pro Lock Screen clock box directly from the
 * in-memory depth map buffer ($0 extra inference cost) and scans 11 vertical offsets for the cleanest shift.
 */
export function spatialClockProfile(pixels: Uint8Array, width: number, height: number): SpatialClockProfile {
  if (width <= 0 || height <= 0 || pixels.length !== width * height) {
    return {
      clockNearRatio: 0,
      clockEdgeOverlap: 0,
      fgThreshold: 0.75,
      clockSafeTier: "clear",
      suggestedOffsetY: 0,
    };
  }
  const {score, cutoff} = otsuAnalysis(pixels);
  if (score.gap < FLAT_DEPTH_GAP_MIN) {
    return {
      clockNearRatio: 0,
      clockEdgeOverlap: 0,
      fgThreshold: 0.75,
      clockSafeTier: "clear",
      suggestedOffsetY: 0,
    };
  }

  const screenAspect = DEPTH_SCREEN.width / DEPTH_SCREEN.height;
  const imageAspect = width / height;
  const baseVisW = screenAspect > imageAspect ? 1 : screenAspect / imageAspect;
  const baseVisH = screenAspect > imageAspect ? imageAspect / screenAspect : 1;

  const clockLeft = DEPTH_CLOCK.left / DEPTH_SCREEN.width;
  const clockRight = DEPTH_CLOCK.right / DEPTH_SCREEN.width;
  const clockTop = DEPTH_CLOCK.top / DEPTH_SCREEN.height;
  const clockBottom = DEPTH_CLOCK.bottom / DEPTH_SCREEN.height;
  const clockSplitY = clockTop + CLOCK_TOP_SHARE * (clockBottom - clockTop);

  const sampleRegion = (
    yStart: number,
    yEnd: number,
    cols: number,
    rows: number,
    effVisW: number,
    effVisH: number,
    centerY: number,
  ): number => {
    let nearCount = 0;
    const total = cols * rows;
    for (let r = 0; r < rows; r++) {
      const sy = yStart + ((r + 0.5) / rows) * (yEnd - yStart);
      const v = Math.min(1, Math.max(0, centerY + (sy - 0.5) * effVisH));
      const py = Math.min(height - 1, Math.floor(v * height));
      const rowOffset = py * width;
      for (let c = 0; c < cols; c++) {
        const sx = clockLeft + ((c + 0.5) / cols) * (clockRight - clockLeft);
        const u = Math.min(1, Math.max(0, 0.5 + (sx - 0.5) * effVisW));
        const px = Math.min(width - 1, Math.floor(u * width));
        if (pixels[rowOffset + px] >= cutoff) nearCount++;
      }
    }
    return nearCount / total;
  };

  const evaluateAtOffset = (offsetY: number): {top75: number; bottom25: number; zoom: number; appliedOffsetY: number} => {
    const absOffset = Math.abs(offsetY);
    const slackHalf = Math.max(0, (1 - baseVisH) / 2);
    let zoom = 1;
    if (absOffset > 0 && absOffset * baseVisH > slackHalf) {
      const neededVisH = Math.max(baseVisH / AUTO_FRAME_MAX_ZOOM, 1 - 2 * absOffset * baseVisH);
      zoom = Math.min(AUTO_FRAME_MAX_ZOOM, Math.max(1, baseVisH / neededVisH));
    }
    const effVisW = baseVisW / zoom;
    const effVisH = baseVisH / zoom;
    const maxCenterShift = Math.max(0, (1 - effVisH) / 2);
    const rawShift = offsetY * effVisH;
    const clampedShift = Math.min(maxCenterShift, Math.max(-maxCenterShift, rawShift));
    const centerY = 0.5 + clampedShift;
    const appliedOffsetY = effVisH > 0 ? clampedShift / effVisH : 0;
    return {
      top75: sampleRegion(clockTop, clockSplitY, 24, 12, effVisW, effVisH, centerY),
      bottom25: sampleRegion(clockSplitY, clockBottom, 24, 6, effVisW, effVisH, centerY),
      zoom,
      appliedOffsetY,
    };
  };

  const baseline = evaluateAtOffset(0);
  const clockNearRatio = round3(baseline.top75);
  const clockEdgeOverlap = round3(baseline.bottom25);
  const clockSafeTier = spatialClockSafeTierFor(clockNearRatio, clockEdgeOverlap);

  let bestOffsetY = 0;
  let bestCost = Number.POSITIVE_INFINITY;
  for (let i = 0; i < OFFSET_SCAN_STEPS; i++) {
    const candidateOffset = -OFFSET_SCAN_HALF_RANGE + (2 * OFFSET_SCAN_HALF_RANGE * i) / (OFFSET_SCAN_STEPS - 1);
    const candidate = evaluateAtOffset(candidateOffset);
    const tier = spatialClockSafeTierFor(candidate.top75, candidate.bottom25);
    let cost = 0;
    if (tier === "crowded") {
      cost += 10 + (candidate.top75 - CLOCK_CROWDED_THRESHOLD) * 20;
    } else if (tier === "layered") {
      cost += candidate.top75 * 1.5 - (candidate.bottom25 >= CLOCK_LAYERED_EDGE_MIN ? 0.35 : 0);
    } else {
      cost -= 0.25;
    }
    cost += Math.abs(candidate.appliedOffsetY) * 1.2 + (candidate.zoom - 1) * 2;
    if (cost < bestCost - 1e-6 || (Math.abs(cost - bestCost) <= 1e-6 && Math.abs(candidate.appliedOffsetY) < Math.abs(bestOffsetY))) {
      bestCost = cost;
      bestOffsetY = candidate.appliedOffsetY;
    }
  }

  return {
    clockNearRatio,
    clockEdgeOverlap,
    fgThreshold: round3(cutoff / 255),
    clockSafeTier,
    suggestedOffsetY: round3(bestOffsetY),
  };
}

/** The map as stored (greyscale WebP, long side SPATIAL_MAP_SIZE, stretched to the full range) and its pixels. */
export async function spatialMap(depth: Buffer): Promise<{bytes: Buffer; pixels: Uint8Array; width: number; height: number}> {
  const sharp = (await import("sharp")).default;
  const grey = sharp(depth, {limitInputPixels: 40_000_000})
    .resize(SPATIAL_MAP_SIZE, SPATIAL_MAP_SIZE, {fit: "inside"})
    .flatten({background: "#000000"})
    .toColourspace("b-w")
    .normalise();
  const {data, info} = await grey.clone().raw().toBuffer({resolveWithObject: true});
  const bytes = await grey.webp({quality: 90, effort: 4}).toBuffer();
  return {bytes, pixels: data, width: info.width, height: info.height};
}

/** The Depth Anything v2 map of an image URL or data URI. fal answers with a URL on its own CDN. */
async function falDepth(imageUrl: string, key: string, fetchImpl: SpatialFetch): Promise<Buffer> {
  if (key.trim() === "") throw new Error("FAL_API_KEY is empty");
  const signal = AbortSignal.timeout(FAL_TIMEOUT_MS);
  const response = await fetchImpl(FAL_DEPTH_URL, {
    method: "POST",
    headers: {"Authorization": `Key ${key}`, "content-type": "application/json"},
    body: JSON.stringify({image_url: imageUrl}),
    signal,
  });
  if (!response.ok) throw new Error(`fal request failed with ${response.status}`);
  const body = (await response.json()) as {image?: {url?: unknown}} | null;
  const mapUrl = typeof body?.image?.url === "string" ? new URL(body.image.url) : null;
  if (!mapUrl || mapUrl.protocol !== "https:" || !(mapUrl.hostname === "fal.media" ||
    mapUrl.hostname.endsWith(".fal.media"))) {
    throw new Error("fal depth map is not on fal.media");
  }
  const map = await fetchImpl(mapUrl.href, {signal, redirect: "error"});
  if (!map.ok) throw new Error(`fal depth map download failed with ${map.status}`);
  const bytes = Buffer.from(await map.arrayBuffer());
  if (bytes.length === 0 || bytes.length > MAX_MAP_BYTES) throw new Error("fal depth map size is invalid");
  return bytes;
}

/** Puts the map in the public R2 preview bucket, next to the wall previews. An existing object is kept. */
export const storeSpatialMap: SpatialStore = async (object, bytes) => {
  const base = r2Env("R2_PREVIEW_BASE_URL");
  if (!base) throw new Error("R2_PREVIEW_BASE_URL is not set");
  const contentType = object.endsWith(".webp") ? "image/webp" : "image/png";
  await new R2Storage().put("preview", object, bytes,
    {sha256: createHash("sha256").update(bytes).digest("hex")}, contentType);
  return `${base.replace(/\/$/, "")}/${object}`;
};

/**
 * The Spatial Scene tier and depth map of a wall image: an allowed https URL, or JPEG bytes. Never throws: a failure
 * is logged and gives undefined, so the wall keeps no `spatial` field and a backfill can try again.
 */
export async function wallSpatialFor(
  wallId: string,
  image: DepthImage,
  deps: WallSpatialDeps = {fetch: (url, init) => fetch(url, init), key: () => falKey.value(), store: storeSpatialMap},
): Promise<WallSpatial | undefined> {
  try {
    if (!WALL_ID.test(wallId)) throw new Error("wall id is not valid");
    const key = deps.key();
    if (key.trim() === "") throw new Error("FAL_API_KEY is empty");
    let imageUrl: string;
    if ("url" in image) {
      const bytes = await fetchImageBuffer(checkedImageUrl(image.url).href, deps.fetch);
      const sharp = (await import("sharp")).default;
      const jpeg = await sharp(bytes, {limitInputPixels: 100_000_000}).rotate()
        .resize(FAL_INPUT_SIZE, FAL_INPUT_SIZE, {fit: "inside", withoutEnlargement: true}).jpeg({quality: 90}).toBuffer();
      imageUrl = `data:image/jpeg;base64,${jpeg.toString("base64")}`;
    } else {
      imageUrl = `data:image/jpeg;base64,${image.jpeg.toString("base64")}`;
    }
    const {bytes, pixels, width, height} = await spatialMap(await falDepth(imageUrl, key, deps.fetch));
    const score = spatialScore(pixels);
    const tier = spatialTierFor(score);
    const clockProfile = spatialClockProfile(pixels, width, height);
    logger.info("wallSpatial: scored", {wallId, tier, ...score, clockSafeTier: clockProfile.clockSafeTier});
    const mapHash = createHash("sha256").update(bytes).digest("hex");
    const map = await deps.store(`${deps.prefix ?? SPATIAL_MAP_PREFIX}/${wallId}-${mapHash}.webp`, bytes);
    return {tier, map, v: SPATIAL_VERSION, clockProfile};
  } catch (error) {
    logger.warn("wallSpatial: could not check the Spatial Scene", {
      wallId,
      error: error instanceof Error ? error.message : String(error),
    });
    return undefined;
  }
}
