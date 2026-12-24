#!/usr/bin/env node

// Regression coverage for `moui dev --once --json`: stdout must remain one
// parseable JSON envelope while build diagnostics stay on stderr, including
// when the underlying Moon build fails.
//
// Run with:
//   node --test scripts/moui-dev-once-json.test.mjs

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const devScript = join(repoRoot, "scripts", "moui-dev.mjs");
const stdoutDiagnostic = "fake moon stdout diagnostic";
const stderrDiagnostic = "fake moon stderr diagnostic";

const withFixture = fn => {
  const root = mkdtempSync(join(tmpdir(), "moui-dev-once-json-"));
  try {
    writeFileSync(
      join(root, "moon.mod"),
      'name = "fixture/moreader"\nversion = "0.1.0"\n',
    );
    writeFileSync(
      join(root, "moui.project.json"),
      `${JSON.stringify({
        schemaVersion: 1,
        id: "moreader",
        title: "MoReader",
        module: "fixture/moreader",
        mouiVersion: "0.11.2",
        platforms: ["linux", "web"],
      }, null, 2)}\n`,
    );
    mkdirSync(join(root, "app"));
    writeFileSync(join(root, "app", "moon.pkg"), "");
    writeFileSync(join(root, "app", "main.mbt"), "///|\npub fn program() -> Unit {\n  ()\n}\n");

    const fakeMoonPath = join(root, "fake-moon.mjs");
    writeFileSync(
      fakeMoonPath,
      `#!/usr/bin/env node\n` +
        `process.stdout.write(${JSON.stringify(`${stdoutDiagnostic}\n`)});\n` +
        `process.stderr.write(${JSON.stringify(`${stderrDiagnostic}\n`)});\n` +
        "process.exit(Number(process.env.FAKE_MOON_EXIT ?? \"0\"));\n",
    );
    chmodSync(fakeMoonPath, 0o755);
    return fn(root, fakeMoonPath);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
};

const runOnceJson = (root, fakeMoonPath, exitCode) => {
  const result = spawnSync(
    process.execPath,
    [
      devScript,
      "--project-root", root,
      "--package", "app",
      "--once",
      "--json",
    ],
    {
      encoding: "utf8",
      env: {
        ...process.env,
        MOON: fakeMoonPath,
        FAKE_MOON_EXIT: String(exitCode),
      },
    },
  );
  assert.equal(result.error, undefined, `dev runner failed to spawn: ${result.error}`);
  return result;
};

const parseEnvelope = result => {
  assert.equal(
    result.stdout.trim().startsWith("{"),
    true,
    `stdout should start with the JSON envelope:\n${result.stdout}`,
  );
  assert.equal(
    result.stdout.trim().endsWith("}"),
    true,
    `stdout should end with the JSON envelope:\n${result.stdout}`,
  );
  return JSON.parse(result.stdout);
};

const devEnvelopeTests = {
  skip: process.platform === "win32"
    ? "POSIX shebang fixture"
    : false,
};

test("dev --once --json emits one stdout envelope and stderr diagnostics", devEnvelopeTests, () => {
  withFixture((root, fakeMoonPath) => {
    const result = runOnceJson(root, fakeMoonPath, 0);
    assert.equal(result.status, 0, `dev once should succeed:\n${result.stderr}`);
    const envelope = parseEnvelope(result);
    assert.equal(envelope.schemaVersion, 1);
    assert.equal(envelope.ok, true);
    assert.equal(envelope.command, "dev");
    assert.equal(envelope.mode, "once");
    assert.equal(envelope.package, "app");
    assert.equal(envelope.target, "native");
    assert.equal(envelope.exitCode, 0);
    assert.equal(envelope.generation, 1);
    assert.equal(envelope.phase, "built");
    assert.equal(envelope.error, "");
    assert.equal(result.stdout.includes(stdoutDiagnostic), false);
    assert.equal(result.stdout.includes(stderrDiagnostic), false);
    assert.match(result.stderr, new RegExp(stdoutDiagnostic));
    assert.match(result.stderr, new RegExp(stderrDiagnostic));
    assert.match(result.stderr, /\[moui dev\] building app \(native\)/);
  });
});

test("dev --once --json keeps a failure envelope on stdout", devEnvelopeTests, () => {
  withFixture((root, fakeMoonPath) => {
    const result = runOnceJson(root, fakeMoonPath, 1);
    assert.equal(result.status, 1);
    const envelope = parseEnvelope(result);
    assert.equal(envelope.schemaVersion, 1);
    assert.equal(envelope.ok, false);
    assert.equal(envelope.command, "dev");
    assert.equal(envelope.mode, "once");
    assert.equal(envelope.exitCode, 1);
    assert.equal(envelope.phase, "error");
    assert.match(envelope.error, new RegExp(stdoutDiagnostic));
    assert.match(envelope.error, new RegExp(stderrDiagnostic));
    assert.match(result.stderr, new RegExp(stdoutDiagnostic));
    assert.match(result.stderr, new RegExp(stderrDiagnostic));
  });
});
