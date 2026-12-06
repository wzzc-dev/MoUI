#!/usr/bin/env node

import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { hostname } from "node:os";
import { decodePng8 } from "./lib/png-rgba.mjs";
import { inferBrowserIdentity } from "./lib/web-browser-identity.mjs";

const usage = () => {
  console.error(
    "Usage: node scripts/probe-web-browser-support.mjs --browser <firefox|safari> --base-url http://127.0.0.1:18082 --webdriver-url http://127.0.0.1:4446 --manifest artifacts/smoke/web-browser-support/<browser>.json [--firefox-bin PATH] [--timeout-ms 20000] [--reproduce-command CMD] [--require-passed]",
  );
};

const options = {
  browser: "",
  baseUrl: "",
  webdriverUrl: "",
  manifest: "",
  firefoxBin: "",
  timeoutMs: 20000,
  reproduceCommand: "",
  requirePassed: false,
};

const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  const value = args[index + 1];
  if (arg === "--browser") {
    options.browser = value ?? "";
    index += 1;
  } else if (arg === "--base-url") {
    options.baseUrl = value ?? "";
    index += 1;
  } else if (arg === "--webdriver-url") {
    options.webdriverUrl = value ?? "";
    index += 1;
  } else if (arg === "--manifest") {
    options.manifest = value ?? "";
    index += 1;
  } else if (arg === "--firefox-bin") {
    options.firefoxBin = value ?? "";
    index += 1;
  } else if (arg === "--timeout-ms") {
    options.timeoutMs = Number(value ?? "");
    index += 1;
  } else if (arg === "--reproduce-command") {
    options.reproduceCommand = value ?? "";
    index += 1;
  } else if (arg === "--require-passed") {
    options.requirePassed = true;
  } else if (arg === "--help" || arg === "-h") {
    usage();
    process.exit(0);
  } else {
    console.error(`Unknown argument: ${arg}`);
    usage();
    process.exit(2);
  }
}

const localUrlPattern = /^http:\/\/(127\.0\.0\.1|localhost):\d+(\/.*)?$/;
const supportedBrowsers = new Set(["firefox", "safari"]);
if (!supportedBrowsers.has(options.browser)) {
  usage();
  console.error("--browser must be firefox or safari.");
  process.exit(2);
}
if (!localUrlPattern.test(options.baseUrl) || !localUrlPattern.test(options.webdriverUrl)) {
  usage();
  console.error("--base-url and --webdriver-url must be local HTTP URLs.");
  process.exit(2);
}
if (!options.manifest) {
  usage();
  console.error("--manifest must not be empty.");
  process.exit(2);
}
if (!Number.isFinite(options.timeoutMs) || options.timeoutMs <= 0) {
  usage();
  console.error("--timeout-ms must be a positive number.");
  process.exit(2);
}

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const normalizeUrl = url => url.replace(/\/+$/, "");
const targetUrl = () =>
  `${normalizeUrl(options.baseUrl)}/examples/showcase/web_wasm/index.html?debug=1&section=advanced-rendering&observation=${Date.now()}`;
const reproduceCommand =
  options.reproduceCommand || `sh scripts/ci-web-browser-support.sh --browser ${options.browser}`;
const screenshotPath = join(
  dirname(options.manifest),
  "screenshots",
  `${options.browser}.png`,
);

const writeManifest = manifest => {
  mkdirSync(dirname(options.manifest), { recursive: true });
  writeFileSync(options.manifest, `${JSON.stringify(manifest, null, 2)}\n`);
  console.log(`web browser support probe: ${options.manifest}`);
};

const webdriverFetch = async (path, { method = "GET", body, timeoutMs = options.timeoutMs } = {}) => {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await fetch(`${normalizeUrl(options.webdriverUrl)}${path}`, {
      method,
      headers: body === undefined ? undefined : { "content-type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: controller.signal,
    });
    const text = await response.text();
    const payload = text ? JSON.parse(text) : {};
    if (!response.ok || payload.value?.error) {
      const error = payload.value ?? payload;
      throw new Error(
        `${method} ${path} returned ${response.status}: ${error.message ?? text}`,
      );
    }
    return payload.value;
  } finally {
    clearTimeout(timer);
  }
};

const execute = async (sessionId, script) => {
  const value = await webdriverFetch(`/session/${sessionId}/execute/sync`, {
    method: "POST",
    body: { script, args: [] },
  });
  return value;
};

const capabilitiesFor = browser => {
  if (browser === "firefox") {
    const firefoxOptions = {
      args: ["-headless", "--no-remote"],
      prefs: {
        "dom.webgpu.enabled": true,
        "gfx.webgpu.force-enabled": true,
        "gfx.webgpu.enabled": true,
        "gfx.webrender.all": true,
        "gfx.webrender.enabled": true,
        "webgl.force-enabled": true,
        "layers.acceleration.force-enabled": true,
      },
      env: {
        MOZ_WEBRENDER: "1",
        MOZ_ACCELERATED: "1",
      },
    };
    if (options.firefoxBin) firefoxOptions.binary = options.firefoxBin;
    return {
      alwaysMatch: {
        browserName: "firefox",
        "moz:firefoxOptions": firefoxOptions,
      },
    };
  }
  return { alwaysMatch: { browserName: "safari" } };
};

const productFor = (browser, capabilities) => {
  if (browser === "firefox") return "Mozilla Firefox";
  if (browser === "safari") return "Safari";
  return capabilities.browserName ?? "unknown";
};

const collectPageState = async sessionId =>
  await execute(
    sessionId,
    `const status = document.querySelector("#status")?.textContent?.trim() || "";
const log = document.querySelector("#log")?.textContent || "";
const host = document.querySelector("#canvas-host");
const canvas = host?.querySelector("canvas") || document.querySelector("canvas");
const hostRect = host?.getBoundingClientRect?.();
return {
  title: document.title,
  url: location.href,
  statusText: status,
  logText: log,
  bodyFailed: document.body.classList.contains("failed"),
  navigatorGpu: !!navigator.gpu,
  userAgent: navigator.userAgent,
  canvas: {
    count: document.querySelectorAll("canvas").length,
    hostWidth: hostRect?.width || 0,
    hostHeight: hostRect?.height || 0,
    canvasWidth: canvas?.width || 0,
    canvasHeight: canvas?.height || 0,
    clientWidth: canvas?.clientWidth || 0,
    clientHeight: canvas?.clientHeight || 0,
  },
};`,
  );

const installObservationProbe = async sessionId =>
  await execute(
    sessionId,
    `globalThis.__mouiWebRuntimeObservation ??= {
  events: [],
  recordEvent(event) { this.events.push(event); }
};
window.dispatchEvent(new Event("resize"));
return true;`,
  );

const collectEvents = async sessionId =>
  await execute(
    sessionId,
    `const events = globalThis.__mouiWebRuntimeObservation?.events;
return Array.isArray(events) ? events : [];`,
  );

const maxPresentFrame = events => {
  const frames = (events ?? [])
    .filter(event => event?.name === "present_frame")
    .map(event => Number(event.frame))
    .filter(Number.isFinite);
  return frames.length > 0 ? Math.max(...frames) : 0;
};

const runtimeSignalsFromLog = logText => ({
  adapterRequested: logText.includes("Requesting WebGPU adapter"),
  adapterUnavailable: logText.includes("No WebGPU adapter available"),
  deviceRequested: logText.includes("Requesting WebGPU device"),
  webGpuDeviceReady: logText.includes("WebGPU ready."),
  canvas2dFallback: logText.includes("switching to Canvas2D renderer"),
  wasmStarted: logText.includes("MoonBit app started") || logText.includes("MoonBit wasm-gc started"),
  running: logText.includes("MoonBit wasm-gc started") || logText.includes("Running"),
});

const summarizeScreenshot = base64 => {
  const png = decodePng8(Buffer.from(base64, "base64"));
  const buckets = new Set();
  let contentPixels = 0;
  for (let index = 0; index < png.data.length; index += 4) {
    const r = png.data[index];
    const g = png.data[index + 1];
    const b = png.data[index + 2];
    const a = png.data[index + 3];
    if (a > 0 && (r < 240 || g < 240 || b < 240)) contentPixels += 1;
    buckets.add(`${r >> 4}:${g >> 4}:${b >> 4}:${a >> 4}`);
  }
  return {
    width: png.width,
    height: png.height,
    totalPixels: png.width * png.height,
    contentPixels,
    distinctColorBuckets: buckets.size,
  };
};

const presenterRouteFromSignals = signals => {
  if (signals.webGpuDeviceReady) return "browser-webgpu";
  if (signals.canvas2dFallback) return "browser-canvas2d";
  return "unavailable";
};

const emptyObservations = () => ({
  pageLoaded: false,
  navigatorGpu: false,
  adapterRequested: false,
  adapterAvailable: false,
  deviceRequested: false,
  deviceAvailable: false,
  wasmStarted: false,
  statusRunning: false,
  canvasCreated: false,
  canvasSized: false,
  nonblankScreenshot: false,
  presentFrame: false,
});

const blockerFor = (observations, state) => {
  if (!state?.navigatorGpu) {
    return {
      kind: "browser-capability",
      missing: "navigator.gpu",
      detail: "The browser session does not expose navigator.gpu.",
    };
  }
  if (!observations.adapterAvailable) {
    return {
      kind: "browser-capability",
      missing: "WebGPU adapter",
      detail:
        "navigator.gpu is present, but WebGPU initialization failed with 'No WebGPU adapter available.' and the runtime fell back to Canvas2D.",
    };
  }
  if (!observations.deviceAvailable) {
    return {
      kind: "browser-capability",
      missing: "WebGPU device",
      detail: "A WebGPU adapter was requested, but the WebGPU device did not become ready.",
    };
  }
  if (state?.bodyFailed || !observations.wasmStarted) {
    return {
      kind: "browser-capability",
      missing: "Showcase wasm startup",
      detail: `Showcase did not start: status='${state?.statusText ?? ""}'.`,
    };
  }
  if (!observations.pageLoaded || !observations.statusRunning) {
    return {
      kind: "browser-capability",
      missing: "Showcase running status",
      detail: `Showcase did not report Running: status='${state?.statusText ?? ""}'.`,
    };
  }
  if (!observations.canvasCreated || !observations.canvasSized) {
    return {
      kind: "browser-capability",
      missing: "sized Showcase canvas",
      detail:
        "The Showcase did not expose a created, non-zero-sized canvas.",
    };
  }
  if (!observations.nonblankScreenshot) {
    return {
      kind: "browser-capability",
      missing: "nonblank Showcase screenshot",
      detail:
        "The browser screenshot did not meet the nonblank pixel threshold.",
    };
  }
  if (!observations.presentFrame) {
    return {
      kind: "browser-capability",
      missing: "first-frame runtime marker",
      detail: "No present_frame observation was produced after the resize probe.",
    };
  }
  return null;
};

const blockedManifest = error => {
  const identity = inferBrowserIdentity(productFor(options.browser, {}), "");
  const manifest = {
    schemaVersion: 1,
    mode: "web-browser-support-probe",
    generatedBy: "scripts/probe-web-browser-support.mjs",
    baseUrl: normalizeUrl(options.baseUrl),
    webdriverUrl: normalizeUrl(options.webdriverUrl),
    reproduceCommand,
    status: "blocked",
    browser: {
      family: identity.family === "unknown" ? options.browser : identity.family,
      engine: options.browser === "firefox" ? "gecko" : "webkit",
      product: options.browser === "firefox" ? "Mozilla Firefox" : "Safari",
      version: "unavailable",
      userAgent: "unavailable",
      presenterRoute: "unavailable",
    },
    observations: emptyObservations(),
    blocker: {
      kind: "host-prerequisite",
      missing: "WebDriver session",
      detail: error?.message || String(error),
    },
    consoleLog: "",
    screenshot: null,
    host: hostname(),
  };
  writeManifest(manifest);
  if (options.requirePassed) process.exit(1);
};

const run = async () => {
  const session = await webdriverFetch("/session", {
    method: "POST",
    body: { capabilities: capabilitiesFor(options.browser) },
    timeoutMs: Math.max(options.timeoutMs, 30000),
  });
  const sessionId = session.sessionId;
  const capabilities = session.capabilities ?? {};
  try {
    await webdriverFetch(`/session/${sessionId}/url`, {
      method: "POST",
      body: { url: targetUrl() },
      timeoutMs: Math.max(options.timeoutMs, 30000),
    });
    const deadline = Date.now() + options.timeoutMs;
    let state = await collectPageState(sessionId);
    while (Date.now() < deadline) {
      if (state.statusText === "Running" || state.bodyFailed) break;
      await sleep(250);
      state = await collectPageState(sessionId);
    }
    await sleep(500);
    let events = [];
    try {
      await installObservationProbe(sessionId);
      for (let attempt = 0; attempt < 20 && Date.now() < deadline; attempt += 1) {
        await sleep(250);
        events = await collectEvents(sessionId);
        if (maxPresentFrame(events) >= 1) break;
      }
    } catch (_) {
      events = [];
    }
    state = await collectPageState(sessionId);
    const screenshotBase64 = await webdriverFetch(`/session/${sessionId}/screenshot`);
    mkdirSync(dirname(screenshotPath), { recursive: true });
    writeFileSync(screenshotPath, Buffer.from(screenshotBase64, "base64"));
    const screenshot = {
      artifact: screenshotPath,
      ...summarizeScreenshot(screenshotBase64),
    };
    const signals = runtimeSignalsFromLog(state.logText || "");
    const observations = {
      pageLoaded: Boolean(state.title),
      navigatorGpu: state.navigatorGpu === true,
      adapterRequested: signals.adapterRequested,
      adapterAvailable:
        (signals.adapterRequested || signals.deviceRequested || signals.webGpuDeviceReady) &&
        !signals.adapterUnavailable,
      deviceRequested: signals.deviceRequested,
      deviceAvailable: signals.webGpuDeviceReady,
      wasmStarted: signals.wasmStarted,
      statusRunning: state.statusText === "Running",
      canvasCreated: state.canvas.count > 0,
      canvasSized: state.canvas.canvasWidth > 0 && state.canvas.canvasHeight > 0,
      nonblankScreenshot:
        screenshot.contentPixels >= 500 && screenshot.distinctColorBuckets >= 6,
      presentFrame: maxPresentFrame(events) >= 1,
    };
    const blocker = blockerFor(observations, state);
    const passed = blocker === null;
    const identity = inferBrowserIdentity(
      productFor(options.browser, capabilities),
      state.userAgent ?? capabilities.userAgent ?? "",
    );
    const manifest = {
      schemaVersion: 1,
      mode: "web-browser-support-probe",
      generatedBy: "scripts/probe-web-browser-support.mjs",
      baseUrl: normalizeUrl(options.baseUrl),
      webdriverUrl: normalizeUrl(options.webdriverUrl),
      reproduceCommand,
      status: passed ? "passed" : "blocked",
      browser: {
        family: identity.family === "unknown" ? options.browser : identity.family,
        engine: identity.engine === "unknown"
          ? (options.browser === "firefox" ? "gecko" : "webkit")
          : identity.engine,
        product: productFor(options.browser, capabilities),
        version: capabilities.browserVersion ?? "unknown",
        userAgent: state.userAgent ?? capabilities.userAgent ?? "unknown",
        presenterRoute: presenterRouteFromSignals(signals),
      },
      observations,
      blocker,
      runtimeSignals: signals,
      consoleLog: state.logText ?? "",
      screenshot,
      pages: {
        title: state.title,
        url: state.url,
        statusText: state.statusText,
        bodyFailed: state.bodyFailed,
        canvas: state.canvas,
      },
      webdriver: {
        sessionId,
        capabilities: {
          browserName: capabilities.browserName,
          browserVersion: capabilities.browserVersion,
          platformName: capabilities.platformName,
          userAgent: capabilities.userAgent,
          "moz:headless": capabilities["moz:headless"],
        },
      },
      firefoxPreferences: options.browser === "firefox"
        ? capabilitiesFor("firefox").alwaysMatch["moz:firefoxOptions"].prefs
        : undefined,
      firefoxEnvironment: options.browser === "firefox"
        ? capabilitiesFor("firefox").alwaysMatch["moz:firefoxOptions"].env
        : undefined,
      host: hostname(),
    };
    writeManifest(manifest);
    if (!passed) {
      console.error(`web browser support probe blocked: ${blocker.missing}`);
    }
    if (options.requirePassed && !passed) process.exit(1);
  } finally {
    try {
      await webdriverFetch(`/session/${sessionId}`, { method: "DELETE", timeoutMs: 5000 });
    } catch (_) {
      // The session may already be gone after a browser crash.
    }
  }
};

run().catch(error => {
  blockedManifest(error);
});
