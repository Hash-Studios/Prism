import {strict as assert} from "node:assert";
import {execFileSync} from "node:child_process";
import {readdirSync, readFileSync} from "node:fs";
import {join} from "node:path";
import {test} from "node:test";

import {firestoreHost} from "../common";

const at = (region: string) => `projects/prism-wallpapers/locations/${region}/services/onWallApproved`;

test("only asia-south1 functions use the US Firestore host", () => {
  assert.equal(firestoreHost(at("asia-south1"), ""), "firestore.us.rep.googleapis.com");
  assert.equal(firestoreHost(at("us-central1"), ""), undefined);
  assert.equal(firestoreHost(undefined, ""), undefined, "tests, scripts and the emulator keep the default");
  assert.equal(firestoreHost(at("asia-south1"), "127.0.0.1:8080"), undefined, "the emulator does not set a host");
});

test("emulator startup leaves db.settings() free even when EVENTARC_CLOUD_EVENT_SOURCE is asia-south1", () => {
  const commonPath = join(__dirname, "..", "common.js");
  execFileSync(
    process.execPath,
    ["-e", `const {db} = require(${JSON.stringify(commonPath)}); db.settings({projectId: "demo-fixture-test"});`],
    {
      env: {
        ...process.env,
        EVENTARC_CLOUD_EVENT_SOURCE: at("asia-south1"),
        FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
      },
    },
  );
});

test("no function uses a real-time listener, which the US host does not support", () => {
  const src = join(__dirname, "..", "..", "src");
  const files = (readdirSync(src, {recursive: true}) as string[]).filter((f) => f.endsWith(".ts") && !f.includes("__tests__"));
  assert.ok(files.length > 100);
  assert.deepEqual(files.filter((f) => readFileSync(join(src, f), "utf8").includes(".onSnapshot(")), []);
});
