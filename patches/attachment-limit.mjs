#!/usr/bin/env node
// Applies the 2 GiB attachment limit to a t3code checkout.
//
// Every replacement is asserted: when upstream moves code, this fails loudly instead of
// silently building an unpatched server.
import { readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";

const root = resolve(process.argv[2] ?? ".");
const OLD_LIMIT = "50 * 1024 * 1024";
const NEW_LIMIT = "2 * 1024 * 1024 * 1024";
const CONSTANT = "PROVIDER_SEND_TURN_MAX_FILE_BYTES";
const TRANSCRIPT_CONSTANT = "THREAD_TRANSCRIPT_MAX_BYTES";

function read(relativePath) {
  return readFileSync(join(root, relativePath), "utf8");
}

function write(relativePath, contents) {
  writeFileSync(join(root, relativePath), contents);
}

function fail(message) {
  throw new Error(`${message}\n\nUpstream changed; update patches/attachment-limit.mjs.`);
}

function replaceOnce(contents, from, to, label) {
  const count = contents.split(from).length - 1;
  if (count !== 1) fail(`Expected exactly one ${label}, found ${count}.`);
  return contents.replace(from, to);
}

// Match a whole import line, not a code use that happens to end with the same text.
function removeImportLine(contents, name, label) {
  const single = `import { ${name} } from "@t3tools/contracts/chatAttachment";\n`;
  if (contents.includes(single)) return contents.replace(single, "");
  const from = `\n  ${name},\n`;
  const count = contents.split(from).length - 1;
  if (count !== 1) fail(`Expected exactly one ${label}, found ${count}.`);
  return contents.replace(from, "\n");
}

function patchContracts() {
  const path = "packages/contracts/src/chatAttachment.ts";
  let contents = read(path);
  if (contents.includes(`${CONSTANT} = ${NEW_LIMIT};`)) return;
  contents = replaceOnce(
    contents,
    `export const ${CONSTANT} = ${OLD_LIMIT};`,
    `// Fork: raised from 50 MiB so server and every client accept large attachments.\nexport const ${CONSTANT} = ${NEW_LIMIT};`,
    "attachment limit constant",
  );
  write(path, contents);
}

function patchTranscriptLimit() {
  const path = "apps/server/src/orchestration-v2/ThreadManagementService.ts";
  let contents = read(path);
  if (!contents.includes(TRANSCRIPT_CONSTANT)) {
    contents = removeImportLine(contents, CONSTANT, "contracts import of the attachment limit");
    contents = replaceOnce(
      contents,
      "const AFTER_RUN_WAIT_MS = 24 * 60 * 60 * 1_000;",
      `const AFTER_RUN_WAIT_MS = 24 * 60 * 60 * 1_000;\nexport const ${TRANSCRIPT_CONSTANT} = ${OLD_LIMIT};`,
      "transcript wait constant",
    );
    const uses = contents.split(CONSTANT).length - 1;
    if (uses !== 4) fail(`Expected four transcript uses of ${CONSTANT}, found ${uses}.`);
    contents = contents.replaceAll(CONSTANT, TRANSCRIPT_CONSTANT);
    write(path, contents);
  } else if (contents.includes(CONSTANT)) {
    fail(`${path} mixes ${CONSTANT} and ${TRANSCRIPT_CONSTANT}.`);
  }
}

function patchEnvironmentTest() {
  const path = "apps/server/src/environment/ServerEnvironment.test.ts";
  let contents = read(path);
  if (contents.includes(`maxUploadBytes: ${CONSTANT}`)) return;
  contents = replaceOnce(
    contents,
    'import { ORCHESTRATION_PROTOCOL_VERSION } from "@t3tools/contracts/environment";',
    `import { PROVIDER_SEND_TURN_MAX_FILE_BYTES } from "@t3tools/contracts/chatAttachment";
import { ORCHESTRATION_PROTOCOL_VERSION } from "@t3tools/contracts/environment";`,
    "ServerEnvironment test contracts import",
  );
  contents = replaceOnce(
    contents,
    `expect(second.capabilities.fileAttachments).toEqual({ maxUploadBytes: ${OLD_LIMIT} });`,
    `expect(second.capabilities.fileAttachments).toEqual({
        maxUploadBytes: ${CONSTANT},
      });`,
    "advertised upload capability assertion",
  );
  write(path, contents);
}

function patchTranscriptTest() {
  const path = "apps/server/src/orchestration-v2/http.test.ts";
  let contents = read(path);
  if (contents.includes(`ThreadManagementService.${TRANSCRIPT_CONSTANT}`)) return;
  contents = removeImportLine(contents, CONSTANT, "transcript test contracts import");
  const uses = contents.split(CONSTANT).length - 1;
  if (uses !== 3) fail(`Expected three transcript test uses of ${CONSTANT}, found ${uses}.`);
  contents = contents.replaceAll(CONSTANT, `ThreadManagementService.${TRANSCRIPT_CONSTANT}`);
  write(path, contents);
}

function patchDocs() {
  const path = "docs/user/composer.md";
  const contents = read(path);
  if (contents.includes("Up to 2 GiB each")) return;
  if (!contents.includes("Up to 50 MiB each")) {
    fail(`${path} no longer states the 50 MiB attachment limit.`);
  }
  write(path, contents.replace("Up to 50 MiB each", "Up to 2 GiB each"));
}

function verify() {
  const contracts = read("packages/contracts/src/chatAttachment.ts");
  if (!contracts.includes(`${CONSTANT} = ${NEW_LIMIT};`)) fail("Contracts constant is not 2 GiB.");
  const server = read("apps/server/src/orchestration-v2/ThreadManagementService.ts");
  if (server.includes(CONSTANT)) fail("ThreadManagementService still imports the attachment limit.");
  if (!server.includes(TRANSCRIPT_CONSTANT)) fail("ThreadManagementService lost its transcript cap.");
}

patchContracts();
patchTranscriptLimit();
patchEnvironmentTest();
patchTranscriptTest();
patchDocs();
verify();
console.log(`[patch] attachment limit is now ${NEW_LIMIT} bytes in ${root}`);
