import assert from "node:assert/strict";
import {execFileSync, execSync} from "node:child_process";
import {existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync, mkdirSync} from "node:fs";
import {tmpdir} from "node:os";
import {delimiter, join} from "node:path";
import test from "node:test";

const repoRoot = process.env.PRISM_REPO_ROOT ?? join(__dirname, "../../..");
const functionsDir = join(repoRoot, "functions");
const binDir = join(functionsDir, "node_modules", ".bin");
const nodeModulesDir = join(functionsDir, "node_modules");
const pkg = JSON.parse(readFileSync(join(functionsDir, "package.json"), "utf8")) as {
  scripts: Record<string, string>;
};

function makeProject() {
  const dir = mkdtempSync(join(tmpdir(), "prism-functions-build-"));
  mkdirSync(join(dir, "src", "sub"), {recursive: true});
  for (const name of ["tsconfig.json", "build.cjs"]) {
    writeFileSync(join(dir, name), readFileSync(join(functionsDir, name), "utf8"));
  }
  const env = {
    ...process.env,
    PATH: `${binDir}${delimiter}${process.env.PATH ?? ""}`,
    NODE_PATH: nodeModulesDir,
  };
  const run = (scriptName: "build" | "build:full") =>
    execSync(pkg.scripts[scriptName], {cwd: dir, env, stdio: "pipe"});
  return {dir, run};
}

test("incremental build removes stale outputs on source deletion and repairs deleted lib files", () => {
  const {dir, run} = makeProject();
  try {
    writeFileSync(join(dir, "src", "a.ts"), "export const a = 1;\n");
    writeFileSync(join(dir, "src", "sub", "b.ts"), "export const b = 2;\n");

    run("build");
    assert.equal(existsSync(join(dir, "lib", "a.js")), true);
    assert.equal(existsSync(join(dir, "lib", "sub", "b.js")), true);
    assert.equal(existsSync(join(dir, "lib", "tsconfig.tsbuildinfo")), true);

    // Deleting a source file (or switching branches) must not leave stale compiled files behind.
    rmSync(join(dir, "src", "sub", "b.ts"));
    run("build");
    assert.equal(existsSync(join(dir, "lib", "sub", "b.js")), false);
    assert.equal(existsSync(join(dir, "lib", "sub", "b.js.map")), false);

    // Deleting a single emitted file in lib/ must be repaired by the next build.
    rmSync(join(dir, "lib", "a.js"));
    run("build");
    assert.equal(existsSync(join(dir, "lib", "a.js")), true);
  } finally {
    rmSync(dir, {recursive: true, force: true});
  }
});

test("build:full cleans deleted outputs and cannot leave stale tsbuildinfo behind", () => {
  const {dir, run} = makeProject();
  try {
    writeFileSync(join(dir, "src", "a.ts"), "export const v = \"A\";\n");
    writeFileSync(join(dir, "src", "old.ts"), "export const old = 1;\n");
    run("build");

    // Simulate a branch switch / deploy build where old.ts is gone and a.ts changes to B.
    rmSync(join(dir, "src", "old.ts"));
    writeFileSync(join(dir, "src", "a.ts"), "export const v = \"B\";\n");
    run("build:full");
    assert.equal(existsSync(join(dir, "lib", "old.js")), false);
    assert.equal(existsSync(join(dir, "lib", "tsconfig.tsbuildinfo")), false);

    // Switching back to A and running an incremental build must emit A, not keep B from a stale tsbuildinfo.
    writeFileSync(join(dir, "src", "a.ts"), "export const v = \"A\";\n");
    run("build");
    assert.match(readFileSync(join(dir, "lib", "a.js"), "utf8"), /exports\.v = "A"/);
  } finally {
    rmSync(dir, {recursive: true, force: true});
  }
});

test("a build started from another folder leaves that folder's lib alone", () => {
  const {dir} = makeProject();
  const outer = mkdtempSync(join(tmpdir(), "prism-functions-outer-"));
  try {
    writeFileSync(join(dir, "src", "a.ts"), "export const a = 1;\n");
    mkdirSync(join(outer, "lib"));
    mkdirSync(join(outer, "src"));
    for (const name of ["main.dart", "app.js"]) writeFileSync(join(outer, "lib", name), "keep");
    const env = {...process.env, NODE_PATH: nodeModulesDir};

    for (const args of [["--full"], []]) {
      try {
        execFileSync(process.execPath, [join(dir, "build.cjs"), ...args], {cwd: outer, env, stdio: "pipe"});
      } finally {
        assert.equal(existsSync(join(outer, "lib", "main.dart")), true);
        assert.equal(existsSync(join(outer, "lib", "app.js")), true);
      }
      assert.equal(existsSync(join(dir, "lib", "a.js")), true);
    }
  } finally {
    rmSync(dir, {recursive: true, force: true});
    rmSync(outer, {recursive: true, force: true});
  }
});

test("firebase.json ignores nested tsbuildinfo and no enabled eslint rule requires type info", () => {
  const firebase = JSON.parse(readFileSync(join(repoRoot, "firebase.json"), "utf8")) as {
    functions: Array<{ignore: string[]; predeploy: string[]}>;
  };
  const fnCfg = firebase.functions[0];
  assert.ok(fnCfg.ignore.includes("**/*.tsbuildinfo"), "nested lib/tsconfig.tsbuildinfo must be ignored");
  assert.ok(fnCfg.predeploy.some((cmd) => cmd.includes("build:full")));

  const eslintBin = join(nodeModulesDir, "eslint", "bin", "eslint.js");
  const printed = JSON.parse(
    execFileSync(process.execPath, [eslintBin, "--print-config", "src/index.ts"], {
      cwd: functionsDir,
      encoding: "utf8",
    }),
  ) as {rules?: Record<string, unknown>};
  // eslint-disable-next-line @typescript-eslint/no-var-requires
  const tsPlugin = require(join(nodeModulesDir, "@typescript-eslint", "eslint-plugin")) as {
    rules: Record<string, {meta?: {docs?: {requiresTypeChecking?: boolean}}}>;
  };
  const typeChecked = Object.entries(printed.rules ?? {})
    .filter(([, value]) => {
      const sev = Array.isArray(value) ? value[0] : value;
      return sev !== 0 && sev !== "off";
    })
    .map(([name]) => name)
    .filter((name) => name.startsWith("@typescript-eslint/"))
    .filter((name) => tsPlugin.rules[name.slice("@typescript-eslint/".length)]?.meta?.docs?.requiresTypeChecking);
  assert.deepEqual(typeChecked, []);
});
