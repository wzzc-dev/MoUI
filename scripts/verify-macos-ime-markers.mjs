#!/usr/bin/env node

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import {
  fail,
  markerStatus,
  parseOptions,
  verificationReport,
} from "./lib/macos-ime-markers.mjs";

const usage = () => {
  console.error(
    "Usage: node scripts/verify-macos-ime-markers.mjs --log PATH [--app text-input-fixture]",
  );
};

let options;
try {
  options = parseOptions(process.argv.slice(2));
} catch (error) {
  console.error(error.message);
  usage();
  process.exit(2);
}

if (options.help) {
  usage();
  process.exit(0);
}

const logPath = resolve(options.log);
let text;
try {
  text = readFileSync(logPath, "utf8");
} catch (error) {
  fail([
    "macOS IME marker verification failed",
    `  log: ${logPath}`,
    `  app: ${options.app}`,
    `  error: cannot read log: ${error.message}`,
  ]);
}

const status = markerStatus(text, options.app);
if (!status.ok) {
  fail(verificationReport(status, logPath));
}

console.log(
  `macOS IME markers passed: ${status.appToken} markers=${status.matched.length}/${status.required.length} log=${logPath}`,
);
