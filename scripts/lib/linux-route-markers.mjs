export const LINUX_ROUTE_MARKER_PREFIX = "Linux renderer route:";

export const REQUIRED_FIRST_FRAME_MARKER =
  "Linux renderer presented first frame; exiting by request; title=MoUI Text Input Smoke";

export const REQUIRED_ROUTE_FIELDS = [
  "presenter_route",
  "surface_route",
  "surface_gpu",
  "gpu_context",
  "present_kind",
];

export const EXPECTED_LINUX_ROUTES = Object.freeze({
  presenter_route: "skia-hybrid",
  surface_route: "vulkan-gpu",
  surface_gpu: "true",
  gpu_context: "available",
  present_kind: "host-gpu-surface",
});

export const ROUTE_REPRO_COMMAND =
  "bash scripts/linux-platform-evidence.sh --skia-provider release " +
  "--link-mode static";

export const HOST_GATE_REPRO_COMMAND =
  "bash scripts/linux-platform-evidence.sh --host-check-only " +
  "--log-dir artifacts/platform-evidence/linux";

export const parseRouteMarker = text => {
  const lines = text.split(/\r?\n/);
  const line = lines.find(candidate =>
    candidate.trim().startsWith(LINUX_ROUTE_MARKER_PREFIX),
  );
  if (!line) {
    return { found: false, line: "", fields: {} };
  }
  const body = line.trim().slice(LINUX_ROUTE_MARKER_PREFIX.length).trim();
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
  expected = EXPECTED_LINUX_ROUTES,
  required = REQUIRED_ROUTE_FIELDS,
) => {
  const marker = parseRouteMarker(text);
  const missing = required.filter(field => !marker.fields[field]);
  const mismatches = required
    .filter(
      field => marker.fields[field] && marker.fields[field] !== expected[field],
    )
    .map(field => ({
      field,
      expected: expected[field],
      observed: marker.fields[field],
    }));
  const firstFrameMarkerPresent = text
    .split(/\r?\n/)
    .some(line => line.includes(REQUIRED_FIRST_FRAME_MARKER));
  return {
    ok:
      marker.found &&
      firstFrameMarkerPresent &&
      missing.length === 0 &&
      mismatches.length === 0,
    marker,
    firstFrameMarkerPresent,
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
    "Linux route marker verification failed",
    `  log: ${logPath}`,
    `  artifact: ${artifact}`,
  ];
  if (!status.marker.found) {
    report.push(
      `  missing marker: ${LINUX_ROUTE_MARKER_PREFIX}`,
      `    expected line prefix: ${LINUX_ROUTE_MARKER_PREFIX}`,
      "    observed: <no route marker>",
      "    note: route=examples/showcase/linux_skia is the app entrypoint path, not route evidence.",
    );
  }
  if (!status.firstFrameMarkerPresent) {
    report.push(
      "  missing first-frame marker",
      `    expected: ${REQUIRED_FIRST_FRAME_MARKER}`,
      "    observed: <no first-frame marker>",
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
    "  host prerequisite: /dev/dri/renderD*, a live Wayland socket, and vulkaninfo --summary with a non-CPU physical device",
    `  reproduce host check: ${HOST_GATE_REPRO_COMMAND}`,
    `  reproduce full evidence: ${reproCommand}`,
    "  hint: inspect the GPU first-frame log for the Linux renderer route line emitted after the first presented frame.",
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
    artifact: "moui-linux-platform-evidence",
    expected: { ...EXPECTED_LINUX_ROUTES },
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
    } else if (arg === "--expect-surface-gpu") {
      options.expected.surface_gpu = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--expect-gpu-context") {
      options.expected.gpu_context = args[index + 1] ?? "";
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
