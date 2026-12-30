// Shared HTTP caching helpers: weak ETags, RFC 9110 If-None-Match matching, 304 responses, and edge cache access.

/**
 * Firestore REST in the US, where the database is (nam5). The default host answers from the place nearest to the
 * visitor, which costs up to 0.8 s more for one read in India. CATALOG_FIRESTORE_ORIGIN sets another host.
 */
export const FIRESTORE_ORIGIN = 'https://firestore.us.rep.googleapis.com';

const TEXT_ENCODER = new TextEncoder();
const ETAG_TOKEN_REGEX = /(?:W\/)?"(?:[^"\\]|\\.)*"/g;
const NOT_MODIFIED_HEADERS = [
  'etag',
  'cache-control',
  'vary',
  'expires',
  'date',
  'content-location',
  'x-content-type-options',
] as const;

export function utf8Bytes(text: string): Uint8Array {
  return TEXT_ENCODER.encode(text);
}

export function utf8ByteLength(text: string): number {
  return TEXT_ENCODER.encode(text).byteLength;
}

/** Deterministic 64-bit hex digest (two independent 32-bit FNV-1a lanes) for synchronous static assets. */
export function hashHexSync(input: string | Uint8Array): string {
  const bytes = typeof input === 'string' ? TEXT_ENCODER.encode(input) : input;
  let h1 = 0x811c9dc5;
  let h2 = 0x050c5d1f;
  for (let i = 0; i < bytes.length; i += 1) {
    const b = bytes[i];
    h1 ^= b;
    h1 = Math.imul(h1, 0x01000193);
    h2 ^= b ^ ((i + 1) & 0xff);
    h2 = Math.imul(h2, 0x01000193);
  }
  // Final avalanche mix for both lanes.
  h1 ^= h1 >>> 16;
  h1 = Math.imul(h1, 0x85ebca6b);
  h1 ^= h1 >>> 13;
  h2 ^= h2 >>> 16;
  h2 = Math.imul(h2, 0xc2b2ae35);
  h2 ^= h2 >>> 13;
  return (h1 >>> 0).toString(16).padStart(8, '0') + (h2 >>> 0).toString(16).padStart(8, '0');
}

export function weakEtagSync(input: string | Uint8Array): string {
  return `W/"${hashHexSync(input)}"`;
}

/** Fast deterministic weak ETag from a 96-bit SHA-256 prefix via Web Crypto. */
export async function computeWeakEtag(data: Uint8Array | ArrayBuffer | string): Promise<string> {
  const bytes = typeof data === 'string'
    ? TEXT_ENCODER.encode(data)
    : data instanceof Uint8Array
      ? data
      : new Uint8Array(data);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
  let hex = '';
  for (let i = 0; i < 12; i += 1) {
    hex += digest[i].toString(16).padStart(2, '0');
  }
  return `W/"${hex}"`;
}

function stripWeakPrefix(etag: string): string {
  const trimmed = etag.trim();
  return trimmed.startsWith('W/') ? trimmed.slice(2) : trimmed;
}

/** RFC 9110 §13.1.2 weak entity-tag comparison for If-None-Match. */
export function etagMatches(ifNoneMatch: string | null, etag: string | null): boolean {
  if (!ifNoneMatch || !etag) return false;
  const header = ifNoneMatch.trim();
  if (!header) return false;
  if (header === '*') return true;
  const target = stripWeakPrefix(etag);
  if (!target.startsWith('"') || !target.endsWith('"')) return false;
  const tokens = header.match(ETAG_TOKEN_REGEX);
  if (!tokens) return false;
  return tokens.some((token) => stripWeakPrefix(token) === target);
}

/** RFC 9110 §15.4.5 304 Not Modified carrying validation and cache headers without body or payload headers. */
export function notModifiedResponse(sourceHeaders: Headers | HeadersInit, etagOverride?: string): Response {
  const source = sourceHeaders instanceof Headers ? sourceHeaders : new Headers(sourceHeaders);
  const headers = new Headers();
  for (const name of NOT_MODIFIED_HEADERS) {
    const value = source.get(name);
    if (value != null) headers.set(name, value);
  }
  if (etagOverride) headers.set('etag', etagOverride);
  return new Response(null, { status: 304, headers });
}

export function edgeCache(): Cache | null {
  return (globalThis as { caches?: { default?: Cache } }).caches?.default ?? null;
}

/** Extracts an HTTP ETag from an R2 object (httpEtag, quoted etag, or null). */
export function r2ObjectEtag(object: { httpEtag?: string; etag?: string }): string | null {
  if (typeof object.httpEtag === 'string' && object.httpEtag.trim().length > 0) {
    return object.httpEtag.trim();
  }
  if (typeof object.etag === 'string' && object.etag.trim().length > 0) {
    const raw = object.etag.trim();
    return raw.startsWith('"') || raw.startsWith('W/"') ? raw : `"${raw}"`;
  }
  return null;
}

/** Extracts byte length from an R2 object (object.size or Uint8Array body length). */
export function r2ObjectSize(object: { size?: number; body?: unknown }): number | null {
  if (typeof object.size === 'number' && Number.isFinite(object.size) && object.size >= 0) {
    return object.size;
  }
  if (object.body instanceof Uint8Array) {
    return object.body.byteLength;
  }
  if (object.body instanceof ArrayBuffer) {
    return object.body.byteLength;
  }
  return null;
}

/** Sniffs image MIME type from magic bytes (JPEG, PNG, GIF, WebP), or returns null. */
export function sniffImageContentType(bytes: Uint8Array): string | null {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8
    && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47
    && bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a) {
    return 'image/png';
  }
  if (bytes.length >= 6) {
    const header = String.fromCharCode(...bytes.subarray(0, 6));
    if (header === 'GIF87a' || header === 'GIF89a') return 'image/gif';
  }
  if (bytes.length >= 12) {
    const riff = String.fromCharCode(...bytes.subarray(0, 4));
    const webp = String.fromCharCode(...bytes.subarray(8, 12));
    if (riff === 'RIFF' && webp === 'WEBP') return 'image/webp';
  }
  return null;
}

export type ParsedRangeSyntax =
  | { kind: 'none' }
  | { kind: 'invalid' }
  | { kind: 'bounds'; start: number; end: number | null }
  | { kind: 'suffix'; length: number };

export type ResolvedByteRange =
  | { kind: 'none' }
  | { kind: 'unsatisfiable'; totalSize: number }
  | { kind: 'partial'; start: number; end: number; length: number; totalSize: number };

/** Parses a single RFC 9110 §14.1.2 `Range: bytes=...` header without needing total size yet. */
export function parseRangeHeaderSyntax(header: string | null): ParsedRangeSyntax {
  if (!header) return { kind: 'none' };
  const trimmed = header.trim();
  if (!trimmed) return { kind: 'none' };
  const eq = trimmed.indexOf('=');
  if (eq === -1) return { kind: 'invalid' };
  const unit = trimmed.slice(0, eq).trim().toLowerCase();
  if (unit !== 'bytes') return { kind: 'none' };
  const spec = trimmed.slice(eq + 1).trim();
  if (!spec) return { kind: 'invalid' };
  // Multi-range requests are served as a full 200 per RFC 9110 §14.2 instead of multipart/byteranges.
  if (spec.includes(',')) return { kind: 'none' };
  const suffixMatch = /^-(\d+)$/.exec(spec);
  if (suffixMatch) {
    const length = Number.parseInt(suffixMatch[1], 10);
    if (!Number.isSafeInteger(length) || length <= 0) return { kind: 'invalid' };
    return { kind: 'suffix', length };
  }
  const boundsMatch = /^(\d+)-(\d*)$/.exec(spec);
  if (boundsMatch) {
    const start = Number.parseInt(boundsMatch[1], 10);
    const end = boundsMatch[2] === '' ? null : Number.parseInt(boundsMatch[2], 10);
    if (!Number.isSafeInteger(start) || start < 0) return { kind: 'invalid' };
    if (end !== null && (!Number.isSafeInteger(end) || end < start)) return { kind: 'invalid' };
    return { kind: 'bounds', start, end };
  }
  return { kind: 'invalid' };
}

/** Converts parsed byte-range syntax into an R2 `get(..., { range })` option. */
export function r2RangeOption(syntax: ParsedRangeSyntax): R2Range | undefined {
  if (syntax.kind === 'bounds') {
    return syntax.end === null
      ? { offset: syntax.start }
      : { offset: syntax.start, length: syntax.end - syntax.start + 1 };
  }
  if (syntax.kind === 'suffix') {
    return { suffix: syntax.length };
  }
  return undefined;
}

/** RFC 9110 §13.1.5: `If-Range` needs a strong ETag match. A weak ETag or a date cannot be validated here. */
function ifRangeMatches(ifRange: string, etag: string | null | undefined): boolean {
  const value = ifRange.trim();
  return value.startsWith('"') && value === etag;
}

/** Resolves an RFC 9110 byte range against `totalSize`, honoring `If-Range` ETag checks. */
export function resolveByteRange(
  header: string | null,
  totalSize: number,
  ifRange?: string | null,
  etag?: string | null,
): ResolvedByteRange {
  if (ifRange && !ifRangeMatches(ifRange, etag)) return { kind: 'none' };
  const syntax = parseRangeHeaderSyntax(header);
  if (syntax.kind === 'none') return { kind: 'none' };
  if (syntax.kind === 'invalid' || !Number.isSafeInteger(totalSize) || totalSize <= 0) {
    return { kind: 'unsatisfiable', totalSize: Math.max(0, totalSize) };
  }
  if (syntax.kind === 'suffix') {
    const length = Math.min(syntax.length, totalSize);
    const start = totalSize - length;
    return { kind: 'partial', start, end: totalSize - 1, length, totalSize };
  }
  if (syntax.start >= totalSize) {
    return { kind: 'unsatisfiable', totalSize };
  }
  const end = syntax.end === null ? totalSize - 1 : Math.min(syntax.end, totalSize - 1);
  return { kind: 'partial', start: syntax.start, end, length: end - syntax.start + 1, totalSize };
}

/** RFC 9110 §15.5.17 416 Range Not Satisfiable. */
export function rangeNotSatisfiableResponse(totalSize: number | null, sourceHeaders?: Headers | HeadersInit): Response {
  const headers = new Headers();
  if (sourceHeaders) {
    const source = sourceHeaders instanceof Headers ? sourceHeaders : new Headers(sourceHeaders);
    for (const name of ['etag', 'cache-control', 'vary', 'x-content-type-options'] as const) {
      const value = source.get(name);
      if (value != null) headers.set(name, value);
    }
  }
  headers.set('accept-ranges', 'bytes');
  headers.set('content-range', `bytes */${totalSize != null && totalSize >= 0 ? totalSize : '*'}`);
  return new Response(null, { status: 416, headers });
}

/**
 * The answer for a range that R2 or the parser refused: 304 when `If-None-Match` matches, null when `If-Range` does not
 * match or the object has the range (R2 failed for another reason), otherwise 416. After null the caller sends the full
 * image.
 */
export function rejectedRangeResponse(request: Request, totalSize: number | null, headers: Headers): Response | null {
  const etag = headers.get('etag');
  if (etagMatches(request.headers.get('if-none-match'), etag)) return notModifiedResponse(headers);
  const ifRange = request.headers.get('if-range');
  if (ifRange && !ifRangeMatches(ifRange, etag)) return null;
  if (totalSize != null && resolveByteRange(request.headers.get('range'), totalSize).kind !== 'unsatisfiable') return null;
  return rangeNotSatisfiableResponse(totalSize, headers);
}

/** Applies RFC 9110 Range handling to an in-memory Uint8Array payload, emitting 200, 206, or 416. */
export function applyByteRangeToBytes(
  bytes: Uint8Array,
  request: Request,
  sourceHeaders: Headers | HeadersInit,
  method = request.method,
): Response {
  const headers = new Headers(sourceHeaders);
  headers.set('accept-ranges', 'bytes');
  if (method !== 'GET') {
    headers.set('content-length', `${bytes.byteLength}`);
    return new Response(null, { status: 200, headers });
  }
  const resolved = resolveByteRange(
    request.headers.get('range'),
    bytes.byteLength,
    request.headers.get('if-range'),
    headers.get('etag'),
  );
  if (resolved.kind === 'none') {
    headers.set('content-length', `${bytes.byteLength}`);
    return new Response(bytes, { status: 200, headers });
  }
  if (resolved.kind === 'unsatisfiable') {
    return rangeNotSatisfiableResponse(resolved.totalSize, headers);
  }
  headers.set('content-range', `bytes ${resolved.start}-${resolved.end}/${resolved.totalSize}`);
  headers.set('content-length', `${resolved.length}`);
  return new Response(bytes.subarray(resolved.start, resolved.end + 1), { status: 206, headers });
}

/** Applies RFC 9110 Range handling to an existing 200 Response (e.g. edge-cache hit). */
export async function applyByteRangeToResponse(
  response: Response,
  request: Request,
  method = request.method,
): Promise<Response> {
  if (response.status !== 200) return response;
  const headers = new Headers(response.headers);
  headers.set('accept-ranges', 'bytes');
  if (method === 'HEAD') {
    await response.body?.cancel().catch(() => undefined);
    return new Response(null, { status: 200, headers });
  }
  if (!request.headers.has('range')) {
    return new Response(response.body, { status: 200, headers });
  }
  const bytes = new Uint8Array(await response.arrayBuffer());
  return applyByteRangeToBytes(bytes, request, headers, method);
}
