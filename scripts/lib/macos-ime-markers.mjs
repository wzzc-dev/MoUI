export const REQUIRED_IME_MARKERS = [
  "MoUI native IME candidate anchor passed",
  "MoUI native IME surrounding text passed",
  "MoUI native IME composition visual passed",
  "MoUI native IME commit delete passed",
  "MoUI native IME cursor update passed",
  "MoUI native IME scroll anchor passed",
  "MoUI native IME scale DPR anchor passed",
  "MoUI native IME resize anchor passed",
];

export const IME_FAILURE_MARKER = "MoUI native IME runtime failed";

export const imeMarkerPrefix = app => {
  const appToken = app.startsWith("app=") ? app : `app=${app}`;
  return {
    appToken,
    prefix:
      "MoUI native IME runtime matching-host native-app renderer=application " +
      `${appToken} platform-protocol=macos-marked-text NSTextInputClient`,
  };
};

export const markerStatus = (text, app) => {
  const { appToken, prefix } = imeMarkerPrefix(app);
  const lines = text.split(/\r?\n/);
  const matched = REQUIRED_IME_MARKERS.filter(marker =>
    lines.some(line => line.includes(`${prefix} ${marker}`)),
  );
  const missing = REQUIRED_IME_MARKERS.filter(
    marker => !matched.includes(marker),
  );
  const failures = lines.filter(line => line.includes(IME_FAILURE_MARKER));
  return {
    ok: missing.length === 0 && failures.length === 0,
    appToken,
    prefix,
    required: REQUIRED_IME_MARKERS,
    matched,
    missing,
    failures,
  };
};

export const verificationReport = (status, logPath) => {
  const report = [
    "macOS IME marker verification failed",
    `  log: ${logPath}`,
    `  app: ${status.appToken}`,
    `  matched markers: ${status.matched.length}/${status.required.length}`,
  ];
  for (const marker of status.missing) {
    report.push(`  missing marker: ${marker}`);
    report.push(`    expected line: ${status.prefix} ${marker}`);
  }
  for (const failure of status.failures) {
    report.push(`  failure marker: ${failure}`);
  }
  report.push(
    `  hint: inspect the app log for the missing NSTextInputClient phase; the fixture must print every marker with ${status.appToken} at the start of its runtime line.`,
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
  const options = { log: "", app: "text-input-fixture", help: false };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (arg === "--log") {
      options.log = args[index + 1] ?? "";
      index += 1;
    } else if (arg === "--app") {
      options.app = args[index + 1] ?? "";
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
  if (!options.app && !options.help) {
    throw new Error("--app must not be empty");
  }
  return options;
};
