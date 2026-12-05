export const WINDOWS_ROUTE_MARKER_PREFIX = "Windows renderer route:";

export const REQUIRED_ROUTE_FIELDS = [
  "presenter_route",
  "surface_route",
  "present_kind",
];

export const EXPECTED_WINDOWS_ROUTES = Object.freeze({
  presenter_route: "skia-hybrid",
  surface_route: "direct3d-gpu",
  present_kind: "host-gpu-surface",
});

export const ROUTE_REPRO_COMMAND =
  "bash scripts/windows-platform-evidence.sh --skia-provider release --link-mode static";

export const parseRouteMarker = text => {
  const lines = text.split(/\r?\n/);
  const line = lines.find(candidate =>
    candidate.trim().startsWith(WINDOWS_ROUTE_MARKER_PREFIX),
  );
  if (!line) {
    return { found: false, line: "", fields: {} };
  }
  const body = line.trim().slice(WINDOWS_ROUTE_MARKER_PREFIX.length).trim();
  const fields = {};
  for (const part of body.split(";")) {
    const match = part.trim().match(/^([A-Za-z0-9_]+)=(.+)$/);
    if (match) {
      fields[match[1]] = match[2].trim();
    }
  }
  return { found: true, line: line.trim(), fields };
};

export const markerStatus = (
  text,
  expected = EXPECTED_WINDOWS_ROUTES,
  required = REQUIRED_ROUTE_FIELDS,
) => {
  const marker = parseRouteMarker(text);
  const missing = required.filter(field => !marker.fields[field]);
  const mismatches = required
    .filter(field => marker.fields[field] && marker.fields[field] !== expected[field])
    .map(field => ({
      field,
      expected: expected[field],
      observed: marker.fields[field],
    }));
  return {
    ok: marker.found && missing.length === 0 && mismatches.length === 0,
    marker,
    required,
    expected,
    missing,
    mismatches,
  };
};

export const verificationReport = (
  status,
  logPath,
  artifact,
  reproCommand = ROUTE_REPRO_COMMAND,
) => {
  const report = [
    "Windows route marker verification failed",
    `  log: ${logPath}`,
    `  artifact: ${artifact}`,
  ];
  if (!status.marker.found) {
    report.push(
      `  missing marker: ${WINDOWS_ROUTE_MARKER_PREFIX}`,
      `    expected line prefix: ${WINDOWS_ROUTE_MARKER_PREFIX}`,
      "    observed: <no route marker>",
      "    note: route=examples/showcase/windows_skia is the app entrypoint path, not route evidence.",
    );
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
  report.push(
    `  reproduce: ${reproCommand}`,
    "  hint: run the Windows evidence script from the repository root in an MSVC environment and inspect the showcase log's Windows renderer route line.",
  );
  return report;
};

export const fail = lines => {
  for (const line of lines) {
    console.error(line);
  }
  process.exit(1);
};

export const parseOptions = args => {
  const options = {
    log: "",
    artifact: "moui-windows-platform-evidence",
    expected: { ...EXPECTED_WINDOWS_ROUTES },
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
