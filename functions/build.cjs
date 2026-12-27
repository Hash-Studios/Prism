// `npm run build` compiles only what changed. `npm run build:full` (deploys) starts from an empty lib/.
// tsc never removes the output of a deleted source, and an incremental tsc does not notice a deleted output.
const {execFileSync} = require("node:child_process");
const {existsSync, readdirSync, rmSync} = require("node:fs");
const {join} = require("node:path");

// The deletes below use relative paths, and the repo root has its own lib/ (the Flutter app).
process.chdir(__dirname);

const tsc = (...args) => {
  try {
    execFileSync(process.execPath, [require.resolve("typescript/bin/tsc"), ...args], {stdio: "inherit"});
  } catch (error) {
    process.exit(error.status || 1);
  }
};

if (process.argv.includes("--full")) {
  rmSync("lib", {recursive: true, force: true});
  tsc();
} else {
  const outputs = new Set(readdirSync("src", {recursive: true})
    .filter((file) => file.endsWith(".ts") && !file.endsWith(".d.ts"))
    .flatMap((file) => [`${file.slice(0, -3)}.js`, `${file.slice(0, -3)}.js.map`]));
  // Without its state file, tsc writes every output again.
  if ([...outputs].some((file) => !existsSync(join("lib", file)))) rmSync("lib/tsconfig.tsbuildinfo", {force: true});
  tsc("--incremental");
  for (const file of readdirSync("lib", {recursive: true})) {
    if (/\.js(\.map)?$/.test(file) && !outputs.has(file)) rmSync(join("lib", file));
  }
}
