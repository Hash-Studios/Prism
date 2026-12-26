import assert from "node:assert/strict";
import {once} from "node:events";
import type {AddressInfo} from "node:net";
import {afterEach, mock, test} from "node:test";
import express from "express";
import {logger} from "firebase-functions";
import {US_REGION} from "../common";
import * as functions from "../index";
import {AWAKE_FUNCTIONS, keepFunctionsAwake, wakeFunctions} from "../keepAwake";

interface CallableExport {
  (req: never, res: never): unknown;
  __endpoint?: {
    callableTrigger?: object;
    httpsTrigger?: object;
    region?: string[];
    cpu?: unknown;
    concurrency?: unknown;
  };
}

const exportedFunctions = functions as unknown as Record<string, CallableExport>;

afterEach(() => mock.restoreAll());

test("every name is a unique deployed HTTP function in the region the app calls with concurrency above 1", () => {
  assert.equal(new Set(AWAKE_FUNCTIONS).size, AWAKE_FUNCTIONS.length);
  for (const name of AWAKE_FUNCTIONS) {
    const endpoint = exportedFunctions[name]?.__endpoint;
    assert.ok(endpoint && (endpoint.callableTrigger || endpoint.httpsTrigger), `${name} is not an HTTP function`);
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
  assert.deepEqual(await wakeFunctions("demo", ["down", "missing", "ok"]), ["down", "missing"]);
  assert.deepEqual(calls, ["down", "missing", "ok"].map((name) => `OPTIONS https://us-central1-demo.cloudfunctions.net/${name}`));
});

test("the emulator never sends requests to production", async () => {
  const fetchMock = mock.method(globalThis, "fetch", async () => new Response(null, {status: 204}));
  process.env.FUNCTIONS_EMULATOR = "true";
  try {
    await keepFunctionsAwake.run({scheduleTime: "2026-12-26T00:00:00Z"});
  } finally {
    delete process.env.FUNCTIONS_EMULATOR;
  }
  assert.equal(fetchMock.mock.callCount(), 0);
});

test("the job calls every function in its own project and logs the ones that did not answer", async () => {
  const urls: string[] = [];
  mock.method(globalThis, "fetch", async (url: string) => {
    urls.push(url);
    return new Response(null, {status: url.endsWith("/spendCoins") ? 503 : 204});
  });
  const warnMock = mock.method(logger, "warn", () => undefined);
  const saved = process.env.GCLOUD_PROJECT;
  process.env.GCLOUD_PROJECT = "demo";
  try {
    await keepFunctionsAwake.run({scheduleTime: "2026-12-26T00:00:00Z"});
  } finally {
    if (saved === undefined) delete process.env.GCLOUD_PROJECT;
    else process.env.GCLOUD_PROJECT = saved;
  }
  assert.deepEqual(urls, AWAKE_FUNCTIONS.map((name) => `https://us-central1-demo.cloudfunctions.net/${name}`));
  assert.deepEqual(warnMock.mock.calls.map((call) => call.arguments), [["keepFunctionsAwake: no answer", {failed: ["spendCoins"]}]]);
});

test("every real function in AWAKE_FUNCTIONS answers OPTIONS without an error", async () => {
  const warnMock = mock.method(logger, "warn", () => undefined);
  const errorMock = mock.method(logger, "error", () => undefined);
  const statuses: Record<string, number> = {};
  const app = express();
  app.options("/:name", (req, res) => {
    res.on("finish", () => statuses[req.params.name] = res.statusCode);
    exportedFunctions[req.params.name](req as never, res as never);
  });
  const server = app.listen(0, "127.0.0.1");
  await once(server, "listening");
  try {
    const real = globalThis.fetch;
    const {port} = server.address() as AddressInfo;
    mock.method(globalThis, "fetch", (url: string, init: RequestInit) => {
      const name = new URL(url).pathname.slice(1);
      return real(`http://127.0.0.1:${port}/${name}`, init);
    });
    assert.deepEqual(await wakeFunctions("demo", AWAKE_FUNCTIONS), []);
    assert.deepEqual(statuses, Object.fromEntries(AWAKE_FUNCTIONS.map((name) => [name, name === "wallpaperPreview" ? 405 : 204])));
    assert.equal(warnMock.mock.callCount(), 0);
    assert.equal(errorMock.mock.callCount(), 0);
  } finally {
    server.closeAllConnections();
    server.close();
  }
});
