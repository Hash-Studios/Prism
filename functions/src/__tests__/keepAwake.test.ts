import assert from "node:assert/strict";
import {once} from "node:events";
import {createServer} from "node:http";
import type {AddressInfo} from "node:net";
import {afterEach, mock, test} from "node:test";
import {logger} from "firebase-functions";
import {onCall} from "firebase-functions/v2/https";
import {US_REGION} from "../common";
import * as functions from "../index";
import {AWAKE_CALLABLES, keepCallablesAwake, resolveProjectId, wakeCallables} from "../keepAwake";

interface CallableExport {
  (req: never, res: never): unknown;
  __endpoint?: {
    callableTrigger?: object;
    region?: string[];
    cpu?: unknown;
    concurrency?: unknown;
  };
}

const exportedFunctions = functions as unknown as Record<string, CallableExport>;

afterEach(() => mock.restoreAll());

test("every name is a unique deployed callable in the region the app calls with concurrency above 1", () => {
  assert.equal(new Set(AWAKE_CALLABLES).size, AWAKE_CALLABLES.length);
  for (const name of AWAKE_CALLABLES) {
    const endpoint = exportedFunctions[name]?.__endpoint;
    assert.ok(endpoint?.callableTrigger, `${name} is not a callable`);
    assert.ok(endpoint.region?.includes(US_REGION), `${name} is not in ${US_REGION}`);
    assert.notEqual(endpoint.cpu, "gcf_gen1", `${name} uses fractional gcf_gen1 CPU`);
    assert.ok(!(typeof endpoint.cpu === "number" && endpoint.cpu < 1), `${name} uses fractional CPU`);
    assert.ok(!(typeof endpoint.concurrency === "number" && endpoint.concurrency < 2), `${name} has concurrency below 2`);
  }
});

test("one failed function does not stop the others and is reported", async () => {
  const calls: string[] = [];
  mock.method(globalThis, "fetch", async (url: string, init: RequestInit) => {
    calls.push(`${init.method} ${url}`);
    if (url.endsWith("/down")) throw new Error("offline");
    return new Response(null, {status: url.endsWith("/missing") ? 404 : 204});
  });
  assert.deepEqual(await wakeCallables("demo", ["down", "missing", "ok"]), ["down", "missing"]);
  assert.deepEqual(calls, ["down", "missing", "ok"].map((name) => `OPTIONS https://us-central1-demo.cloudfunctions.net/${name}`));
});

test("empty or invalid project id skips network requests and reports all names as failed", async () => {
  const fetchMock = mock.method(globalThis, "fetch", async () => {
    throw new Error("fetch should not be called");
  });
  assert.deepEqual(await wakeCallables("", ["a", "b"]), ["a", "b"]);
  assert.deepEqual(await wakeCallables("   ", ["a"]), ["a"]);
  assert.deepEqual(await wakeCallables("bad/id", ["a"]), ["a"]);
  assert.equal(fetchMock.mock.callCount(), 0);
});

test("resolveProjectId falls back from GCLOUD_PROJECT to GOOGLE_CLOUD_PROJECT and FIREBASE_CONFIG", () => {
  assert.equal(resolveProjectId({GCLOUD_PROJECT: "p1", GOOGLE_CLOUD_PROJECT: "p2", FIREBASE_CONFIG: "{\"projectId\":\"p3\"}"}), "p1");
  assert.equal(resolveProjectId({GCLOUD_PROJECT: " ", GOOGLE_CLOUD_PROJECT: "p2"}), "p2");
  assert.equal(resolveProjectId({GCLOUD_PROJECT: "", FIREBASE_CONFIG: "{\"projectId\":\"p3\"}"}), "p3");
  assert.equal(resolveProjectId({FIREBASE_CONFIG: "not-json"}), "");
  assert.equal(resolveProjectId({}), "");
});

test("keepCallablesAwake skips in the emulator and when project id is missing, and falls back to FIREBASE_CONFIG", async () => {
  const saved = {
    FUNCTIONS_EMULATOR: process.env.FUNCTIONS_EMULATOR,
    GCLOUD_PROJECT: process.env.GCLOUD_PROJECT,
    GOOGLE_CLOUD_PROJECT: process.env.GOOGLE_CLOUD_PROJECT,
    FIREBASE_CONFIG: process.env.FIREBASE_CONFIG,
  };
  const event = {scheduleTime: "2026-12-26T00:00:00Z"};
  try {
    const urls: string[] = [];
    const fetchMock = mock.method(globalThis, "fetch", async (url: string) => {
      urls.push(url);
      return new Response(null, {status: 204});
    });
    const warnMock = mock.method(logger, "warn", () => undefined);

    process.env.FUNCTIONS_EMULATOR = "true";
    process.env.GCLOUD_PROJECT = "prism-wallpapers";
    await keepCallablesAwake.run(event);
    assert.equal(fetchMock.mock.callCount(), 0);

    delete process.env.FUNCTIONS_EMULATOR;
    process.env.GCLOUD_PROJECT = "";
    delete process.env.GOOGLE_CLOUD_PROJECT;
    process.env.FIREBASE_CONFIG = "{}";
    await keepCallablesAwake.run(event);
    assert.equal(fetchMock.mock.callCount(), 0);
    assert.equal(warnMock.mock.callCount(), 1);

    process.env.FIREBASE_CONFIG = JSON.stringify({projectId: "demo-fallback"});
    await keepCallablesAwake.run(event);
    assert.equal(urls.length, AWAKE_CALLABLES.length);
    assert.ok(urls.every((url) => url.startsWith("https://us-central1-demo-fallback.cloudfunctions.net/")));
  } finally {
    for (const [key, value] of Object.entries(saved)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
  }
});

test("the request never runs the function behind it", async () => {
  let runs = 0;
  const callable = onCall({cors: true}, () => ++runs);
  const server = createServer((req, res) => void callable(req as never, res as never)).listen(0, "127.0.0.1");
  await once(server, "listening");
  try {
    const real = globalThis.fetch;
    const {port} = server.address() as AddressInfo;
    mock.method(globalThis, "fetch", (_: string, init: RequestInit) => real(`http://127.0.0.1:${port}/`, init));
    assert.deepEqual(await wakeCallables("demo", ["any"]), []);
    assert.equal(runs, 0);
  } finally {
    server.closeAllConnections?.();
    server.close();
  }
});

test("every real callable in AWAKE_CALLABLES answers OPTIONS with 204 without errors", async () => {
  const warnMock = mock.method(logger, "warn", () => undefined);
  const errorMock = mock.method(logger, "error", () => undefined);
  const statuses: number[] = [];
  const server = createServer((req, res) => {
    const name = (req.url ?? "").slice(1);
    const fn = exportedFunctions[name];
    if (!fn) {
      res.statusCode = 404;
      res.end();
      return;
    }
    res.on("finish", () => statuses.push(res.statusCode));
    void Promise.resolve(fn(req as never, res as never)).catch(() => {
      if (!res.headersSent) {
        res.statusCode = 500;
        res.end();
      }
    });
  }).listen(0, "127.0.0.1");
  await once(server, "listening");
  try {
    const real = globalThis.fetch;
    const {port} = server.address() as AddressInfo;
    mock.method(globalThis, "fetch", (url: string, init: RequestInit) => {
      const name = new URL(url).pathname.slice(1);
      return real(`http://127.0.0.1:${port}/${name}`, init);
    });
    assert.deepEqual(await wakeCallables("demo", AWAKE_CALLABLES), []);
    assert.deepEqual(statuses, AWAKE_CALLABLES.map(() => 204));
    assert.equal(warnMock.mock.callCount(), 0);
    assert.equal(errorMock.mock.callCount(), 0);
  } finally {
    server.closeAllConnections?.();
    server.close();
  }
});
