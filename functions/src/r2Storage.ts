import {createHash, createHmac} from "node:crypto";
import {defineSecret} from "firebase-functions/params";

type BucketKind = "private" | "preview";
type Config = {accountId: string; accessKeyId: string; secretAccessKey: string; privateBucket: string; previewBucket: string};
const sha256 = (value: string | Buffer) => createHash("sha256").update(value).digest("hex");
const hmac = (key: string | Buffer, value: string) => createHmac("sha256", key).update(value).digest();
export const r2Secrets = [defineSecret("R2_ACCESS_KEY_ID"), defineSecret("R2_SECRET_ACCESS_KEY")];
export type R2EnvName = "R2_ACCOUNT_ID" | "R2_ACCESS_KEY_ID" | "R2_SECRET_ACCESS_KEY" | "R2_PRIVATE_BUCKET" |
  "R2_PREVIEW_BUCKET" | "R2_PREVIEW_BASE_URL";
/**
 * Reads one R2 setting with surrounding whitespace removed (secret stores can keep a trailing newline).
 * Returns undefined when unset or "". Throws, naming only the variable, when it is blank or has inner whitespace or
 * control characters, because such a value cannot be a valid key, bucket, or URL.
 */
export function r2Env(name: R2EnvName): string | undefined {
  const raw = process.env[name];
  if (!raw) return undefined;
  const value = raw.trim();
  if (!value) throw new Error(`R2 storage configuration is invalid: ${name} is empty`);
  if (/[\s\p{Cc}]/u.test(value)) {
    throw new Error(`R2 storage configuration is invalid: ${name} contains whitespace or control characters`);
  }
  return value;
}
function config(): Config {
  const values = (["R2_ACCOUNT_ID", "R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY", "R2_PRIVATE_BUCKET",
    "R2_PREVIEW_BUCKET"] as const).map(r2Env);
  const previewBase = r2Env("R2_PREVIEW_BASE_URL");
  if (![...values, previewBase].some((value) => !!value)) throw new Error("R2 storage is not configured");
  if (values.some((value) => !value)) throw new Error("R2 storage configuration is incomplete");
  if (!/^[a-f0-9]{32}$/i.test(values[0]!) || values[3] === values[4] || !previewBase) {
    throw new Error("R2 storage configuration is invalid");
  }
  if (![values[3], values[4]].every((value) => /^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/.test(value!))) {
    throw new Error("R2 bucket configuration is invalid");
  }
  try {
    const preview = new URL(previewBase);
    if (preview.protocol !== "https:" || preview.username || preview.password || preview.port || preview.search || preview.hash) {
      throw new Error("Invalid preview endpoint");
    }
  } catch {
    throw new Error("R2 preview endpoint is invalid");
  }
  return {accountId: values[0]!, accessKeyId: values[1]!, secretAccessKey: values[2]!,
    privateBucket: values[3]!, previewBucket: values[4]!};
}
function bucketName(cfg: Config, kind: BucketKind) {
  return kind === "private" ? cfg.privateBucket : cfg.previewBucket;
}
function pathEncode(value: string) {
  return encodeURIComponent(value).replace(/[!'()*]/g, (char) => `%${char.charCodeAt(0).toString(16).toUpperCase()}`);
}

// The largest object Prism stores: a 20 MB live wall video (LIVE_VIDEO_LIMITS in liveVideo.ts). Images stay under 15 MB.
const MAX_OBJECT_BYTES = 20 * 1024 * 1024;
const MAX_PRESIGN_PUT_EXPIRES_S = 900;
const VALID_CONTENT_TYPE = /^[a-z0-9!#$&^_.+-]+\/[a-z0-9!#$&^_.+-]+$/i;

/** A conditional CopyObject failed because the source object changed after the caller read its ETag. */
export class R2SourceChangedError extends Error {}

export type PresignPutInput = {
  kind?: BucketKind;
  object: string;
  expiresAt: Date;
  contentLength: number;
  contentType: string;
  sha256: string;
};

/** Minimal AWS SigV4 S3 client for Cloudflare R2. All request bodies are bounded image and video assets. */
export class R2Storage {
  private readonly cfg = config();
  private readonly endpoint: string;
  constructor(private readonly request: typeof fetch = fetch, private readonly now: () => Date = () => new Date()) {
    this.endpoint = `https://${this.cfg.accountId}.r2.cloudflarestorage.com`;
  }
  private async signed(kind: BucketKind, method: string, object: string, body?: Buffer,
    headers: Record<string, string> = {}): Promise<Response> {
    const date = this.now().toISOString().replace(/[:-]|\.\d{3}/g, "");
    const day = date.slice(0, 8);
    const bucket = bucketName(this.cfg, kind);
    const canonicalUri = `/${pathEncode(bucket)}/${object.split("/").map(pathEncode).join("/")}`;
    const host = `${this.cfg.accountId}.r2.cloudflarestorage.com`;
    const payloadHash = body ? sha256(body) : sha256("");
    const normalized: Record<string, string> = {...headers, host, "x-amz-content-sha256": payloadHash, "x-amz-date": date};
    const names = Object.keys(normalized).map((key) => key.toLowerCase()).sort();
    const canonicalHeaders = names.map((name) => `${name}:${normalized[Object.keys(normalized).find((key) => key.toLowerCase() === name)!].trim()}\n`).join("");
    const signedHeaders = names.join(";");
    const canonicalRequest = [method, canonicalUri, "", canonicalHeaders, signedHeaders, payloadHash].join("\n");
    const scope = `${day}/auto/s3/aws4_request`;
    const stringToSign = `AWS4-HMAC-SHA256\n${date}\n${scope}\n${sha256(canonicalRequest)}`;
    const kDate = hmac(`AWS4${this.cfg.secretAccessKey}`, day);
    const kRegion = hmac(kDate, "auto");
    const kService = hmac(kRegion, "s3");
    const signature = createHmac("sha256", hmac(kService, "aws4_request")).update(stringToSign).digest("hex");
    const authorization = `AWS4-HMAC-SHA256 Credential=${this.cfg.accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`;
    const url = `${this.endpoint}${canonicalUri}`;
    return this.request(url, {method, headers: {...headers, "x-amz-content-sha256": payloadHash,
      "x-amz-date": date, "Authorization": authorization}, signal: AbortSignal.timeout(15000),
    ...(body ? {body: new Uint8Array(body)} : {})});
  }
  async put(kind: BucketKind, object: string, bytes: Buffer, metadata: Record<string, string>, contentType: string) {
    const headers = {"content-type": contentType, "cache-control": kind === "preview" ? "public, max-age=31536000, immutable" :
      "private, no-store", "if-none-match": "*", ...Object.fromEntries(
      Object.entries(metadata).map(([key, value]) => [`x-amz-meta-${key.toLowerCase()}`, value]))};
    const response = await this.signed(kind, "PUT", object, bytes, headers);
    if (!response.ok && response.status !== 412 && response.status !== 409) {
      throw new Error(`R2 PUT failed (${response.status})`);
    }
    return response.status === 200 || response.status === 201;
  }
  async copyObject(
    sourceKind: BucketKind,
    sourceObject: string,
    destKind: BucketKind,
    destObject: string,
    metadata: Record<string, string>,
    contentType: string,
    sourceIfMatch?: string,
  ): Promise<boolean> {
    const sourceBucket = bucketName(this.cfg, sourceKind);
    const copySource = `/${pathEncode(sourceBucket)}/${sourceObject.split("/").map(pathEncode).join("/")}`;
    const headers = {
      "content-type": contentType,
      "cache-control": destKind === "preview" ? "public, max-age=31536000, immutable" : "private, no-store",
      "if-none-match": "*",
      "x-amz-copy-source": copySource,
      "x-amz-metadata-directive": "REPLACE",
      ...(sourceIfMatch ? {"x-amz-copy-source-if-match": sourceIfMatch} : {}),
      ...Object.fromEntries(Object.entries(metadata).map(([key, value]) => [`x-amz-meta-${key.toLowerCase()}`, value])),
    };
    const response = await this.signed(destKind, "PUT", destObject, undefined, headers);
    if (response.status === 412 && sourceIfMatch) {
      // 412 means either the destination already exists (if-none-match) or the source ETag changed.
      // Only an existing destination is an idempotent success; otherwise the source was replaced.
      if (!(await this.head(destKind, destObject))) throw new R2SourceChangedError("R2 copy source changed");
      return false;
    }
    if (!response.ok && response.status !== 412 && response.status !== 409) {
      throw new Error(`R2 COPY failed (${response.status})`);
    }
    return response.status === 200 || response.status === 201;
  }
  async head(kind: BucketKind, object: string) {
    const response = await this.signed(kind, "HEAD", object);
    if (response.status === 404) return null;
    if (!response.ok) throw new Error(`R2 HEAD failed (${response.status})`);
    return {size: Number(response.headers.get("content-length")), contentType: response.headers.get("content-type") ?? "",
      sha256: response.headers.get("x-amz-meta-sha256") ?? "", uid: response.headers.get("x-amz-meta-uid") ?? "",
      objectId: response.headers.get("x-amz-meta-objectid") ?? "", repo: Buffer.from(response.headers.get("x-amz-meta-repo64") ?? "", "base64url").toString(),
      path: Buffer.from(response.headers.get("x-amz-meta-path64") ?? "", "base64url").toString(),
      gitSha: response.headers.get("x-amz-meta-gitsha") ?? "", uploadId: response.headers.get("x-amz-meta-uploadid") ?? "",
      etag: response.headers.get("etag") ?? ""};
  }
  private async readBody(response: Response): Promise<Buffer> {
    const declaredSize = Number(response.headers.get("content-length"));
    if (!Number.isSafeInteger(declaredSize) || declaredSize < 1 || declaredSize > MAX_OBJECT_BYTES) {
      throw new Error("R2 object size is invalid");
    }
    const reader = response.body?.getReader();
    if (!reader) throw new Error("R2 object body is missing");
    const chunks: Uint8Array[] = [];
    let size = 0;
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_OBJECT_BYTES) {
        await reader.cancel();
        throw new Error("R2 object is too large");
      }
      chunks.push(value);
    }
    return Buffer.concat(chunks);
  }
  async get(kind: BucketKind, object: string) {
    const response = await this.signed(kind, "GET", object);
    if (!response.ok) throw new Error(`R2 GET failed (${response.status})`);
    return this.readBody(response);
  }
  async getWithMeta(kind: BucketKind, object: string): Promise<{bytes: Buffer; sha256: string; contentType: string} | null> {
    const response = await this.signed(kind, "GET", object);
    if (response.status === 404) return null;
    if (!response.ok) throw new Error(`R2 GET failed (${response.status})`);
    const bytes = await this.readBody(response);
    return {
      bytes,
      sha256: response.headers.get("x-amz-meta-sha256") ?? "",
      contentType: response.headers.get("content-type") ?? "",
    };
  }
  async getRange(kind: BucketKind, object: string, start: number, endInclusive: number): Promise<Buffer> {
    if (!Number.isSafeInteger(start) || !Number.isSafeInteger(endInclusive) || start < 0 || endInclusive < start) {
      throw new Error("R2 range is invalid");
    }
    const maxBytes = endInclusive - start + 1;
    if (maxBytes > MAX_OBJECT_BYTES) throw new Error("R2 range is too large");
    const response = await this.signed(kind, "GET", object, undefined, {range: `bytes=${start}-${endInclusive}`});
    if (response.status !== 206 && response.status !== 200) {
      throw new Error(`R2 range GET failed (${response.status})`);
    }
    const reader = response.body?.getReader();
    if (!reader) throw new Error("R2 object body is missing");
    const chunks: Uint8Array[] = [];
    let size = 0;
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxBytes) {
        await reader.cancel();
        throw new Error("R2 range response exceeded limit");
      }
      chunks.push(value);
    }
    return Buffer.concat(chunks);
  }
  async streamHashes(kind: BucketKind, object: string, expectedSize: number):
    Promise<{size: number; sha256: string; gitSha: string}> {
    if (!Number.isSafeInteger(expectedSize) || expectedSize < 1 || expectedSize > MAX_OBJECT_BYTES) {
      throw new Error("R2 expected size is invalid");
    }
    const response = await this.signed(kind, "GET", object);
    if (!response.ok) throw new Error(`R2 GET failed (${response.status})`);
    const declaredSize = Number(response.headers.get("content-length"));
    if (!Number.isSafeInteger(declaredSize) || declaredSize !== expectedSize) {
      await response.body?.cancel();
      throw new Error("R2 object size is invalid");
    }
    const reader = response.body?.getReader();
    if (!reader) throw new Error("R2 object body is missing");
    const sha256Hash = createHash("sha256");
    const gitShaHash = createHash("sha1").update(`blob ${expectedSize}\0`);
    let size = 0;
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > expectedSize || size > MAX_OBJECT_BYTES) {
        await reader.cancel();
        throw new Error("R2 object is too large");
      }
      sha256Hash.update(value);
      gitShaHash.update(value);
    }
    if (size !== expectedSize) throw new Error("R2 object size mismatch");
    return {size, sha256: sha256Hash.digest("hex"), gitSha: gitShaHash.digest("hex")};
  }
  async delete(kind: BucketKind, object: string) {
    const response = await this.signed(kind, "DELETE", object);
    if (!response.ok && response.status !== 404) throw new Error(`R2 DELETE failed (${response.status})`);
  }
  presignGet(object: string, expiresAt: Date) {
    const bucket = this.cfg.privateBucket;
    const date = this.now().toISOString().replace(/[:-]|\.\d{3}/g, "");
    const day = date.slice(0, 8);
    const scope = `${day}/auto/s3/aws4_request`;
    const host = `${this.cfg.accountId}.r2.cloudflarestorage.com`;
    const uri = `/${pathEncode(bucket)}/${object.split("/").map(pathEncode).join("/")}`;
    const params: Record<string, string> = {"X-Amz-Algorithm": "AWS4-HMAC-SHA256",
      "X-Amz-Credential": `${this.cfg.accessKeyId}/${scope}`, "X-Amz-Date": date,
      "X-Amz-Expires": String(Math.max(1, Math.floor((expiresAt.getTime() - this.now().getTime()) / 1000))),
      "X-Amz-SignedHeaders": "host"};
    const query = Object.entries(params).sort(([a], [b]) => a.localeCompare(b))
      .map(([key, value]) => `${pathEncode(key)}=${pathEncode(value)}`).join("&");
    const canonical = ["GET", uri, query, `host:${host}\n`, "host", "UNSIGNED-PAYLOAD"].join("\n");
    const stringToSign = `AWS4-HMAC-SHA256\n${date}\n${scope}\n${sha256(canonical)}`;
    const kDate = hmac(`AWS4${this.cfg.secretAccessKey}`, day);
    const kRegion = hmac(kDate, "auto");
    const kService = hmac(kRegion, "s3");
    const key = hmac(kService, "aws4_request");
    const signature = createHmac("sha256", key).update(stringToSign).digest("hex");
    return `${this.endpoint}${uri}?${query}&X-Amz-Signature=${signature}`;
  }
  presignPut(input: PresignPutInput): string {
    if (!input.object || input.object.startsWith("/") || input.object.includes("\\") ||
      input.object.split("/").some((part) => !part || part === "." || part === "..")) {
      throw new Error("R2 presigned PUT object key is invalid");
    }
    if (!Number.isSafeInteger(input.contentLength) || input.contentLength < 1 || input.contentLength > MAX_OBJECT_BYTES) {
      throw new Error("R2 presigned PUT content-length is invalid");
    }
    const contentType = input.contentType.trim().toLowerCase();
    if (!VALID_CONTENT_TYPE.test(contentType)) {
      throw new Error("R2 presigned PUT content-type is invalid");
    }
    if (!/^[a-f0-9]{64}$/.test(input.sha256)) {
      throw new Error("R2 presigned PUT sha256 is invalid");
    }
    const expiresSeconds = Math.floor((input.expiresAt.getTime() - this.now().getTime()) / 1000);
    if (!Number.isFinite(expiresSeconds) || expiresSeconds < 1 || expiresSeconds > MAX_PRESIGN_PUT_EXPIRES_S) {
      throw new Error("R2 presigned PUT expiry is invalid");
    }
    const bucket = bucketName(this.cfg, input.kind ?? "private");
    const date = this.now().toISOString().replace(/[:-]|\.\d{3}/g, "");
    const day = date.slice(0, 8);
    const scope = `${day}/auto/s3/aws4_request`;
    const host = `${this.cfg.accountId}.r2.cloudflarestorage.com`;
    const uri = `/${pathEncode(bucket)}/${input.object.split("/").map(pathEncode).join("/")}`;
    const signedHeaderMap: Record<string, string> = {
      "content-length": String(input.contentLength),
      "content-type": contentType,
      "host": host,
      "x-amz-content-sha256": input.sha256,
    };
    const signedNames = Object.keys(signedHeaderMap).sort();
    const signedHeaders = signedNames.join(";");
    const canonicalHeaders = signedNames.map((name) => `${name}:${signedHeaderMap[name]}\n`).join("");
    const params: Record<string, string> = {
      "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
      "X-Amz-Credential": `${this.cfg.accessKeyId}/${scope}`,
      "X-Amz-Date": date,
      "X-Amz-Expires": String(expiresSeconds),
      "X-Amz-SignedHeaders": signedHeaders,
    };
    const query = Object.entries(params).sort(([a], [b]) => a.localeCompare(b))
      .map(([key, value]) => `${pathEncode(key)}=${pathEncode(value)}`).join("&");
    const canonical = ["PUT", uri, query, canonicalHeaders, signedHeaders, input.sha256].join("\n");
    const stringToSign = `AWS4-HMAC-SHA256\n${date}\n${scope}\n${sha256(canonical)}`;
    const kDate = hmac(`AWS4${this.cfg.secretAccessKey}`, day);
    const kRegion = hmac(kDate, "auto");
    const kService = hmac(kRegion, "s3");
    const key = hmac(kService, "aws4_request");
    const signature = createHmac("sha256", key).update(stringToSign).digest("hex");
    return `${this.endpoint}${uri}?${query}&X-Amz-Signature=${signature}`;
  }
}

export const r2ObjectId = (identity: {uid: string; repo: string; path: string; sha: string; sourceKind?: "owned" | "studio" | "ai";
  uploadId?: string}, digest: string) =>
  sha256(`${identity.sourceKind ?? "github"}\0${identity.uid}\0${identity.repo}\0${identity.path}\0${identity.sha}\0${digest}\0${identity.uploadId ?? "imported"}`);
