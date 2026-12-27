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
