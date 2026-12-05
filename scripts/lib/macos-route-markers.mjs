export const MACOS_ROUTE_MARKER_PREFIX = "macOS renderer route:";

export const MACOS_SHOWCASE_FIRST_FRAME_MARKER =
  "macOS renderer presented first frame; exiting by request; title=MoUI Showcase";

export const REQUIRED_ROUTE_FIELDS = [
  "presenter_route",
  "surface_route",
  "present_kind",
  "surface_gpu",
  "gpu_context",
  "dimensions",
];

export const EXPECTED_MACOS_ROUTES = Object.freeze({
  presenter_route: "skia-hybrid",
  surface_route: "metal-gpu",
  present_kind: "host-gpu-surface",
  surface_gpu: "true",
  gpu_context: "available",
  dimensions: "positive integer WIDTHxHEIGHT",
});

export const ROUTE_REPRO_COMMAND =
  "bash scripts/macos-platform-evidence.sh --log-dir artifacts/platform-evidence/macos --run-showcase-smoke --no-ime-smoke";

export const FALLBACK_PHRASES = Object.freeze([
  "falling back to raster",
  "switching to the CPU presenter",
  "Skia GPU presenter deactivated",
]);

const APP_ENTRYPOINT_ROUTE = "route=examples/showcase/macos_skia";
const FIXTURE_APP_TOKEN = "app=text-input-fixture";

const validDimensions = value =>
  /^[1-9][0-9]*x[1-9][0-9]*$/.test(value ?? "");

const parseMarkerFields = body => {
  const fields = {};
  const malformed = [];
  const duplicates = [];
  for (const part of body.split(";")) {
    const segment = part.trim();
    if (segment === "") {
      continue;
    }
    const match = segment.match(/^([A-Za-z0-9_]+)=(.+)$/);
    if (!match) {
      malformed.push(segment);
      continue;
    }
    const [, field, value] = match;
    if (Object.prototype.hasOwnProperty.call(fields, field)) {
      duplicates.push({ field, value: value.trim() });
    } else {
      fields[field] = value.trim();
    }
  }
  return { fields, malformed, duplicates };
};

export const parseRouteMarkers = text => {
  const lines = text.split(/\r?\n/);
  const markers = [];
  lines.forEach((line, index) => {
    const trimmed = line.trim();
    if (!trimmed.startsWith(MACOS_ROUTE_MARKER_PREFIX)) {
      return;
    }
    const body = trimmed.slice(MACOS_ROUTE_MARKER_PREFIX.length).trim();
    markers.push({
      line: trimmed,
      lineNumber: index + 1,
      ...parseMarkerFields(body),
    });
  });
  return { markers, lines };
};

const dimensionMismatch = marker => {
  const observed = marker.fields.dimensions;
  if (!observed || validDimensions(observed)) {
    return undefined;
  }
  return {
    field: "dimensions",
    expected: EXPECTED_MACOS_ROUTES.dimensions,
    observed,
  };
};

export const markerStatus = (
  text,
  expected = EXPECTED_MACOS_ROUTES,
  required = REQUIRED_ROUTE_FIELDS,
) => {
  const { markers, lines } = parseRouteMarkers(text);
  const marker = markers.length === 1 ? markers[0] : null;
  const showcaseFirstFrameLine = lines.findIndex(line =>
    line.includes(MACOS_SHOWCASE_FIRST_FRAME_MARKER),
  );
  const appEntrypointLines = lines
    .map((line, index) => ({ line: line.trim(), lineNumber: index + 1 }))
    .filter(entry => entry.line === APP_ENTRYPOINT_ROUTE);
  const fixtureLines = lines
    .map((line, index) => ({ line: line.trim(), lineNumber: index + 1 }))
    .filter(entry => entry.line.includes(FIXTURE_APP_TOKEN));
  const fallbackLines = lines
    .map((line, index) => ({ line: line.trim(), lineNumber: index + 1 }))
    .filter(entry =>
      FALLBACK_PHRASES.some(phrase => entry.line.includes(phrase)),
    );
  const missing = marker
    ? required.filter(
        field => !Object.prototype.hasOwnProperty.call(marker.fields, field),
      )
    : [];
  const mismatches = marker
    ? required
        .filter(
          field =>
            field !== "dimensions" &&
            Object.prototype.hasOwnProperty.call(marker.fields, field) &&
            marker.fields[field] !== expected[field],
        )
        .map(field => ({
          field,
          expected: expected[field],
          observed: marker.fields[field],
        }))
    : [];
  const badDimensions = marker ? dimensionMismatch(marker) : undefined;
  if (badDimensions) {
    mismatches.push(badDimensions);
  }
  const malformed = marker?.malformed ?? [];
  const duplicates = marker?.duplicates ?? [];
  return {
    ok:
      markers.length === 1 &&
      showcaseFirstFrameLine >= 0 &&
      fixtureLines.length === 0 &&
      fallbackLines.length === 0 &&
      missing.length === 0 &&
      mismatches.length === 0 &&
      malformed.length === 0 &&
      duplicates.length === 0,
    marker,
    markers,
    required,
    expected,
    missing,
    mismatches,
    malformed,
    duplicates,
    appEntrypointLines,
    fixtureLines,
    fallbackLines,
    showcaseFirstFrameLine,
  };
};

export const verificationReport = (
  status,
  logPath,
  artifact,
  reproCommand = ROUTE_REPRO_COMMAND,
) => {
  const report = [
    "macOS route marker verification failed",
    `  log: ${logPath}`,
    `  artifact: ${artifact}`,
  ];
  if (status.markers.length === 0) {
    report.push(
      `  missing marker: ${MACOS_ROUTE_MARKER_PREFIX}`,
      `    expected line prefix: ${MACOS_ROUTE_MARKER_PREFIX}`,
      "    observed: <no route marker>",
      `    note: ${APP_ENTRYPOINT_ROUTE} is the app entrypoint path, not route evidence.`,
    );
  } else if (status.markers.length > 1) {
    report.push(
      `  ambiguous route markers: found ${status.markers.length}; expected exactly one`,
    );
    for (const marker of status.markers) {
      report.push(`    line ${marker.lineNumber}: ${marker.line}`);
    }
  }
  if (status.showcaseFirstFrameLine < 0) {
    report.push(
      "  missing Showcase first-frame marker:",
      `    expected: ${MACOS_SHOWCASE_FIRST_FRAME_MARKER}`,
      "    note: a fixture or first-frame-only log is not product-route evidence.",
    );
  }
  if (status.fixtureLines.length > 0) {
    report.push(
      `  fixture provenance rejected: ${FIXTURE_APP_TOKEN}`,
      "    note: the native IME fixture does not exercise the Showcase product route.",
    );
    for (const entry of status.fixtureLines) {
      report.push(`    line ${entry.lineNumber}: ${entry.line}`);
    }
  }
  for (const field of status.missing) {
    report.push(
      `  missing route field: ${field}`,
      `    expected: ${status.expected[field]}`,
      "    observed: <missing>",
      `    source: ${logPath} (artifact ${artifact})`,
    );
  }
  for (const mismatch of status.mismatches) {
    report.push(
      `  route field mismatch: ${mismatch.field}`,
      `    expected: ${mismatch.expected}`,
      `    observed: ${mismatch.observed}`,
      `    source: ${logPath} (artifact ${artifact})`,
    );
  }
  for (const segment of status.malformed) {
    report.push(
      "  malformed route marker segment:",
      `    observed: ${segment}`,
      `    source: ${logPath}`,
    );
  }
  for (const duplicate of status.duplicates) {
    report.push(
      `  duplicate route field: ${duplicate.field}`,
      `    observed: ${duplicate.value}`,
      `    source: ${logPath}`,
    );
  }
  for (const entry of status.fallbackLines) {
    report.push(
      "  raster/fallback diagnostic present:",
      `    observed: ${entry.line}`,
      `    source: ${logPath}, line ${entry.lineNumber}`,
    );
  }
  report.push(
    `  reproduce: ${reproCommand}`,
    "  hint: run the macOS evidence script on a matching Mac with a window server and real Metal-capable Skia; inspect the Showcase log's macOS renderer route line.",
  );
  return report;
};

export const emptyMarkerStatus = (expected, required = REQUIRED_ROUTE_FIELDS) => ({
  ok: false,
  marker: null,
  markers: [],
  required,
  expected,
  missing: required,
  mismatches: [],
  malformed: [],
  duplicates: [],
  appEntrypointLines: [],
  fixtureLines: [],
  fallbackLines: [],
  showcaseFirstFrameLine: -1,
});

export const fail = lines => {
  for (const line of lines) {
    console.error(line);
  }
  process.exit(1);
};

export const parseOptions = args => {
  const options = {
    log: "",
    artifact: "moui-macos-platform-evidence",
    expected: { ...EXPECTED_MACOS_ROUTES },
    help: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (arg === "--log") {
      options.log = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--artifact") {
      options.artifact = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--expect-presenter") {
      options.expected.presenter_route = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--expect-surface") {
      options.expected.surface_route = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--expect-present-kind") {
      options.expected.present_kind = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--expect-surface-gpu") {
      options.expected.surface_gpu = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--expect-gpu-context") {
      options.expected.gpu_context = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--help" || arg === "-h") {
      options.help = true;
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (!options.log && !options.help) {
    throw new Error("--log is required");
  }
  return options;
};
