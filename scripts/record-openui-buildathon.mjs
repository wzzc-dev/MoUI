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
import { createRequire } from "node:module";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";

import { startOpenUiLiveRelay } from "./openui-live-relay.mjs";
import {
  FRAME_HEIGHT,
  FRAME_WIDTH,
  makeStaticServer,
} from "./openui-buildathon-recording-page.mjs";

const require = createRequire(import.meta.url);
const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(SCRIPT_DIR, "..");
const DEFAULT_MODEL = "group/deepseek-v4.1-flash-1017-local";
const DEFAULT_PROMPT =
  "Build a Q4 revenue cockpit with three metrics, Overview/Forecast tabs, a ticket table, email signup, and a Prioritize action.";
const DEFAULT_FOLLOW_UP_PROMPT =
  "Revise the same Q4 revenue cockpit: retitle the header to exactly \"Q4 Revenue Command Center\", add a BarChart of quarterly revenue, and keep the three metrics, Overview/Forecast tabs, ticket table, email signup, Prioritize action, and priority footer. Output the complete replacement program.";
const DEFAULT_FINAL_PROMPT =
  "Now add a Reset priority button that sets $priority back to \"normal\", keep every required component, and output the complete replacement program.";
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
const FPS = 30;
const TYPING_DELAY_MILLISECONDS = 85;
const PACING = Object.freeze({
  titleMilliseconds: 3000,
  afterTypingMilliseconds: 1100,
  afterSubmitMilliseconds: 900,
  afterFirstChunkMilliseconds: 1200,
  afterCompleteMilliseconds: 2200,
  afterPrioritizeMilliseconds: 2400,
  afterForecastMilliseconds: 2400,
  afterFollowUpCompleteMilliseconds: 2200,
  afterResetMilliseconds: 2400,
  afterFinalCompleteMilliseconds: 2600,
  sourceReviewMilliseconds: 10500,
  beforeEndCardMilliseconds: 800,
  endCardMilliseconds: 6000,
});

const usage = () => {
  console.error(`Usage: node scripts/record-openui-buildathon.mjs [options]

Options:
  --out PATH          Output MP4 (default: ${DEFAULT_OUTPUT})
  --evidence PATH     Relay evidence JSON (default: ${DEFAULT_EVIDENCE})
  --model NAME        Model id (default: ${DEFAULT_MODEL})
  --endpoint URL      OpenAI-compatible chat completions endpoint
  --prompt TEXT       First prompt typed into the app
  --prompt2 TEXT      Follow-up prompt typed after the first interactions
  --prompt3 TEXT      Final prompt typed after the follow-up interactions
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
    prompt2: DEFAULT_FOLLOW_UP_PROMPT,
    prompt3: DEFAULT_FINAL_PROMPT,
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
    } else if (argument === "--prompt2") {
      options.prompt2 = argv[index + 1] ?? options.prompt2;
      index += 1;
    } else if (argument === "--prompt3") {
      options.prompt3 = argv[index + 1] ?? options.prompt3;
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
  if (options.prompt2.trim() === "") {
    throw new Error("--prompt2 must not be empty");
  }
  if (options.prompt3.trim() === "") {
    throw new Error("--prompt3 must not be empty");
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

const sleep = milliseconds =>
  new Promise(resolveSleep => setTimeout(resolveSleep, milliseconds));

const sha256 = value =>
  createHash("sha256").update(value, "utf8").digest("hex");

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

const recordObservation = (observation, trace, startedAt, turn = 1) => {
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
    turn,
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

const waitForTurnRecord = async (
  relay,
  { prompt, content, timeout = 30000 },
) => {
  const deadline = Date.now() + timeout;
  const trimmedContent =
    typeof content === "string" ? content.trim() : "";
  while (Date.now() < deadline) {
    const records = relay.evidence();
    const primary = records.findLast(
      record => record.userMessage === prompt,
    );
    const final = records.findLast(
      record =>
        record.terminal === "complete" &&
        trimmedContent !== "" &&
        record.responseText.includes(trimmedContent),
    );
    if (
      primary?.attempts.some(attempt => attempt.status === 200) &&
      final
    ) {
      return { primary, final };
    }
    await sleep(150);
  }
  throw new Error(`Timed out waiting for live turn evidence: ${prompt}`);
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
  let firstSubmittedAt = null;
  let totalChunks = 0;
  const turnEvidence = [];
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
    recordObservation(await readObservation(appFrame), trace, startedAt, 1);
    await sleep(PACING.titleMilliseconds);

    await page.evaluate(() => window.recordingUI.setPhase("split"));
    await sleep(850);
    const textbox = appFrame
      .locator('.moui-semantics-layer [role="textbox"]')
      .first();
    const pushTraceEvent = (phase, status, turn, observation = null) => {
      const now = Date.now();
      trace.push({
        recordedAt: now,
        elapsedMs: now - startedAt,
        phase,
        status,
        turn,
        chunks: observation?.chunks ?? 0,
        chars: observation?.chars ?? 0,
        validation: observation?.validation ?? "pending",
        tab: observation?.tab ?? "",
        priority: observation?.priority ?? "",
      });
    };
    const readLive = async turn => {
      const observation = await readObservation(appFrame);
      recordObservation(observation, trace, startedAt, turn);
      return observation;
    };
    const typePrompt = async ({
      turn,
      prompt,
      clear,
      screenshot,
    }) => {
      await clickSemanticControl(page, textbox, 550);
      if (clear) {
        // The Web host owns a hidden native textarea. Cmd+A is deliberately
        // not forwarded through the canvas shortcut path, so use the
        // semantics-layer textarea's real input channel to empty it, then
        // type the replacement with trusted keyboard events. This keeps the
        // prompt edits genuine while avoiding a fragile select-all shortcut.
        await textbox.fill("");
        await appFrame.waitForFunction(
          () => globalThis.__mouiOpenUiLiveObservation?.prompt === "",
          null,
          { timeout: 10000 },
        );
        // Re-focus the canvas-owned native text input before trusted typing;
        // the semantics textarea's fill path does not carry Space characters.
        await clickSemanticControl(page, textbox, 120);
      }
      pushTraceEvent("recording", `typing prompt ${turn}`, turn);
      await page.keyboard.type(prompt, { delay: TYPING_DELAY_MILLISECONDS });
      await sleep(PACING.afterTypingMilliseconds);
      const typedObservation = await readLive(turn);
      if (typedObservation?.prompt !== prompt) {
        const actual =
          typeof typedObservation?.prompt === "string"
            ? typedObservation.prompt
            : "";
        throw new Error(
          `Typed prompt ${turn} did not reach the app's editable text area ` +
            `(expected ${prompt.length} chars, got ${actual.length})`,
        );
      }
      await page.screenshot({
        path: join(outputDir, screenshot),
      });
    };
    const verifyTurn = async ({
      turn,
      prompt,
      submittedAt,
      observation,
    }) => {
      const { primary, final } = await waitForTurnRecord(relay, {
        prompt,
        content: observation.content,
        timeout: 60000,
      });
      if (!primary.attempts.some(attempt => attempt.status === 200)) {
        throw new Error(
          `Turn ${turn} never received an HTTP 200 model stream`,
        );
      }
      if (final.model !== options.model) {
        throw new Error(
          `Turn ${turn} used ${final.model}, expected ${options.model}`,
        );
      }
      if (
        final.streamedChunks <= 0 ||
        final.contentChars <= 0 ||
        typeof final.responseText !== "string"
      ) {
        throw new Error(`Turn ${turn} has no streamed model content`);
      }
      if (final.contentSha256 !== sha256(final.responseText)) {
        throw new Error(`Turn ${turn} content hash is inconsistent`);
      }
      if (!final.responseText.includes(observation.content.trim())) {
        throw new Error(
          `Turn ${turn} rendered source is not contained in the relayed response`,
        );
      }
      if (JSON.stringify(final).toLowerCase().includes("authorization")) {
        throw new Error(
          `Turn ${turn} relay evidence contains authorization data`,
        );
      }
      turnEvidence.push({
        turn,
        prompt,
        submittedAt: new Date(submittedAt).toISOString(),
        completedAt: new Date().toISOString(),
        phase: observation.phase,
        status: observation.status,
        validation: observation.validation,
        chunks: observation.chunks,
        chars: observation.chars,
        tab: observation.tab,
        priority: observation.priority,
        sourceSha256: sha256(observation.content),
        sourcePreview: observation.content.slice(0, 500),
        promptRequestId: primary.requestId,
        requestId: final.requestId,
        latencyMs: final.latencyMs,
        streamedChunks: final.streamedChunks,
        contentChars: final.contentChars,
        contentSha256: final.contentSha256,
      });
      totalChunks += final.streamedChunks;
      return final;
    };
    const captureTurn = async ({
      turn,
      prompt,
      afterCompleteMilliseconds,
    }) => {
      const prefix = turn === 1 ? "live-recording" : `live-recording-${turn}`;
      const send = appFrame.getByRole("button", {
        name: "Send",
        exact: true,
      });
      await clickSemanticControl(page, send, 900);
      const submittedAt = Date.now();
      firstSubmittedAt ??= submittedAt;
      pushTraceEvent("sending", `sending request ${turn}`, turn);
      await appFrame.waitForFunction(
        () => {
          const phase = globalThis.__mouiOpenUiLiveObservation?.phase;
          return (
            phase === "sending" ||
            phase === "receiving" ||
            phase === "complete" ||
            phase === "failed"
          );
        },
        null,
        { timeout: 15000 },
      );
      await readLive(turn);
      await sleep(PACING.afterSubmitMilliseconds);
      await page.screenshot({
        path: join(outputDir, `${prefix}-sending.png`),
      });

      await appFrame.waitForFunction(
        () => {
          const phase = globalThis.__mouiOpenUiLiveObservation?.phase;
          return (
            phase === "receiving" ||
            phase === "complete" ||
            phase === "failed"
          );
        },
        null,
        { timeout: 120000 },
      );
      await sleep(PACING.afterFirstChunkMilliseconds);
      let observation = await readLive(turn);
      await page.screenshot({
        path: join(outputDir, `${prefix}-streaming-1.png`),
      });

      const streamStartedAt = Date.now();
      let secondCaptureDone = false;
      const terminalDeadline = Date.now() + 180000;
      while (Date.now() < terminalDeadline) {
        observation = await readLive(turn);
        if (
          !secondCaptureDone &&
          observation?.phase === "receiving" &&
          Date.now() - streamStartedAt >= 3000
        ) {
          secondCaptureDone = true;
          await page.screenshot({
            path: join(outputDir, `${prefix}-streaming-2.png`),
          });
        }
        if (
          observation?.phase === "complete" ||
          observation?.phase === "failed"
        ) {
          break;
        }
        await sleep(180);
      }
      if (!observation) {
        throw new Error(
          `Turn ${turn} had no live observation after submission`,
        );
      }
      if (observation.phase !== "complete") {
        throw new Error(
          `Turn ${turn} ended in ${observation.phase}: ${observation.status}`,
        );
      }
      if (
        observation.validation !== "valid" ||
        observation.done !== true
      ) {
        throw new Error(
          `Turn ${turn} output did not validate: ${observation.validation}`,
        );
      }
      if (
        !Number.isFinite(observation.chunks) ||
        observation.chunks <= 0 ||
        observation.chars <= 0
      ) {
        throw new Error(`Turn ${turn} had no streamed chunks`);
      }
      if (
        typeof observation.content !== "string" ||
        !observation.content.includes("root = ")
      ) {
        throw new Error(`Turn ${turn} did not expose OpenUI Lang source`);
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
        path: join(outputDir, `${prefix}-complete.png`),
      });
      const record = await verifyTurn({
        turn,
        prompt,
        submittedAt,
        observation,
      });
      await sleep(afterCompleteMilliseconds);
      await page.screenshot({
        path: join(outputDir, `${prefix}-validation.png`),
      });
      return { observation, record };
    };
    const clickInteraction = async ({
      turn,
      locator,
      field,
      value,
      description,
      screenshot,
      holdMilliseconds,
    }) => {
      await clickSemanticControl(page, locator, 900);
      await appFrame.waitForFunction(
        ([observedField, expectedValue]) =>
          globalThis.__mouiOpenUiLiveObservation?.[observedField] ===
          expectedValue,
        [field, value],
        { timeout: 10000 },
      );
      const observation = await readLive(turn);
      pushTraceEvent("complete", description, turn, observation);
      await page.screenshot({
        path: join(outputDir, screenshot),
      });
      await sleep(holdMilliseconds);
      return observation;
    };
    const reviewRenderedPane = async turn => {
      pushTraceEvent("recording", "render review", turn);
      await page.evaluate(() =>
        window.recordingUI.movePointer(1020, 500),
      );
      await page.mouse.move(1020, 500);
      await page.mouse.wheel(0, 620);
      await sleep(2600);
      await page.mouse.wheel(0, 620);
      await sleep(2600);
      await page.screenshot({
        path: join(outputDir, "live-recording-render-review.png"),
      });
      await page.mouse.wheel(0, -1240);
      await sleep(PACING.sourceReviewMilliseconds - 5200);
    };

    await typePrompt({
      turn: 1,
      prompt: options.prompt,
      clear: false,
      screenshot: "live-recording-typed.png",
    });
    const first = await captureTurn({
      turn: 1,
      prompt: options.prompt,
      afterCompleteMilliseconds: PACING.afterCompleteMilliseconds,
    });
    finalObservation = first.observation;
    finalRecord = first.record;

    const prioritize = appFrame.getByRole("button", {
      name: "Prioritize",
      exact: true,
    });
    finalObservation = await clickInteraction({
      turn: 1,
      locator: prioritize,
      field: "priority",
      value: "high",
      description: "prioritize action",
      screenshot: "live-recording-prioritize.png",
      holdMilliseconds: PACING.afterPrioritizeMilliseconds,
    });
    const forecast = appFrame.locator(
      '.moui-semantics-layer [role="tab"][aria-label="Forecast"]',
    ).first();
    finalObservation = await clickInteraction({
      turn: 1,
      locator: forecast,
      field: "tab",
      value: "forecast",
      description: "forecast tab",
      screenshot: "live-recording-forecast.png",
      holdMilliseconds: PACING.afterForecastMilliseconds,
    });

    await typePrompt({
      turn: 2,
      prompt: options.prompt2,
      clear: true,
      screenshot: "live-recording-2-typed.png",
    });
    const second = await captureTurn({
      turn: 2,
      prompt: options.prompt2,
      afterCompleteMilliseconds:
        PACING.afterFollowUpCompleteMilliseconds,
    });
    finalObservation = second.observation;
    finalRecord = second.record;
    if (!finalObservation.content.includes("Q4 Revenue Command Center")) {
      throw new Error("Turn 2 did not apply the requested command-center title");
    }
    if (!finalObservation.content.includes("BarChart")) {
      throw new Error("Turn 2 did not add the requested revenue BarChart");
    }

    const overview = appFrame.locator(
      '.moui-semantics-layer [role="tab"][aria-label="Overview"]',
    ).first();
    finalObservation = await clickInteraction({
      turn: 2,
      locator: overview,
      field: "tab",
      value: "overview",
      description: "second turn overview tab",
      screenshot: "live-recording-2-overview.png",
      holdMilliseconds: 1600,
    });
    const forecast2 = appFrame.locator(
      '.moui-semantics-layer [role="tab"][aria-label="Forecast"]',
    ).first();
    finalObservation = await clickInteraction({
      turn: 2,
      locator: forecast2,
      field: "tab",
      value: "forecast",
      description: "second turn forecast tab",
      screenshot: "live-recording-2-forecast.png",
      holdMilliseconds: 1800,
    });

    await typePrompt({
      turn: 3,
      prompt: options.prompt3,
      clear: true,
      screenshot: "live-recording-3-typed.png",
    });
    const third = await captureTurn({
      turn: 3,
      prompt: options.prompt3,
      afterCompleteMilliseconds: PACING.afterFinalCompleteMilliseconds,
    });
    finalObservation = third.observation;
    finalRecord = third.record;
    if (!finalObservation.content.includes("Reset priority")) {
      throw new Error("Turn 3 did not add the requested Reset priority button");
    }

    const reset = appFrame.getByRole("button", {
      name: "Reset priority",
      exact: true,
    });
    finalObservation = await clickInteraction({
      turn: 3,
      locator: reset,
      field: "priority",
      value: "normal",
      description: "reset priority action",
      screenshot: "live-recording-3-reset.png",
      holdMilliseconds: PACING.afterResetMilliseconds,
    });
    await reviewRenderedPane(3);
    await sleep(PACING.beforeEndCardMilliseconds);

    await page.evaluate(
      summary => window.recordingUI.setSummary(summary),
      {
        model: finalRecord.model,
        endpoint,
        turns: turnEvidence.length,
        chunks: totalChunks,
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
      turn: 3,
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
      transport: {
        streamDelayMs: relay.streamDelayMs,
        typingDelayMs: TYPING_DELAY_MILLISECONDS,
      },
      prompt: options.prompt,
      prompts: [options.prompt, options.prompt2, options.prompt3],
      submittedAt: new Date(firstSubmittedAt).toISOString(),
      trace,
      turns: turnEvidence,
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
