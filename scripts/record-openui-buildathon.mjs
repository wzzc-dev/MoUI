#!/usr/bin/env node

/**
 * Records the OpenUI Buildathon demo against a live OpenAI-compatible model.
 *
 * The script starts the loopback SSE relay in-process, serves the Web wasm-gc
 * demo, types into the app's real text area, submits the prompt, and waits for
 * a model response that the app validates and renders. No canned response or
 * cached chunk list is used. The left source pane reads the app's extracted
 * OpenUI Lang content; the right pane is the live MoUI render tree.
 */

import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { createReadStream } from "node:fs";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { dirname, extname, join, normalize, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";

import { startOpenUiLiveRelay } from "./openui-live-relay.mjs";

const require = createRequire(import.meta.url);
const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(SCRIPT_DIR, "..");
const DEFAULT_MODEL = "nx/gpt-6.2-sol";
const DEFAULT_PROMPT =
  "Build a Q4 revenue cockpit with three metrics, Overview/Forecast tabs, a ticket table, email signup, and a Prioritize action.";
const DEFAULT_OUTPUT = join(
  ROOT,
  "artifacts",
  "openui-buildathon",
  "openui-buildathon-live-demo.mp4",
);
const DEFAULT_EVIDENCE = join(
  ROOT,
  "artifacts",
  "openui-buildathon",
  "live-request-evidence.json",
);
const WASM_PATH = join(
  ROOT,
  "_build",
  "wasm-gc",
  "debug",
  "build",
  "examples",
  "openui_demo",
  "web_wasm",
  "web_wasm.wasm",
);
const FRAME_WIDTH = 1440;
const FRAME_HEIGHT = 810;
const FPS = 30;
const PACING = Object.freeze({
  titleMilliseconds: 2800,
  afterTypingMilliseconds: 900,
  afterSubmitMilliseconds: 700,
  afterFirstChunkMilliseconds: 1000,
  afterCompleteMilliseconds: 1700,
  afterPrioritizeMilliseconds: 2200,
  afterForecastMilliseconds: 2400,
  beforeEndCardMilliseconds: 700,
  endCardMilliseconds: 4800,
});

const usage = () => {
  console.error(`Usage: node scripts/record-openui-buildathon.mjs [options]

Options:
  --out PATH          Output MP4 (default: ${DEFAULT_OUTPUT})
  --evidence PATH     Relay evidence JSON (default: ${DEFAULT_EVIDENCE})
  --model NAME        Model id (default: ${DEFAULT_MODEL})
  --endpoint URL      OpenAI-compatible chat completions endpoint
  --prompt TEXT       Prompt typed into the app
  --trim-start SEC    Drop browser warm-up seconds before the title card
  --trim-end SEC      Drop trailing seconds after the end card
  --keep-source       Keep the Playwright WebM beside the MP4
  --help              Show this help

Before running:
  moon build examples/openui_demo/web_wasm --target wasm-gc

Playwright is resolved from NODE_PATH, node_modules, or PLAYWRIGHT_MODULE.
`);
};

const parseArgs = argv => {
  const options = {
    output: DEFAULT_OUTPUT,
    evidencePath: DEFAULT_EVIDENCE,
    model: DEFAULT_MODEL,
    endpoint: undefined,
    prompt: DEFAULT_PROMPT,
    trimStart: 0.15,
    trimEnd: 0.15,
    keepSource: false,
  };
  for (let index = 0; index < argv.length; index += 1) {
    const argument = argv[index];
    if (argument === "--out") {
      options.output = resolve(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--evidence") {
      options.evidencePath = resolve(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--model") {
      options.model = argv[index + 1] ?? options.model;
      index += 1;
    } else if (argument === "--endpoint") {
      options.endpoint = argv[index + 1] ?? options.endpoint;
      index += 1;
    } else if (argument === "--prompt") {
      options.prompt = argv[index + 1] ?? options.prompt;
      index += 1;
    } else if (argument === "--trim-start") {
      options.trimStart = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--trim-end") {
      options.trimEnd = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--keep-source") {
      options.keepSource = true;
    } else if (argument === "--help" || argument === "-h") {
      usage();
      process.exit(0);
    } else {
      usage();
      throw new Error(`Unknown argument: ${argument}`);
    }
  }
  if (options.model.trim() === "") {
    throw new Error("--model must not be empty");
  }
  if (options.prompt.trim() === "") {
    throw new Error("--prompt must not be empty");
  }
  if (!Number.isFinite(options.trimStart) || options.trimStart < 0) {
    throw new Error("--trim-start must be a non-negative number");
  }
  if (!Number.isFinite(options.trimEnd) || options.trimEnd < 0) {
    throw new Error("--trim-end must be a non-negative number");
  }
  return options;
};

const loadPlaywright = () => {
  const candidates = [];
  if (process.env.PLAYWRIGHT_MODULE) {
    candidates.push(process.env.PLAYWRIGHT_MODULE);
  }
  candidates.push("playwright");
  candidates.push("/tmp/node_modules/playwright");
  candidates.push(join(ROOT, "node_modules", "playwright"));
  for (const candidate of candidates) {
    try {
      return require(candidate);
    } catch {
      // Try the next location.
    }
  }
  throw new Error(
    "Playwright is not installed. Set PLAYWRIGHT_MODULE or NODE_PATH to a directory containing the playwright package.",
  );
};

const MIME_TYPES = new Map([
  [".css", "text/css; charset=utf-8"],
  [".html", "text/html; charset=utf-8"],
  [".js", "text/javascript; charset=utf-8"],
  [".json", "application/json; charset=utf-8"],
  [".map", "application/json; charset=utf-8"],
  [".mjs", "text/javascript; charset=utf-8"],
  [".png", "image/png"],
  [".svg", "image/svg+xml"],
  [".wasm", "application/wasm"],
  [".woff2", "font/woff2"],
]);

const contentTypeFor = path =>
  MIME_TYPES.get(extname(path).toLowerCase()) ?? "application/octet-stream";

const sleep = milliseconds =>
  new Promise(resolveSleep => setTimeout(resolveSleep, milliseconds));

const sha256 = value =>
  createHash("sha256").update(value, "utf8").digest("hex");

const recordingPage = ({ appSrc, model }) => String.raw`<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>OpenUI Buildathon Live Recording</title>
    <style>
      :root {
        color-scheme: dark;
        --ink: #f4f7ff;
        --muted: #9aabc5;
        --line: rgba(159, 181, 219, 0.22);
        --panel: rgba(10, 20, 36, 0.86);
        --accent: #ffb86b;
        --accent-two: #7df9ff;
        --good: #b9ff66;
      }
      * { box-sizing: border-box; }
      html, body {
        width: 100%;
        height: 100%;
        margin: 0;
        overflow: hidden;
        background: #07101d;
        color: var(--ink);
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Segoe UI", system-ui, sans-serif;
      }
      #demo {
        position: absolute;
        inset: 0;
        width: ${FRAME_WIDTH}px;
        height: ${FRAME_HEIGHT}px;
        border: 0;
        background: #f6f7f9;
      }
      .title-card, .end-card {
        position: absolute;
        z-index: 20;
        inset: 0;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        padding: 64px 110px;
        background:
          radial-gradient(circle at 76% 28%, rgba(125, 249, 255, 0.16), transparent 31%),
          radial-gradient(circle at 20% 82%, rgba(255, 184, 107, 0.14), transparent 35%),
          linear-gradient(140deg, #06101f 0%, #0d1930 54%, #07101d 100%);
        transition: opacity 520ms ease, visibility 520ms ease;
        pointer-events: none;
      }
      .title-card::after, .end-card::after {
        content: "";
        position: absolute;
        inset: 34px;
        border: 1px solid rgba(151, 179, 218, 0.16);
        border-radius: 24px;
      }
      .title-card h1, .end-card h1 {
        position: relative;
        z-index: 1;
        margin: 0;
        font-size: 78px;
        line-height: 0.98;
        letter-spacing: -0.055em;
        text-align: center;
        text-wrap: balance;
      }
      .title-card h1 .accent, .end-card h1 .accent {
        color: var(--accent);
      }
      .title-card .track, .end-card .track {
        position: relative;
        z-index: 1;
        margin-bottom: 18px;
        color: var(--accent);
        font-size: 13px;
        font-weight: 750;
        letter-spacing: 0.16em;
        text-transform: uppercase;
      }
      .title-card .subhead {
        position: relative;
        z-index: 1;
        margin-top: 22px;
        color: #c5d4e9;
        font-size: 27px;
        letter-spacing: -0.025em;
      }
      .title-badges {
        position: relative;
        z-index: 1;
        display: flex;
        gap: 10px;
        margin-top: 32px;
      }
      .title-badges span {
        padding: 8px 13px;
        border: 1px solid rgba(151, 179, 218, 0.25);
        border-radius: 999px;
        color: #b6c6dd;
        font-size: 12px;
        letter-spacing: 0.07em;
        text-transform: uppercase;
      }
      .title-meta {
        position: relative;
        z-index: 1;
        margin-top: 28px;
        color: var(--good);
        font-family: "SFMono-Regular", ui-monospace, Menlo, Consolas, monospace;
        font-size: 14px;
        letter-spacing: 0.01em;
      }
      body[data-phase="split"] .title-card,
      body[data-phase="end"] .title-card {
        opacity: 0;
        visibility: hidden;
      }
      .end-card {
        align-items: flex-start;
        justify-content: center;
        padding-left: 98px;
        padding-right: 98px;
        opacity: 0;
        visibility: hidden;
      }
      body[data-phase="end"] .end-card {
        opacity: 1;
        visibility: visible;
      }
      .end-card .track { margin-bottom: 12px; }
      .end-card h1 {
        margin-top: 0;
        font-size: 54px;
        text-align: left;
      }
      .repo-url {
        position: relative;
        z-index: 1;
        margin: 18px 0 22px;
        color: var(--accent-two);
        font-family: "SFMono-Regular", ui-monospace, Menlo, Consolas, monospace;
        font-size: 30px;
        letter-spacing: -0.02em;
      }
      .command-stack {
        position: relative;
        z-index: 1;
        display: grid;
        width: 920px;
        max-width: 100%;
        gap: 9px;
      }
      .command-row {
        display: grid;
        grid-template-columns: 128px 1fr;
        align-items: center;
        gap: 16px;
        padding: 10px 15px;
        border: 1px solid rgba(151, 179, 218, 0.2);
        border-radius: 10px;
        background: rgba(10, 21, 38, 0.72);
      }
      .command-row .label {
        color: #8fa3bd;
        font-size: 10px;
        font-weight: 700;
        letter-spacing: 0.08em;
        text-transform: uppercase;
      }
      .command-row code {
        color: #eef4ff;
        font-family: "SFMono-Regular", ui-monospace, Menlo, Consolas, monospace;
        font-size: 15px;
        white-space: nowrap;
      }
      .live-proof {
        position: relative;
        z-index: 1;
        display: flex;
        flex-wrap: wrap;
        gap: 10px;
        margin-top: 18px;
      }
      .live-proof span {
        padding: 7px 10px;
        border: 1px solid rgba(185, 255, 102, 0.3);
        border-radius: 999px;
        color: var(--good);
        font-family: "SFMono-Regular", ui-monospace, Menlo, Consolas, monospace;
        font-size: 12px;
      }
      .end-note {
        position: relative;
        z-index: 1;
        margin-top: 14px;
        color: #aebfd8;
        font-size: 13px;
        line-height: 1.45;
      }
      #cursor, #click-ring {
        position: absolute;
        z-index: 40;
        left: 0;
        top: 0;
        pointer-events: none;
      }
      #cursor {
        width: 18px;
        height: 18px;
        margin-left: -9px;
        margin-top: -9px;
        border: 2px solid #07101d;
        border-radius: 50%;
        background: var(--accent);
        box-shadow: 0 0 0 3px rgba(255, 248, 236, 0.9), 0 2px 12px rgba(0, 0, 0, 0.28);
        opacity: 0.95;
        transition: transform 300ms cubic-bezier(.22,.8,.25,1);
      }
      #click-ring {
        width: 34px;
        height: 34px;
        margin-left: -17px;
        margin-top: -17px;
        border: 2px solid rgba(255, 184, 107, 0.95);
        border-radius: 50%;
        opacity: 0;
      }
      body:not([data-phase="split"]) #cursor,
      body:not([data-phase="split"]) #click-ring {
        opacity: 0;
      }
      #click-ring.pulse { animation: click-pulse 520ms ease-out; }
      @keyframes click-pulse {
        0% { opacity: 0.9; transform: scale(0.45); }
        100% { opacity: 0; transform: scale(1.55); }
      }
    </style>
  </head>
  <body data-phase="title">
    <iframe id="demo" title="MoUI OpenUI Lang live demo"></iframe>
    <section class="title-card">
      <div class="track">OpenUI Buildathon · Renderer track</div>
      <h1>OpenUI Lang <span class="accent">→</span> MoUI</h1>
      <div class="subhead">One real model response, streamed and rendered live</div>
      <div class="title-badges">
        <span>editable prompt</span>
        <span>real SSE request</span>
        <span>interactive renderer</span>
      </div>
      <div class="title-meta" id="title-model"></div>
    </section>
    <section class="end-card">
      <div class="track">OpenUI Buildathon · Renderer track</div>
      <h1>Repository and run path</h1>
      <div class="repo-url">https://github.com/wzzc-dev/MoUI</div>
      <div class="command-stack">
        <div class="command-row">
          <span class="label">Install addon</span>
          <code>moon add wzzc-dev/moui_openui</code>
        </div>
        <div class="command-row">
          <span class="label">Build demo</span>
          <code>moon build examples/openui_demo/web_wasm --target wasm-gc</code>
        </div>
        <div class="command-row">
          <span class="label">Live relay</span>
          <code>node scripts/openui-live-relay.mjs</code>
        </div>
        <div class="command-row">
          <span class="label">Record</span>
          <code>node scripts/record-openui-buildathon.mjs</code>
        </div>
      </div>
      <div class="live-proof">
        <span id="end-model"></span>
        <span id="end-chunks"></span>
        <span>validation: valid</span>
      </div>
      <div class="end-note" id="end-endpoint"></div>
      <div class="end-note">
        Demo: examples/openui_demo · deterministic tests remain · local artifact only · no API key embedded
      </div>
    </section>
    <div id="cursor"></div>
    <div id="click-ring"></div>
    <script>
      const demo = document.querySelector("#demo");
      const cursor = document.querySelector("#cursor");
      const clickRing = document.querySelector("#click-ring");
      const model = ${JSON.stringify(model)};
      demo.src = ${JSON.stringify(appSrc)};
      document.querySelector("#title-model").textContent =
        "Model " + model + " · no canned response";
      document.querySelector("#end-model").textContent = "model: " + model;
      window.recordingUI = {
        ready: true,
        setPhase(phase) {
          document.body.dataset.phase = phase;
        },
        movePointer(pointX, pointY) {
          const transform = "translate(" + pointX + "px, " + pointY + "px)";
          cursor.style.transform = transform;
          clickRing.style.transform = transform;
        },
        pulseClick() {
          clickRing.classList.remove("pulse");
          void clickRing.offsetWidth;
          clickRing.classList.add("pulse");
        },
        setSummary(summary) {
          document.querySelector("#end-model").textContent =
            "model: " + summary.model;
          document.querySelector("#end-chunks").textContent =
            summary.chunks + " streamed SSE chunks · request " +
            summary.requestId.slice(0, 8);
          document.querySelector("#end-endpoint").textContent =
            "Endpoint: " + summary.endpoint;
        },
      };
    </script>
  </body>
</html>`;

const makeStaticServer = ({ relay, model }) => {
  const appParameters = new URLSearchParams({
    stream_url: relay.url,
    model,
    autostart: "0",
    validation: "demo",
    layout: "recording",
    width: String(FRAME_WIDTH),
    height: String(FRAME_HEIGHT),
  });
  const appSrc = `/examples/openui_demo/web_wasm/index.html?${appParameters}`;
  const wrapper = recordingPage({ appSrc, model });
  return createServer((request, response) => {
    const requestUrl = new URL(request.url ?? "/", "http://127.0.0.1");
    if (requestUrl.pathname === "/__openui_buildathon_live_recording.html") {
      response.writeHead(200, {
        "cache-control": "no-store",
        "content-type": "text/html; charset=utf-8",
      });
      response.end(wrapper);
      return;
    }
    if (requestUrl.pathname === "/favicon.ico") {
      response.writeHead(204, { "cache-control": "no-store" });
      response.end();
      return;
    }
    let pathname;
    try {
      pathname = decodeURIComponent(requestUrl.pathname);
    } catch {
      response.writeHead(400).end("bad request");
      return;
    }
    const filePath = normalize(join(ROOT, pathname));
    if (filePath !== ROOT && !filePath.startsWith(ROOT + sep)) {
      response.writeHead(403).end("forbidden");
      return;
    }
    if (!existsSync(filePath) || !statSync(filePath).isFile()) {
      response.writeHead(404).end("not found");
      return;
    }
    response.writeHead(200, {
      "cache-control": "no-store",
      "content-type": contentTypeFor(filePath),
    });
    createReadStream(filePath).pipe(response);
  });
};

const waitForAppFrame = async (page, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const frame = page
      .frames()
      .find(candidate =>
        candidate.url().includes("/examples/openui_demo/web_wasm/index.html"),
      );
    if (frame) {
      return frame;
    }
    await sleep(100);
  }
  throw new Error("Timed out waiting for the OpenUI demo iframe");
};

const recordObservation = (observation, trace, startedAt) => {
  if (!observation) {
    return;
  }
  const now = Date.now();
  const previous = trace[trace.length - 1];
  const phaseChanged = !previous || previous.phase !== observation.phase;
  const sampleDue = !previous || now - previous.recordedAt >= 1000;
  if (!phaseChanged && !sampleDue) {
    return;
  }
  trace.push({
    recordedAt: now,
    elapsedMs: now - startedAt,
    phase: observation.phase,
    status: observation.status,
    chunks: observation.chunks,
    chars: observation.chars,
    validation: observation.validation,
    tab: observation.tab,
    priority: observation.priority,
  });
};

const readObservation = frame =>
  frame.evaluate(() => globalThis.__mouiOpenUiLiveObservation ?? null);

const movePointer = async (page, locator) => {
  await locator.waitFor({ state: "visible", timeout: 15000 });
  const box = await locator.boundingBox();
  if (!box) {
    throw new Error("Could not read the semantic control bounds");
  }
  const pointX = box.x + box.width / 2;
  const pointY = box.y + box.height / 2;
  await page.evaluate(
    ({ x, y }) => window.recordingUI.movePointer(x, y),
    { x: pointX, y: pointY },
  );
  return { x: pointX, y: pointY, box };
};

const clickSemanticControl = async (page, locator, holdMilliseconds = 700) => {
  const point = await movePointer(page, locator);
  await sleep(holdMilliseconds);
  await page.evaluate(() => window.recordingUI.pulseClick());
  await page.mouse.click(point.x, point.y);
  return point;
};

const waitForRelayRecord = async (relay, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const records = relay.evidence();
    const complete = records.findLast(record => record.terminal === "complete");
    if (complete) {
      return complete;
    }
    await sleep(150);
  }
  throw new Error("Timed out waiting for completed relay evidence");
};

const transcodeVideo = ({ input, output, trimStart, trimEnd }) => {
  const probe = spawnSync(
    "ffprobe",
    [
      "-v",
      "error",
      "-show_entries",
      "format=duration",
      "-of",
      "default=noprint_wrappers=1:nokey=1",
      input,
    ],
    { encoding: "utf8" },
  );
  if (probe.status !== 0) {
    throw new Error(`ffprobe failed: ${probe.stderr}`);
  }
  const sourceDuration = Number(probe.stdout.trim());
  if (
    !Number.isFinite(sourceDuration) ||
    sourceDuration <= trimStart + trimEnd
  ) {
    throw new Error(
      `Recorded video is too short: ${probe.stdout.trim()} seconds`,
    );
  }
  const targetDuration = sourceDuration - trimStart - trimEnd;
  const result = spawnSync(
    "ffmpeg",
    [
      "-y",
      "-ss",
      trimStart.toFixed(3),
      "-i",
      input,
      "-t",
      targetDuration.toFixed(3),
      "-vf",
      `fps=${FPS},scale=${FRAME_WIDTH}:${FRAME_HEIGHT}:flags=lanczos,setsar=1`,
      "-frames:v",
      String(Math.round(targetDuration * FPS)),
      "-c:v",
      "libx264",
      "-preset",
      "slow",
      "-crf",
      "18",
      "-pix_fmt",
      "yuv420p",
      "-movflags",
      "+faststart",
      "-an",
      output,
    ],
    { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  if (result.status !== 0) {
    throw new Error(`ffmpeg failed: ${result.stderr}`);
  }
  return { sourceDuration, targetDuration };
};

const probeVideo = path => {
  const result = spawnSync(
    "ffprobe",
    [
      "-v",
      "error",
      "-show_entries",
      "format=duration,size,bit_rate:stream=codec_name,width,height,r_frame_rate",
      "-of",
      "json",
      path,
    ],
    { encoding: "utf8" },
  );
  if (result.status !== 0) {
    throw new Error(`ffprobe metadata failed: ${result.stderr}`);
  }
  return JSON.parse(result.stdout);
};

const main = async () => {
  const options = parseArgs(process.argv.slice(2));
  if (!existsSync(WASM_PATH)) {
    throw new Error(
      `Missing ${WASM_PATH}. Run: moon build examples/openui_demo/web_wasm --target wasm-gc`,
    );
  }
  if (!existsSync(join(ROOT, "moui_web_renderer", "runtime.js"))) {
    throw new Error("Missing moui_web_renderer/runtime.js");
  }
  const { chromium } = loadPlaywright();
  const outputDir = dirname(options.output);
  const videoDir = join(outputDir, ".playwright-live-video");
  mkdirSync(outputDir, { recursive: true });
  rmSync(videoDir, { recursive: true, force: true });
  mkdirSync(videoDir, { recursive: true });
  rmSync(options.evidencePath, { recursive: true, force: true });

  const relay = await startOpenUiLiveRelay({
    endpoint: options.endpoint,
    model: options.model,
    evidencePath: options.evidencePath,
  });
  const healthResponse = await fetch(relay.healthUrl);
  if (!healthResponse.ok) {
    throw new Error(`Relay health failed: HTTP ${healthResponse.status}`);
  }
  const health = await healthResponse.json();
  const endpoint = health.endpoint;
  const server = makeStaticServer({
    relay,
    model: options.model,
  });
  await new Promise((resolveListen, rejectListen) => {
    server.once("error", rejectListen);
    server.listen(0, "127.0.0.1", resolveListen);
  });
  const port = server.address().port;
  const browser = await chromium.launch({
    headless: false,
    args: [
      "--enable-unsafe-webgpu",
      "--enable-features=Metal",
      "--disable-features=CalculateNativeWinOcclusion",
      "--hide-scrollbars",
      "--force-color-profile=srgb",
      `--window-size=${FRAME_WIDTH + 60},${FRAME_HEIGHT + 140}`,
    ],
  });
  const context = await browser.newContext({
    viewport: { width: FRAME_WIDTH, height: FRAME_HEIGHT },
    screen: { width: FRAME_WIDTH, height: FRAME_HEIGHT },
    deviceScaleFactor: 1,
    recordVideo: {
      dir: videoDir,
      size: { width: FRAME_WIDTH, height: FRAME_HEIGHT },
    },
  });
  const page = await context.newPage();
  const trace = [];
  const startedAt = Date.now();
  const consoleMessages = [];
  const failedResponses = [];
  page.on("console", message => {
    if (message.type() === "error" || message.type() === "warning") {
      consoleMessages.push({
        type: message.type(),
        text: message.text(),
      });
    }
  });
  page.on("pageerror", error => {
    consoleMessages.push({
      type: "pageerror",
      text: error.stack || String(error),
    });
  });
  page.on("response", response => {
    if (response.status() >= 400) {
      failedResponses.push({
        status: response.status(),
        url: response.url(),
      });
    }
  });

  let video;
  let appFrame;
  let finalObservation;
  let finalRecord;
  try {
    await page.goto(
      `http://127.0.0.1:${port}/__openui_buildathon_live_recording.html`,
      { waitUntil: "domcontentloaded" },
    );
    await page.waitForFunction(() => window.recordingUI?.ready === true, null, {
      timeout: 10000,
    });
    appFrame = await waitForAppFrame(page);
    await appFrame.waitForFunction(
      () => globalThis.__mouiOpenUiLiveObservation?.phase === "editing",
      null,
      { timeout: 90000 },
    );
    recordObservation(await readObservation(appFrame), trace, startedAt);
    await sleep(PACING.titleMilliseconds);

    await page.evaluate(() => window.recordingUI.setPhase("split"));
    await sleep(850);
    const textbox = appFrame
      .locator('.moui-semantics-layer [role="textbox"]')
      .first();
    await clickSemanticControl(page, textbox, 550);
    const promptTypingStartedAt = Date.now();
    trace.push({
      recordedAt: promptTypingStartedAt,
      elapsedMs: promptTypingStartedAt - startedAt,
      phase: "recording",
      status: "typing prompt",
      chunks: 0,
      chars: 0,
      validation: "pending",
      tab: "",
      priority: "",
    });
    await page.keyboard.type(options.prompt, { delay: 55 });
    await sleep(PACING.afterTypingMilliseconds);
    const typedObservation = await readObservation(appFrame);
    if (typedObservation?.prompt !== options.prompt) {
      throw new Error(
        "Typed prompt did not reach the app's editable text area",
      );
    }
    await page.screenshot({
      path: join(outputDir, "live-recording-typed.png"),
    });

    const sendButton = appFrame.getByRole("button", {
      name: "Send",
      exact: true,
    });
    await clickSemanticControl(page, sendButton, 800);
    const submittedAt = Date.now();
    await appFrame.waitForFunction(
      () => globalThis.__mouiOpenUiLiveObservation?.phase === "sending",
      null,
      { timeout: 15000 },
    );
    recordObservation(await readObservation(appFrame), trace, startedAt);
    await sleep(PACING.afterSubmitMilliseconds);
    await page.screenshot({
      path: join(outputDir, "live-recording-sending.png"),
    });

    await appFrame.waitForFunction(
      () => {
        const phase = globalThis.__mouiOpenUiLiveObservation?.phase;
        return phase === "receiving" || phase === "complete" || phase === "failed";
      },
      null,
      { timeout: 120000 },
    );
    await sleep(PACING.afterFirstChunkMilliseconds);
    await page.screenshot({
      path: join(outputDir, "live-recording-streaming-1.png"),
    });
    recordObservation(await readObservation(appFrame), trace, startedAt);

    let streamStartedAt = Date.now();
    let captureTwoDone = false;
    let captureThreeDone = false;
    const terminalDeadline = Date.now() + 180000;
    while (Date.now() < terminalDeadline) {
      finalObservation = await readObservation(appFrame);
      recordObservation(finalObservation, trace, startedAt);
      if (
        !captureTwoDone &&
        finalObservation?.phase === "receiving" &&
        Date.now() - streamStartedAt >= 2500
      ) {
        captureTwoDone = true;
        await page.screenshot({
          path: join(outputDir, "live-recording-streaming-2.png"),
        });
      }
      if (
        !captureThreeDone &&
        finalObservation?.phase === "receiving" &&
        Date.now() - streamStartedAt >= 5200
      ) {
        captureThreeDone = true;
        await page.screenshot({
          path: join(outputDir, "live-recording-streaming-3.png"),
        });
      }
      if (
        finalObservation?.phase === "complete" ||
        finalObservation?.phase === "failed"
      ) {
        break;
      }
      await sleep(180);
    }
    if (!finalObservation) {
      throw new Error("No live observation was available after submission");
    }
    if (finalObservation.phase !== "complete") {
      throw new Error(
        `Live model request ended in ${finalObservation.phase}: ${finalObservation.status}`,
      );
    }
    if (finalObservation.validation !== "valid" || finalObservation.done !== true) {
      throw new Error(
        `Model output did not validate: ${finalObservation.validation}`,
      );
    }
    if (
      !Number.isFinite(finalObservation.chunks) ||
      finalObservation.chunks <= 0 ||
      finalObservation.chars <= 0
    ) {
      throw new Error("The live model response had no streamed chunks");
    }
    if (
      typeof finalObservation.content !== "string" ||
      !finalObservation.content.includes("root = ")
    ) {
      throw new Error("The app did not expose extracted OpenUI Lang source");
    }

    await appFrame.waitForFunction(
      () => {
        const layer = document.querySelector(".moui-semantics-layer");
        const text = layer?.innerText ?? "";
        return (
          text.includes("Live model request") &&
          text.includes("OpenUI Lang source from the real stream") &&
          text.includes("Rendered by MoUI")
        );
      },
      null,
      { timeout: 15000 },
    );
    await page.screenshot({
      path: join(outputDir, "live-recording-complete.png"),
    });
    finalRecord = await waitForRelayRecord(relay);
    const primaryRecord = relay
      .evidence()
      .find(record => record.userMessage === options.prompt);
    if (!primaryRecord) {
      throw new Error("Relay evidence did not contain the typed prompt request");
    }
    if (!primaryRecord.attempts.some(attempt => attempt.status === 200)) {
      throw new Error("The typed prompt never received an HTTP 200 model stream");
    }
    if (finalRecord.model !== options.model) {
      throw new Error(
        `Relay used ${finalRecord.model}, expected ${options.model}`,
      );
    }
    if (
      finalRecord.streamedChunks <= 0 ||
      finalRecord.contentChars <= 0 ||
      typeof finalRecord.responseText !== "string"
    ) {
      throw new Error("Relay evidence contains no streamed model content");
    }
    if (
      finalRecord.contentSha256 !== sha256(finalRecord.responseText)
    ) {
      throw new Error("Relay evidence content hash is inconsistent");
    }
    if (
      !finalRecord.responseText.includes(finalObservation.content.trim())
    ) {
      throw new Error(
        "Rendered source is not contained in the relayed model response",
      );
    }
    if (
      JSON.stringify(finalRecord).toLowerCase().includes("authorization")
    ) {
      throw new Error("Relay evidence unexpectedly contains authorization data");
    }
    await sleep(PACING.afterCompleteMilliseconds);
    await page.screenshot({
      path: join(outputDir, "live-recording-validation.png"),
    });

    const prioritize = appFrame.getByRole("button", {
      name: "Prioritize",
      exact: true,
    });
    await clickSemanticControl(page, prioritize, 900);
    await appFrame.waitForFunction(
      () => globalThis.__mouiOpenUiLiveObservation?.priority === "high",
      null,
      { timeout: 10000 },
    );
    finalObservation = await readObservation(appFrame);
    recordObservation(finalObservation, trace, startedAt);
    await page.screenshot({
      path: join(outputDir, "live-recording-prioritize.png"),
    });
    await sleep(PACING.afterPrioritizeMilliseconds);

    const forecast = appFrame.locator(
      '.moui-semantics-layer [role="tab"][aria-label="Forecast"]',
    ).first();
    await clickSemanticControl(page, forecast, 900);
    await appFrame.waitForFunction(
      () => globalThis.__mouiOpenUiLiveObservation?.tab === "forecast",
      null,
      { timeout: 10000 },
    );
    finalObservation = await readObservation(appFrame);
    recordObservation(finalObservation, trace, startedAt);
    await page.screenshot({
      path: join(outputDir, "live-recording-forecast.png"),
    });
    await sleep(PACING.afterForecastMilliseconds);
    await sleep(PACING.beforeEndCardMilliseconds);

    await page.evaluate(
      summary => window.recordingUI.setSummary(summary),
      {
        model: finalRecord.model,
        endpoint,
        chunks: finalRecord.streamedChunks,
        requestId: finalRecord.requestId,
      },
    );
    await page.evaluate(() => window.recordingUI.setPhase("end"));
    const endCardStartedAt = Date.now();
    trace.push({
      recordedAt: endCardStartedAt,
      elapsedMs: endCardStartedAt - startedAt,
      phase: "recording",
      status: "end card",
      chunks: finalObservation?.chunks ?? 0,
      chars: finalObservation?.chars ?? 0,
      validation: finalObservation?.validation ?? "valid",
      tab: finalObservation?.tab ?? "",
      priority: finalObservation?.priority ?? "",
    });
    await sleep(1150);
    await page.screenshot({
      path: join(outputDir, "live-recording-end.png"),
    });
    await sleep(PACING.endCardMilliseconds);

    const observationEvidence = {
      schemaVersion: 1,
      recordedAt: new Date().toISOString(),
      model: options.model,
      endpoint,
      prompt: options.prompt,
      submittedAt: new Date(submittedAt).toISOString(),
      trace,
      app: {
        phase: finalObservation?.phase,
        status: finalObservation?.status,
        validation: finalObservation?.validation,
        chunks: finalObservation?.chunks,
        chars: finalObservation?.chars,
        tab: finalObservation?.tab,
        priority: finalObservation?.priority,
        sourceSha256:
          typeof finalObservation?.content === "string"
            ? sha256(finalObservation.content)
            : null,
        sourcePreview:
          typeof finalObservation?.content === "string"
            ? finalObservation.content.slice(0, 500)
            : "",
      },
      requests: relay.evidence().map(record => ({
        requestId: record.requestId,
        model: record.model,
        upstreamModel: record.upstreamModel,
        endpoint: record.endpoint,
        terminal: record.terminal,
        latencyMs: record.latencyMs,
        attempts: record.attempts.map(attempt => ({
          attempt: attempt.attempt,
          status: attempt.status,
          latencyMs: attempt.latencyMs,
          chunks: attempt.chunks,
          chars: attempt.chars,
          error: attempt.error,
        })),
        streamedChunks: record.streamedChunks,
        contentChars: record.contentChars,
        contentSha256: record.contentSha256,
        userMessageChars: record.userMessageChars,
      })),
      consoleMessages,
      failedResponses,
    };
    writeFileSync(
      join(outputDir, "live-recording-evidence.json"),
      JSON.stringify(observationEvidence, null, 2) + "\n",
    );
  } finally {
    video = page.video();
    await page.close().catch(() => {});
    await context.close().catch(() => {});
    await browser.close().catch(() => {});
    await new Promise(resolveClose => server.close(resolveClose));
    await relay.close().catch(() => {});
  }

  const videoPath = video ? await video.path().catch(() => "") : "";
  const recorded = videoPath && existsSync(videoPath)
    ? videoPath
    : readdirSync(videoDir)
        .filter(name => name.endsWith(".webm"))
        .map(name => join(videoDir, name))
        .sort((left, right) => statSync(right).mtimeMs - statSync(left).mtimeMs)[0];
  if (!recorded) {
    throw new Error(`No Playwright video found in ${videoDir}`);
  }
  if (options.keepSource) {
    const sourcePath = join(outputDir, "openui-buildathon-live-source.webm");
    mkdirSync(dirname(sourcePath), { recursive: true });
    rmSync(sourcePath, { force: true });
    writeFileSync(sourcePath, readFileSync(recorded));
  }
  const transcribed = transcodeVideo({
    input: recorded,
    output: options.output,
    trimStart: options.trimStart,
    trimEnd: options.trimEnd,
  });
  const metadata = probeVideo(options.output);
  const result = {
    output: options.output,
    sourceVideo: recorded,
    sourceDurationSeconds: Number(transcribed.sourceDuration.toFixed(3)),
    durationSeconds: Number(transcribed.targetDuration.toFixed(3)),
    model: options.model,
    endpoint: finalRecord?.endpoint ?? null,
    requestId: finalRecord?.requestId ?? null,
    evidence: options.evidencePath,
    ffprobe: metadata,
  };
  console.log(JSON.stringify(result, null, 2));
  if (!options.keepSource) {
    rmSync(videoDir, { recursive: true, force: true });
  }
};

main().catch(error => {
  console.error(error.stack || String(error));
  process.exitCode = 1;
});
