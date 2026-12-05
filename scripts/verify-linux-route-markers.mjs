#!/usr/bin/env node

import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import {
  fail,
  markerStatus,
  parseOptions,
  ROUTE_REPRO_COMMAND,
  verificationReport,
} from "./lib/linux-route-markers.mjs";

const usage = () => {
  console.error(
    "Usage: node scripts/verify-linux-route-markers.mjs --log PATH " +
      "[--artifact NAME] [--expect-presenter ROUTE] " +
      "[--expect-surface ROUTE] [--expect-surface-gpu true] " +
      "[--expect-gpu-context available] [--expect-present-kind KIND]",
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
        firstFrameMarkerPresent: false,
        missing: [
          "presenter_route",
          "surface_route",
          "surface_gpu",
          "gpu_context",
          "present_kind",
        ],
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
  "Linux route markers passed: " +
    `presenter_route=${status.marker.fields.presenter_route} ` +
    `surface_route=${status.marker.fields.surface_route} ` +
    `surface_gpu=${status.marker.fields.surface_gpu} ` +
    `gpu_context=${status.marker.fields.gpu_context} ` +
    `present_kind=${status.marker.fields.present_kind} ` +
    `log=${logPath} reproduce="${ROUTE_REPRO_COMMAND}"`,
);
