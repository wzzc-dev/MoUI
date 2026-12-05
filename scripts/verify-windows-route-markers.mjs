#!/usr/bin/env node

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import {
  fail,
  markerStatus,
  parseOptions,
  ROUTE_REPRO_COMMAND,
  verificationReport,
} from "./lib/windows-route-markers.mjs";

const usage = () => {
  console.error(
    "Usage: node scripts/verify-windows-route-markers.mjs --log PATH " +
      "[--artifact NAME] [--expect-presenter ROUTE] " +
      "[--expect-surface ROUTE] [--expect-present-kind KIND]",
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
  fail(
    verificationReport(
      {
        marker: { found: false, line: "", fields: {} },
        missing: ["presenter_route", "surface_route", "present_kind"],
        mismatches: [],
        expected: options.expected,
      },
      logPath,
      options.artifact,
    ).concat(`  error: cannot read log: ${error.message}`),
  );
}

const status = markerStatus(text, options.expected);
if (!status.ok) {
  fail(verificationReport(status, logPath, options.artifact));
}

console.log(
  "Windows route markers passed: " +
    `presenter_route=${status.marker.fields.presenter_route} ` +
    `surface_route=${status.marker.fields.surface_route} ` +
    `present_kind=${status.marker.fields.present_kind} ` +
    `log=${logPath} reproduce="${ROUTE_REPRO_COMMAND}"`,
);
