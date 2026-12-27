#!/usr/bin/env node
// Fails the build unless the artifact really carries the 2 GiB attachment limit.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, readdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const NEW_LIMIT = "2 * 1024 * 1024 * 1024";
// Minified builds emit the contracts constants as hex, adjacent to the unchanged 2 GiB direct
// limit; a patched 2 GiB cap shows up as two consecutive 0x80000000 values after the image cap.
const CONTRACTS_PATTERN = /12e4[^\n]{0,160}0xa00000[^\n]{0,100}0x80000000[^\n]{0,40}0x80000000/;

function fail(message) {
  console.error(`[verify] ${message}`);
  process.exit(1);
}

function read(path) {
  return readFileSync(path, "utf8");
}

function hasPatchedContracts(text) {
  return (
    text.includes(`PROVIDER_SEND_TURN_MAX_FILE_BYTES = ${NEW_LIMIT}`) ||
    CONTRACTS_PATTERN.test(text)
  );
}

function verifyServer(archivePath, version) {
  const temp = mkdtempSync(join(tmpdir(), "t3-verify-"));
  try {
    execFileSync("tar", ["-xzf", archivePath, "-C", temp, "--strip-components=1"], {
      stdio: "inherit",
    });
    const versionOutput = execFileSync(join(temp, "t3"), ["--version"], { encoding: "utf8" });
    if (!versionOutput.includes(`v${version}`)) {
      fail(`t3 reports ${versionOutput.trim()}, expected v${version}`);
    }
    if (!hasPatchedContracts(read(join(temp, "t3")))) {
      fail("server executable does not contain the 2 GiB attachment limit");
    }
    if (!read(join(temp, "client", "index.html")).includes("<html")) {
      fail("archive is missing the web client");
    }
    const clientDir = join(temp, "client", "assets");
    const patched = readdirSync(clientDir)
      .filter((name) => name.endsWith(".js"))
      .some((name) => hasPatchedContracts(read(join(clientDir, name))));
    if (!patched) fail("web client does not contain the 2 GiB attachment limit");
    console.log("[verify] server archive is patched and runnable");
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}

function verifyAndroid(sourcemapPath) {
  const sourcemap = read(resolve(sourcemapPath));
  if (!sourcemap.includes(`PROVIDER_SEND_TURN_MAX_FILE_BYTES = ${NEW_LIMIT}`)) {
    fail("Android bundle sourcemap does not contain the patched limit");
  }
  console.log("[verify] Android bundle was built from the patched source");
}

const [mode, ...rest] = process.argv.slice(2);
if (mode === "server") {
  const args = new Map();
  for (let index = 0; index < rest.length; index += 2) args.set(rest[index], rest[index + 1]);
  const archive = args.get("--archive");
  const version = args.get("--version");
  if (!archive || !version) fail("usage: verify-build.mjs server --version X --archive PATH");
  verifyServer(resolve(archive), version);
} else if (mode === "android") {
  const sourcemap = rest[0] === "--sourcemap" ? rest[1] : rest[0];
  if (!sourcemap) fail("usage: verify-build.mjs android --sourcemap PATH");
  verifyAndroid(sourcemap);
} else {
  fail("usage: verify-build.mjs <server|android> ...");
}
