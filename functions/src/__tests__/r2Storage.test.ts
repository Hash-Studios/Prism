import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import test from "node:test";
import {R2SourceChangedError, R2Storage, r2Env, r2ObjectId} from "../r2Storage";

function configure() {
  process.env.R2_ACCOUNT_ID = "a".repeat(32);
  process.env.R2_ACCESS_KEY_ID = "test-access";
  process.env.R2_SECRET_ACCESS_KEY = "test-secret";
  process.env.R2_PRIVATE_BUCKET = "private-assets";
  process.env.R2_PREVIEW_BUCKET = "public-previews";
  process.env.R2_PREVIEW_BASE_URL = "https://images.example.com";
}

test("R2 GET accepts exactly 20 MiB and rejects oversized declared or streamed bodies", async (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  const limit = 20 * 1024 * 1024;
  const valid = new R2Storage(async () => new Response(Buffer.alloc(limit), {headers: {"content-length": String(limit)}}));
  assert.equal((await valid.get("private", "large")).length, limit);
  const declared = new R2Storage(async () => new Response(null, {headers: {"content-length": String(limit + 1)}}));
  await assert.rejects(declared.get("private", "large"), /size is invalid/);
  let cancelled = false;
  const streamed = new R2Storage(async () => new Response(new ReadableStream({start(controller) {
    controller.enqueue(new Uint8Array(limit));
    controller.enqueue(new Uint8Array(1));
  }, cancel() {
    cancelled = true;
  }}), {headers: {"content-length": String(limit)}}));
  await assert.rejects(streamed.get("private", "large"), /too large/);
  assert.equal(cancelled, true);
});

test("R2 signs conditional create, HEAD, GET, and exact DELETE with SigV4", async (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  const bytes = Buffer.from("r2-image");
  const calls: {url: string; init?: RequestInit}[] = [];
  const request: typeof fetch = async (input, init) => {
    calls.push({url: String(input), init});
    const method = init?.method;
    if (method === "PUT") return new Response(null, {status: 200});
    if (method === "HEAD") {
      return new Response(null, {status: 200, headers: {"content-length": String(bytes.length),
        "content-type": "image/jpeg", "x-amz-meta-sha256": "digest", "x-amz-meta-uid": "u",
        "x-amz-meta-objectid": "object-id", "x-amz-meta-repo": "walls", "x-amz-meta-path": "a.jpg",
        "x-amz-meta-gitsha": "git-sha"}});
    }
    if (method === "GET") return new Response(bytes, {status: 200, headers: {"content-length": String(bytes.length)}});
    return new Response(null, {status: 204});
  };
  const storage = new R2Storage(request, () => new Date("2025-01-02T03:04:05.000Z"));
  await storage.put("private", "retained/abc", bytes, {sha256: "digest", uid: "u"}, "image/jpeg");
  const head = await storage.head("private", "retained/abc");
  const downloaded = await storage.get("private", "retained/abc");
  await storage.delete("private", "retained/abc");
  assert.equal(head?.objectId, "object-id");
  assert.deepEqual(downloaded, bytes);
  assert.equal(calls.length, 4);
  assert.match(calls[0].url, /\.r2\.cloudflarestorage\.com\/private-assets\/retained\/abc$/);
  assert.equal(new Headers(calls[0].init?.headers).get("if-none-match"), "*");
  for (const call of calls) assert.match(new Headers(call.init?.headers).get("authorization") ?? "", /^AWS4-HMAC-SHA256 /);
});

test("R2 presigned GET is short-lived and object IDs fence source kind and exact bytes", (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  const storage = new R2Storage(async () => new Response(null), () => new Date("2025-01-02T03:04:05.000Z"));
  const url = storage.presignGet("private-originals/abc", new Date("2025-01-02T03:06:05.000Z"));
  assert.match(url, /X-Amz-Expires=120/);
  assert.match(url, /X-Amz-Signature=[a-f0-9]{64}/);
  assert.equal(url, "https://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.r2.cloudflarestorage.com/private-assets/private-originals/abc?" +
    "X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=test-access%2F20250102%2Fauto%2Fs3%2Faws4_request&" +
    "X-Amz-Date=20250102T030405Z&X-Amz-Expires=120&X-Amz-SignedHeaders=host&" +
    "X-Amz-Signature=9f50131a199b46d6588a53da9d5ce622d02ad84a53a4e428d044e8100d68cc71");
  const identity = {uid: "u", repo: "walls", path: "a.jpg", sha: "a".repeat(40)};
  const digest = "b".repeat(64);
  assert.notEqual(r2ObjectId(identity, digest), r2ObjectId({...identity, sourceKind: "owned"}, digest));
  assert.notEqual(r2ObjectId(identity, digest), r2ObjectId(identity, "c".repeat(64)));
  assert.notEqual(r2ObjectId(identity, digest), r2ObjectId({...identity, uploadId: "next-upload"}, digest));
});

test("partial R2 config fails closed", (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  delete process.env.R2_ACCOUNT_ID;
  process.env.R2_ACCESS_KEY_ID = "partial";
  assert.throws(() => new R2Storage(), /incomplete/);
});

test("r2Env normalizes and rejects unsafe values for every R2 setting", (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  process.env = {...process.env};
  const names = ["R2_ACCOUNT_ID", "R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY", "R2_PRIVATE_BUCKET",
    "R2_PREVIEW_BUCKET", "R2_PREVIEW_BASE_URL"] as const;

  for (const name of names) {
    delete process.env[name];
    assert.equal(r2Env(name), undefined, `${name} should be undefined when unset`);
    process.env[name] = "";
    assert.equal(r2Env(name), undefined, `${name} should be undefined when explicitly empty`);

    process.env[name] = " \tsetting-value\n ";
    assert.equal(r2Env(name), "setting-value", `${name} should trim surrounding whitespace`);

    process.env[name] = " \t\n ";
    assert.throws(() => r2Env(name), {
      message: `R2 storage configuration is invalid: ${name} is empty`,
    });

    for (const value of ["setting value", "setting\0value", "setting\u007fvalue"]) {
      process.env[name] = value;
      assert.throws(() => r2Env(name), {
        message: `R2 storage configuration is invalid: ${name} contains whitespace or control characters`,
      });
    }
  }
});

test("R2 trims a trailing newline from secret-store values before signing", async (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  for (const key of ["R2_ACCOUNT_ID", "R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY", "R2_PRIVATE_BUCKET",
    "R2_PREVIEW_BUCKET", "R2_PREVIEW_BASE_URL"]) process.env[key] = `${process.env[key]}\n`;
  const headers: Headers[] = [];
  // new Headers() throws "invalid header value" for a newline, like fetch does in the migration script.
  const storage = new R2Storage(async (_input, init) => {
    headers.push(new Headers(init?.headers));
    return new Response(null, {status: 404});
  }, () => new Date("2025-01-02T03:04:05.000Z"));
  assert.equal(await storage.head("private", "retained/abc"), null);
  assert.match(headers[0].get("authorization") ?? "", /^AWS4-HMAC-SHA256 Credential=test-access\/20250102\/auto\/s3\/aws4_request, /);
  assert.match(storage.presignGet("private-originals/abc", new Date("2025-01-02T03:06:05.000Z")),
    /^https:\/\/a{32}\.r2\.cloudflarestorage\.com\/private-assets\/.*X-Amz-Signature=9f50131a199b46d6588a53da9d5ce622d02ad84a53a4e428d044e8100d68cc71$/);
});

test("blank or inner-whitespace R2 values fail closed without echoing the value", (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  process.env.R2_SECRET_ACCESS_KEY = " \n";
  assert.throws(() => new R2Storage(), /R2_SECRET_ACCESS_KEY is empty/);
  configure();
  process.env.R2_ACCESS_KEY_ID = "test-\naccess";
  assert.throws(() => new R2Storage(), (error: Error) =>
    /R2_ACCESS_KEY_ID contains whitespace or control characters/.test(error.message) && !error.message.includes("test-"));
  configure();
  process.env.R2_PRIVATE_BUCKET = "private\tassets";
  assert.throws(() => new R2Storage(), /R2_PRIVATE_BUCKET contains whitespace/);
});

test("R2 presignPut binds content-length, content-type, host, and x-amz-content-sha256 with SigV4", (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  const storage = new R2Storage(async () => new Response(null), () => new Date("2025-01-02T03:04:05.000Z"));
  const digest = createHash("sha256").update("hello-r2").digest("hex");
  const url = storage.presignPut({
    object: "staging-uploads/up-1",
    expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 8,
    contentType: "image/webp",
    sha256: digest,
  });
  const parsed = new URL(url);
  assert.equal(parsed.pathname, "/private-assets/staging-uploads/up-1");
  assert.equal(parsed.searchParams.get("X-Amz-Algorithm"), "AWS4-HMAC-SHA256");
  assert.equal(parsed.searchParams.get("X-Amz-Expires"), "300");
  assert.equal(parsed.searchParams.get("X-Amz-SignedHeaders"), "content-length;content-type;host;x-amz-content-sha256");
  assert.match(parsed.searchParams.get("X-Amz-Signature") ?? "", /^[a-f0-9]{64}$/);

  // Changing any bound header changes the signature.
  const diffLength = storage.presignPut({
    object: "staging-uploads/up-1",
    expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 9,
    contentType: "image/webp",
    sha256: digest,
  });
  const diffType = storage.presignPut({
    object: "staging-uploads/up-1",
    expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 8,
    contentType: "image/jpeg",
    sha256: digest,
  });
  const diffHash = storage.presignPut({
    object: "staging-uploads/up-1",
    expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 8,
    contentType: "image/webp",
    sha256: "f".repeat(64),
  });
  assert.notEqual(new URL(diffLength).searchParams.get("X-Amz-Signature"), parsed.searchParams.get("X-Amz-Signature"));
  assert.notEqual(new URL(diffType).searchParams.get("X-Amz-Signature"), parsed.searchParams.get("X-Amz-Signature"));
  assert.notEqual(new URL(diffHash).searchParams.get("X-Amz-Signature"), parsed.searchParams.get("X-Amz-Signature"));

  // Invalid inputs fail closed.
  assert.throws(() => storage.presignPut({
    object: "../escape", expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 8, contentType: "image/webp", sha256: digest,
  }), /object key is invalid/);
  assert.throws(() => storage.presignPut({
    object: "staging-uploads/up-1", expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 20 * 1024 * 1024 + 1, contentType: "image/webp", sha256: digest,
  }), /content-length is invalid/);
  assert.throws(() => storage.presignPut({
    object: "staging-uploads/up-1", expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 8, contentType: "image/webp; charset=utf-8", sha256: digest,
  }), /content-type is invalid/);
  assert.throws(() => storage.presignPut({
    object: "staging-uploads/up-1", expiresAt: new Date("2025-01-02T03:09:05.000Z"),
    contentLength: 8, contentType: "image/webp", sha256: "not-hex",
  }), /sha256 is invalid/);
  assert.throws(() => storage.presignPut({
    object: "staging-uploads/up-1", expiresAt: new Date("2025-01-02T04:04:05.000Z"),
    contentLength: 8, contentType: "image/webp", sha256: digest,
  }), /expiry is invalid/);
});

test("R2 getRange, streamHashes, and copyObject enforce bounds and SigV4 headers", async (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  const payload = Buffer.from("0123456789abcdef-streaming-payload");
  const calls: {method?: string; url: string; headers: Headers}[] = [];
  const storage = new R2Storage(async (input, init) => {
    const headers = new Headers(init?.headers);
    calls.push({method: init?.method, url: String(input), headers});
    if (init?.method === "PUT" && headers.get("x-amz-copy-source")) {
      return new Response(null, {status: 200});
    }
    if (init?.method === "GET" && headers.get("range")) {
      return new Response(payload.subarray(0, 8), {status: 206, headers: {"content-length": "8"}});
    }
    if (init?.method === "GET") {
      return new Response(new ReadableStream({
        start(controller) {
          controller.enqueue(payload.subarray(0, 10));
          controller.enqueue(payload.subarray(10));
          controller.close();
        },
      }), {status: 200, headers: {"content-length": String(payload.length)}});
    }
    return new Response(null, {status: 404});
  }, () => new Date("2025-01-02T03:04:05.000Z"));

  const slice = await storage.getRange("private", "staging-uploads/a", 0, 7);
  assert.deepEqual(slice, payload.subarray(0, 8));
  assert.equal(calls[0].headers.get("range"), "bytes=0-7");

  const hashes = await storage.streamHashes("private", "staging-uploads/a", payload.length);
  assert.equal(hashes.size, payload.length);
  assert.equal(hashes.sha256, createHash("sha256").update(payload).digest("hex"));
  assert.equal(hashes.gitSha, createHash("sha1").update(`blob ${payload.length}\0`).update(payload).digest("hex"));

  const copied = await storage.copyObject(
    "private", "staging-uploads/a", "preview", "previews/abc.img", {sha256: hashes.sha256}, "image/webp",
  );
  assert.equal(copied, true);
  assert.equal(calls[2].headers.get("x-amz-copy-source"), "/private-assets/staging-uploads/a");
  assert.equal(calls[2].headers.get("x-amz-metadata-directive"), "REPLACE");
  assert.equal(calls[2].headers.get("if-none-match"), "*");
  assert.equal(calls[2].headers.get("cache-control"), "public, max-age=31536000, immutable");
  assert.equal(calls[2].headers.get("x-amz-meta-sha256"), hashes.sha256);
});

test("R2 copyObject sends x-amz-copy-source-if-match and rejects a changed source on 412", async (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  let destinationExists = false;
  const calls: {method?: string; url: string; headers: Headers}[] = [];
  const storage = new R2Storage(async (input, init) => {
    const headers = new Headers(init?.headers);
    calls.push({method: init?.method, url: String(input), headers});
    if (init?.method === "PUT") return new Response(null, {status: 412});
    if (init?.method === "HEAD") {
      return destinationExists ? new Response(null, {status: 200, headers: {"content-length": "4"}}) :
        new Response(null, {status: 404});
    }
    return new Response(null, {status: 404});
  }, () => new Date("2025-01-02T03:04:05.000Z"));

  await assert.rejects(
    storage.copyObject("private", "staging-uploads/a", "private", "private-originals/b", {}, "image/jpeg", "\"etag-1\""),
    R2SourceChangedError,
  );
  assert.equal(calls[0].headers.get("x-amz-copy-source-if-match"), "\"etag-1\"");
  assert.match(calls[0].headers.get("authorization") ?? "", /x-amz-copy-source-if-match/);

  // 412 because the destination already exists is the idempotent no-op it was before.
  destinationExists = true;
  assert.equal(
    await storage.copyObject("private", "staging-uploads/a", "private", "private-originals/b", {}, "image/jpeg", "\"etag-1\""),
    false,
  );
  // Without a source condition, 412 keeps meaning "destination exists".
  destinationExists = false;
  assert.equal(await storage.copyObject("private", "staging-uploads/a", "private", "private-originals/b", {}, "image/jpeg"), false);
  assert.equal(calls.at(-1)?.headers.get("x-amz-copy-source-if-match"), null);
});

test("R2 head returns the object ETag", async (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  const storage = new R2Storage(async () => new Response(null, {status: 200,
    headers: {"content-length": "4", "etag": "\"abc\""}}), () => new Date("2025-01-02T03:04:05.000Z"));
  assert.equal((await storage.head("private", "staging-uploads/a"))?.etag, "\"abc\"");
});

test("R2 getWithMeta returns body and metadata in one GET, null on 404, and rejects server errors", async (t) => {
  const previous = {...process.env};
  t.after(() => {
    process.env = previous;
  });
  configure();
  const bytes = Buffer.from("cached-preview-bytes");
  const methods: string[] = [];
  const storage = new R2Storage(async (input, init) => {
    methods.push(init?.method ?? "GET");
    const url = String(input);
    if (url.endsWith("/hit")) {
      return new Response(bytes, {status: 200, headers: {
        "content-length": String(bytes.length),
        "content-type": "image/webp",
        "x-amz-meta-sha256": "abc123",
      }});
    }
    if (url.endsWith("/miss")) return new Response(null, {status: 404});
    return new Response(null, {status: 500});
  }, () => new Date("2025-01-02T03:04:05.000Z"));
  const hit = await storage.getWithMeta("private", "hit");
  assert.deepEqual(hit, {bytes, sha256: "abc123", contentType: "image/webp"});
  assert.equal(await storage.getWithMeta("private", "miss"), null);
  await assert.rejects(storage.getWithMeta("private", "err"), /R2 GET failed \(500\)/);
  assert.deepEqual(methods, ["GET", "GET", "GET"]);
});
