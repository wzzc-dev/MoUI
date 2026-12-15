#!/usr/bin/env node

/**
 * Records the OpenUI Buildathon demo against the real Web wasm-gc renderer.
 *
 * The page is intentionally headed: Chromium's headless WebGPU path on macOS
 * does not provide a stable canvas surface for this demo. The script starts a
 * local static server, records the Playwright video, then remuxes it to a
 * 30 fps H.264 MP4. OpenUI source text comes from the wasm app's own streaming
 * chunks, and every interaction is dispatched through the rendered controls.
 */

import { createReadStream } from "node:fs";
import {
  existsSync,
  mkdirSync,
  readdirSync,
  rmSync,
  statSync,
} from "node:fs";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { dirname, extname, join, normalize, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";

const require = createRequire(import.meta.url);
const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(SCRIPT_DIR, "..");
const DEFAULT_OUTPUT = join(
  ROOT,
  "artifacts",
  "openui-buildathon",
  "openui-buildathon-demo.mp4",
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
const CHUNK_TOTAL_HINT = 38;
const FRAME_WIDTH = 1440;
const FRAME_HEIGHT = 810;
const FPS = 30;

const usage = () => {
  console.error(`Usage: node scripts/record-openui-buildathon.mjs [options]

Options:
  --out PATH          Output MP4 (default: ${DEFAULT_OUTPUT})
  --trim-start SEC    Drop browser warm-up seconds before the title card
  --trim-end SEC      Drop trailing seconds after the end card
  --help              Show this help

Before running:
  moon build examples/openui_demo/web_wasm --target wasm-gc

Playwright is resolved from NODE_PATH, node_modules, or PLAYWRIGHT_MODULE.
`);
};

const parseArgs = argv => {
  const options = {
    output: DEFAULT_OUTPUT,
    trimStart: 0.45,
    trimEnd: 0.15,
  };
  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    if (arg === "--out") {
      options.output = resolve(argv[index + 1] ?? "");
      index += 1;
    } else if (arg === "--trim-start") {
      options.trimStart = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (arg === "--trim-end") {
      options.trimEnd = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      usage();
      throw new Error(`Unknown argument: ${arg}`);
    }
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
  [".mjs", "text/javascript; charset=utf-8"],
  [".png", "image/png"],
  [".svg", "image/svg+xml"],
  [".wasm", "application/wasm"],
]);

const recordingPage = String.raw`<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>OpenUI Buildathon Recording</title>
    <style>
      :root {
        color-scheme: dark;
        --ink: #f3f6ff;
        --muted: #93a3bd;
        --line: rgba(161, 184, 220, 0.2);
        --panel: rgba(11, 20, 35, 0.92);
        --panel-strong: #0b1423;
        --accent: #ffb86b;
        --accent-2: #7df9ff;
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
      button, pre, code { font-family: "SFMono-Regular", ui-monospace, Menlo, Consolas, monospace; }
      .recording-shell {
        position: relative;
        width: 1440px;
        height: 810px;
        padding: 0 20px 18px;
        background:
          radial-gradient(circle at 88% -10%, rgba(125, 249, 255, 0.12), transparent 32%),
          radial-gradient(circle at 5% 108%, rgba(255, 184, 107, 0.1), transparent 35%),
          linear-gradient(135deg, #07101d 0%, #0b1422 48%, #09111e 100%);
      }
      .recording-shell::before {
        content: "";
        position: absolute;
        inset: 0;
        pointer-events: none;
        opacity: 0.22;
        background-image: linear-gradient(rgba(255,255,255,0.035) 1px, transparent 1px),
          linear-gradient(90deg, rgba(255,255,255,0.035) 1px, transparent 1px);
        background-size: 40px 40px;
        mask-image: linear-gradient(to bottom, black, transparent 75%);
      }
      .topbar {
        position: relative;
        z-index: 2;
        height: 58px;
        display: flex;
        align-items: center;
        justify-content: space-between;
        border-bottom: 1px solid var(--line);
      }
      .brand-lockup {
        display: flex;
        align-items: baseline;
        gap: 10px;
        font-weight: 650;
        letter-spacing: -0.02em;
      }
      .brand-lockup .arrow { color: var(--accent); }
      .brand-lockup .muted { color: var(--muted); font-weight: 500; font-size: 14px; }
      .tech-stack { display: flex; align-items: center; gap: 8px; }
      .badge {
        padding: 5px 9px;
        border: 1px solid var(--line);
        border-radius: 999px;
        color: #c3d1e6;
        font-size: 11px;
        letter-spacing: 0.04em;
        text-transform: uppercase;
      }
      .live-pill {
        display: flex;
        align-items: center;
        gap: 7px;
        padding: 6px 10px;
        border: 1px solid rgba(185, 255, 102, 0.35);
        border-radius: 999px;
        color: var(--good);
        font-size: 11px;
        font-weight: 700;
        letter-spacing: 0.09em;
      }
      .live-pill::before {
        content: "";
        width: 7px;
        height: 7px;
        border-radius: 50%;
        background: var(--good);
        box-shadow: 0 0 12px rgba(185, 255, 102, 0.9);
      }
      .split {
        position: relative;
        z-index: 2;
        display: grid;
        grid-template-columns: 500px 1fr;
        grid-template-rows: minmax(0, 1fr);
        gap: 18px;
        height: calc(100% - 58px);
        min-height: 0;
        padding-top: 16px;
      }
      .left-pane {
        display: flex;
        min-width: 0;
        min-height: 0;
        flex-direction: column;
        gap: 12px;
        overflow: hidden;
      }
      .prompt-card, .source-card, .action-card {
        border: 1px solid var(--line);
        background: var(--panel);
        box-shadow: 0 18px 50px rgba(0, 0, 0, 0.2);
      }
      .prompt-card { border-radius: 14px; padding: 15px 17px 16px; }
      .eyebrow {
        color: var(--accent);
        font-size: 10px;
        font-weight: 750;
        letter-spacing: 0.16em;
        text-transform: uppercase;
      }
      .prompt-text {
        margin-top: 9px;
        color: #e3ebfb;
        font-size: 15px;
        line-height: 1.45;
        letter-spacing: -0.01em;
      }
      .prompt-text strong { color: #fff; }
      .source-card {
        display: flex;
        min-height: 0;
        flex: 1;
        flex-direction: column;
        overflow: hidden;
        border-radius: 14px;
      }
      .source-head {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 12px 14px 10px;
        border-bottom: 1px solid rgba(161, 184, 220, 0.13);
      }
      .source-head .eyebrow { color: var(--accent-2); }
      .chunk-count {
        color: #c8d6ea;
        font-family: "SFMono-Regular", ui-monospace, Menlo, Consolas, monospace;
        font-size: 10px;
      }
      .progress-track {
        height: 3px;
        margin: 0 14px;
        overflow: hidden;
        background: rgba(255,255,255,0.08);
      }
      .progress-fill {
        display: block;
        width: 0%;
        height: 100%;
        background: linear-gradient(90deg, var(--accent), var(--accent-2));
        box-shadow: 0 0 12px rgba(125, 249, 255, 0.45);
        transition: width 120ms linear;
      }
      .source-scroll {
        min-height: 0;
        flex: 1;
        overflow: hidden;
        padding: 10px 0 12px;
      }
      .code {
        margin: 0;
        padding: 0 13px;
        color: #dce6f8;
        font-size: 10.5px;
        line-height: 1.48;
        white-space: pre-wrap;
        overflow-wrap: anywhere;
      }
      .code .line { display: grid; grid-template-columns: 22px 1fr; gap: 7px; }
      .code .ln { color: #52647e; text-align: right; user-select: none; }
      .code .str { color: #ffd49a; }
      .code .var { color: #8be9fd; }
      .code .num { color: #b9ff66; }
      .code .component { color: #ffb86b; }
      .code .action { color: #ff8fa3; }
      .action-card {
        display: flex;
        align-items: center;
        gap: 12px;
        min-height: 54px;
        padding: 11px 14px;
        border-radius: 14px;
      }
      .action-dot {
        width: 9px;
        height: 9px;
        flex: 0 0 auto;
        border-radius: 50%;
        background: var(--accent);
        box-shadow: 0 0 14px rgba(255, 184, 107, 0.55);
      }
      .action-copy {
        min-width: 0;
        color: #c9d6e9;
        font-size: 12px;
        line-height: 1.35;
      }
      .action-copy strong { color: #fff; font-weight: 650; }
      .render-pane {
        display: flex;
        min-width: 0;
        min-height: 0;
        flex-direction: column;
        overflow: hidden;
        border: 1px solid rgba(161, 184, 220, 0.23);
        border-radius: 16px;
        background: #dde4ef;
        box-shadow: 0 26px 70px rgba(0,0,0,0.35);
      }
      .render-head {
        display: flex;
        height: 34px;
        flex: 0 0 auto;
        align-items: center;
        justify-content: space-between;
        padding: 0 12px;
        border-bottom: 1px solid rgba(15, 32, 54, 0.12);
        background: #e9eef6;
        color: #34445b;
        font-size: 10px;
        font-weight: 700;
        letter-spacing: 0.08em;
        text-transform: uppercase;
      }
      .render-head .renderer-note { color: #6b7b91; font-weight: 600; }
      .screen-wrap {
        position: relative;
        min-height: 0;
        flex: 1;
        overflow: hidden;
        display: flex;
        align-items: center;
        justify-content: center;
        background: #f4f6f9;
      }
      .screen-wrap iframe {
        display: block;
        width: 1040px;
        height: 820px;
        flex: 0 0 auto;
        border: 0;
        transform: scale(0.836);
        transform-origin: center center;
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
          radial-gradient(circle at 76% 28%, rgba(125, 249, 255, 0.16), transparent 30%),
          radial-gradient(circle at 20% 82%, rgba(255, 184, 107, 0.14), transparent 34%),
          linear-gradient(140deg, #06101f 0%, #0d1930 54%, #07101d 100%);
        transition: opacity 560ms ease, visibility 560ms ease;
      }
      .title-card::after, .end-card::after {
        content: "";
        position: absolute;
        inset: 34px;
        border: 1px solid rgba(151, 179, 218, 0.16);
        border-radius: 24px;
        pointer-events: none;
      }
      .title-card h1, .end-card h1 {
        position: relative;
        z-index: 1;
        margin: 0;
        font-size: 76px;
        line-height: 0.98;
        letter-spacing: -0.055em;
        text-align: center;
        text-wrap: balance;
      }
      .title-card h1 .accent, .end-card h1 .accent {
        color: var(--accent);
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
        margin-top: 34px;
      }
      .title-badges span {
        padding: 8px 13px;
        border: 1px solid rgba(151, 179, 218, 0.25);
        border-radius: 999px;
        color: #aebfd8;
        font-size: 12px;
        letter-spacing: 0.07em;
        text-transform: uppercase;
      }
      body[data-phase="split"] .title-card,
      body[data-phase="end"] .title-card { opacity: 0; visibility: hidden; }
      .end-card {
        opacity: 0;
        visibility: hidden;
      }
      body[data-phase="end"] .end-card { opacity: 1; visibility: visible; }
      .end-card {
        align-items: flex-start;
        justify-content: center;
        padding-left: 98px;
        padding-right: 98px;
      }
      .end-card .track {
        position: relative;
        z-index: 1;
        color: var(--accent);
        font-size: 13px;
        font-weight: 750;
        letter-spacing: 0.16em;
        text-transform: uppercase;
      }
      .end-card h1 {
        margin-top: 15px;
        font-size: 58px;
        text-align: left;
      }
      .repo-url {
        position: relative;
        z-index: 1;
        margin: 22px 0 26px;
        color: var(--accent-2);
        font-family: "SFMono-Regular", ui-monospace, Menlo, Consolas, monospace;
        font-size: 31px;
        letter-spacing: -0.02em;
      }
      .command-stack {
        position: relative;
        z-index: 1;
        display: grid;
        width: 900px;
        max-width: 100%;
        gap: 10px;
      }
      .command-row {
        display: grid;
        grid-template-columns: 118px 1fr;
        align-items: center;
        gap: 16px;
        padding: 12px 15px;
        border: 1px solid rgba(151, 179, 218, 0.2);
        border-radius: 10px;
        background: rgba(10, 21, 38, 0.7);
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
        font-size: 17px;
        white-space: nowrap;
      }
      .end-note {
        position: relative;
        z-index: 1;
        margin-top: 22px;
        color: #aebfd8;
        font-size: 15px;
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
        box-shadow: 0 0 0 3px rgba(255, 248, 236, 0.9), 0 2px 12px rgba(0,0,0,0.28);
        opacity: 0.95;
        transition: transform 360ms cubic-bezier(.22,.8,.25,1);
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
      body:not([data-phase="split"]) #click-ring { opacity: 0; }
      #click-ring.pulse { animation: click-pulse 520ms ease-out; }
      @keyframes click-pulse {
        0% { opacity: 0.9; transform: scale(0.45); }
        100% { opacity: 0; transform: scale(1.55); }
      }
      .fade-in { animation: fade-in 600ms ease both; }
      @keyframes fade-in {
        from { opacity: 0; transform: translateY(9px); }
        to { opacity: 1; transform: translateY(0); }
      }
    </style>
  </head>
  <body data-phase="title">
    <div class="recording-shell">
      <header class="topbar">
        <div class="brand-lockup">
          <span>OpenUI Lang</span><span class="arrow">→</span><span>MoUI</span>
          <span class="muted">renderer proof</span>
        </div>
        <div class="tech-stack">
          <span class="badge">MoonBit</span>
          <span class="badge">wasm-gc</span>
          <span class="badge">WebGPU</span>
          <span class="live-pill">Live render</span>
        </div>
      </header>
      <main class="split">
        <section class="left-pane">
          <article class="prompt-card fade-in">
            <div class="eyebrow">Prompt</div>
            <div class="prompt-text">
              Build an <strong>interactive revenue dashboard</strong> that streams
              as OpenUI Lang and renders with MoUI controls, state, tabs,
              tool queries, and form inputs.
            </div>
          </article>
          <article class="source-card">
            <div class="source-head">
              <div class="eyebrow">Streamed OpenUI Lang</div>
              <div class="chunk-count" id="chunk-count">waiting for chunks</div>
            </div>
            <div class="progress-track"><span class="progress-fill" id="progress-fill"></span></div>
            <div class="source-scroll" id="source-scroll">
              <pre class="code" id="source-code"><span class="ln">…</span></pre>
            </div>
          </article>
          <article class="action-card">
            <span class="action-dot"></span>
            <div class="action-copy" id="action-copy">
              <strong>Starting the wasm-gc renderer…</strong> the same response
              drives source on the left and rendered UI on the right.
            </div>
          </article>
        </section>
        <section class="render-pane">
          <div class="render-head">
            <span>Rendered by MoUI</span>
            <span class="renderer-note">1040 × 820 logical canvas · live</span>
          </div>
          <div class="screen-wrap">
            <iframe id="demo" title="MoUI OpenUI Lang demo"
              src="/examples/openui_demo/web_wasm/index.html?bust=__BUST__"></iframe>
          </div>
        </section>
      </main>
      <section class="title-card">
        <h1>OpenUI Lang <span class="accent">→</span> MoUI</h1>
        <div class="subhead">A new renderer in MoonBit</div>
        <div class="title-badges">
          <span>incremental parser</span>
          <span>typed view tree</span>
          <span>WebGPU / Skia</span>
        </div>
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
            <span class="label">Serve locally</span>
            <code>python3 -m http.server 8080</code>
          </div>
        </div>
        <div class="end-note">
          Demo: examples/openui_demo · Native macOS Skia path included in the repository
        </div>
      </section>
      <div id="cursor"></div>
      <div id="click-ring"></div>
    </div>
    <script>
      const demo = document.querySelector("#demo");
      const sourceCode = document.querySelector("#source-code");
      const sourceScroll = document.querySelector("#source-scroll");
      const chunkCount = document.querySelector("#chunk-count");
      const progressFill = document.querySelector("#progress-fill");
      const actionCopy = document.querySelector("#action-copy");
      const cursor = document.querySelector("#cursor");
      const clickRing = document.querySelector("#click-ring");
      let chunks = [];
      let shownChunks = -1;
      let complete = false;

      const escapeHtml = value => String(value)
        .replaceAll("&", "&amp;")
        .replaceAll("<", "&lt;")
        .replaceAll(">", "&gt;");

      const highlightLine = line => {
        let output = "";
        let index = 0;
        const identifier = /[A-Za-z_]/;
        const identifierTail = /[A-Za-z0-9_]/;
        while (index < line.length) {
          const ch = line[index];
          if (ch === '"') {
            let end = index + 1;
            while (end < line.length) {
              if (line[end] === "\\") {
                end += 2;
                continue;
              }
              if (line[end] === '"') {
                end += 1;
                break;
              }
              end += 1;
            }
            output += '<span class="str">' + escapeHtml(line.slice(index, end)) + "</span>";
            index = end;
          } else if (ch === "$") {
            let end = index + 1;
            while (end < line.length && identifierTail.test(line[end])) end += 1;
            output += '<span class="var">' + escapeHtml(line.slice(index, end)) + "</span>";
            index = end;
          } else if (/[0-9]/.test(ch)) {
            let end = index + 1;
            while (end < line.length && /[0-9.]/.test(line[end])) end += 1;
            output += '<span class="num">' + escapeHtml(line.slice(index, end)) + "</span>";
            index = end;
          } else if (identifier.test(ch)) {
            let end = index + 1;
            while (end < line.length && identifierTail.test(line[end])) end += 1;
            const word = line.slice(index, end);
            const next = line[end] ?? "";
            const cls = word.startsWith("@") ? "action" : next === "(" ? "component" : "";
            output += cls
              ? '<span class="' + cls + '">' + escapeHtml(word) + "</span>"
              : escapeHtml(word);
            index = end;
          } else {
            output += escapeHtml(ch);
            index += 1;
          }
        }
        return output;
      };

      const renderSource = count => {
        const visible = chunks.slice(0, count).join("");
        const lines = visible === "" ? ["// waiting for the first OpenUI Lang chunk…"] : visible.split("\n");
        sourceCode.innerHTML = lines
          .map((line, index) =>
            '<span class="line"><span class="ln">' + String(index + 1).padStart(2, " ") +
            "</span><span>" + highlightLine(line) + "</span></span>",
          )
          .join("");
        sourceScroll.scrollTop = sourceScroll.scrollHeight;
      };

      const refreshSource = () => {
        let innerText = "";
        try {
          const win = demo.contentWindow;
          const nextChunks = win?.__mouiOpenUiDemoSourceChunks;
          if (Array.isArray(nextChunks) && nextChunks.length > 0) {
            chunks = nextChunks.map(String);
          }
          innerText = win?.document?.body?.innerText ?? "";
        } catch {
          return;
        }
        const streaming = innerText.match(/streaming chunk (\d+)\/(\d+)/);
        const finished = innerText.includes("stream complete");
        const reported = streaming ? Number(streaming[1]) : finished && chunks.length > 0 ? chunks.length : 0;
        let nextShown = shownChunks;
        if (reported < shownChunks - 1) {
          nextShown = reported;
        } else if (reported > shownChunks) {
          nextShown = reported;
        } else if (chunks.length > 0 && shownChunks < 0) {
          nextShown = reported;
        }
        if (nextShown !== shownChunks || chunks.length > 0 && sourceCode.dataset.total !== String(chunks.length)) {
          shownChunks = Math.max(0, nextShown);
          sourceCode.dataset.total = String(chunks.length);
          renderSource(shownChunks);
        }
        complete = finished || (chunks.length > 0 && shownChunks >= chunks.length);
        const total = chunks.length || Number(streaming?.[2]) || __CHUNK_HINT__;
        chunkCount.textContent = complete
          ? total + " / " + total + " chunks · parser complete"
          : shownChunks + " / " + total + " chunks · parser live";
        progressFill.style.width = (Math.max(0, Math.min(1, total > 0 ? shownChunks / total : 0)) * 100) + "%";
      };

      setInterval(refreshSource, 80);
      demo.addEventListener("load", refreshSource);

      window.recordingUI = {
        setPhase(phase) {
          document.body.dataset.phase = phase;
        },
        setAction(html) {
          actionCopy.innerHTML = html;
        },
        movePointer(x, y) {
          cursor.style.transform = "translate(" + x + "px, " + y + "px)";
          clickRing.style.transform = "translate(" + x + "px, " + y + "px)";
        },
        pulseClick() {
          clickRing.classList.remove("pulse");
          void clickRing.offsetWidth;
          clickRing.classList.add("pulse");
        },
        ready: true,
      };
      document.documentElement.dataset.ready = "1";
    </script>
  </body>
</html>`.replaceAll("__CHUNK_HINT__", String(CHUNK_TOTAL_HINT))
  .replaceAll("__BUST__", `${Date.now()}`);

const contentTypeFor = path => MIME_TYPES.get(extname(path).toLowerCase()) ?? "application/octet-stream";

const makeStaticServer = () =>
  createServer((request, response) => {
    const requestUrl = new URL(request.url ?? "/", "http://127.0.0.1");
    if (requestUrl.pathname === "/__openui_buildathon_recording.html") {
      response.writeHead(200, {
        "cache-control": "no-store",
        "content-type": "text/html; charset=utf-8",
      });
      response.end(recordingPage);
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
    if (!filePath.startsWith(ROOT)) {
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

const sleep = milliseconds => new Promise(resolveSleep => setTimeout(resolveSleep, milliseconds));

const waitForIframeText = (page, text, timeout = 20000) =>
  page.waitForFunction(
    needle => document.querySelector("#demo")?.contentDocument?.body?.innerText?.includes(needle) ?? false,
    text,
    { timeout },
  );

const action = (page, html) => page.evaluate(value => window.recordingUI.setAction(value), html);

const pointAt = async (page, locator, { duration = 650, pulse = true } = {}) => {
  await locator.waitFor({ state: "visible", timeout: 12000 });
  const frameBox = await page.locator("#demo").boundingBox();
  if (!frameBox) {
    throw new Error("Could not find the demo iframe.");
  }
  const innerBox = await locator.evaluate(element => {
    const rect = element.getBoundingClientRect();
    return {
      x: rect.left + rect.width / 2,
      y: rect.top + rect.height / 2,
    };
  });
  const x = frameBox.x + innerBox.x * (frameBox.width / 1040);
  const y = frameBox.y + innerBox.y * (frameBox.height / 820);
  await page.evaluate(point => window.recordingUI.movePointer(point.x, point.y), { x, y });
  await sleep(duration);
  if (pulse) {
    await page.evaluate(() => window.recordingUI.pulseClick());
  }
  return { x, y };
};

const clickControl = async (page, locator) => {
  await pointAt(page, locator);
  await locator.evaluate(element => element.click());
  await sleep(280);
};

const typeIntoNote = async (page, locator, text) => {
  await pointAt(page, locator, { duration: 550 });
  await locator.evaluate(element => {
    element.click();
    element.focus();
  });
  await sleep(180);
  await page.keyboard.type(text, { delay: 72 });
  await sleep(450);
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
  const duration = Number(probe.stdout.trim());
  if (!Number.isFinite(duration) || duration <= trimStart + trimEnd) {
    throw new Error(`Recorded video is too short: ${probe.stdout.trim()} seconds`);
  }
  const targetDuration = duration - trimStart - trimEnd;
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
      `fps=${FPS},scale=${FRAME_WIDTH}:${FRAME_HEIGHT}:flags=lanczos`,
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
  return { sourceDuration: duration, targetDuration };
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
  const videoDir = join(outputDir, ".playwright-video");
  mkdirSync(outputDir, { recursive: true });
  rmSync(videoDir, { recursive: true, force: true });
  mkdirSync(videoDir, { recursive: true });

  const server = makeStaticServer();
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
  const demoFrame = page.frameLocator("#demo");
  let video;
  try {
    await page.goto(
      `http://127.0.0.1:${port}/__openui_buildathon_recording.html`,
      { waitUntil: "domcontentloaded" },
    );
    await page.waitForFunction(() => window.recordingUI?.ready === true, null, {
      timeout: 10000,
    });
    await waitForIframeText(page, "stream complete", 30000);

    await page.waitForTimeout(1800);
    await demoFrame
      .getByRole("button", { name: "Replay stream", exact: true })
      .evaluate(element => element.click());
    await waitForIframeText(page, "streaming chunk", 10000);
    await page.waitForTimeout(380);
    await page.evaluate(() => window.recordingUI.setPhase("split"));
    await action(
      page,
      "<strong>Streaming the response…</strong> 38 OpenUI Lang chunks become an evaluated MoUI view tree.",
    );
    await page.waitForTimeout(700);

    await waitForIframeText(page, "stream complete", 20000);
    await page.waitForTimeout(1650);
    await action(
      page,
      "<strong>Response rendered.</strong> The parser retained its state store and mounted an interaction runtime.",
    );
    await page.waitForTimeout(1450);

    await action(
      page,
      '<strong>Prioritize</strong> dispatches <span style="color:#7df9ff">@Set($priority, "high")</span> through the host event path.',
    );
    await clickControl(
      page,
      demoFrame.getByRole("button", { name: "Prioritize", exact: true }),
    );
    await waitForIframeText(page, "Priority: high", 5000);
    await page.waitForTimeout(2600);

    await action(
      page,
      '<strong>Forecast tab</strong> writes the bound <span style="color:#7df9ff">$tab</span> state and swaps the rendered table.',
    );
    await clickControl(
      page,
      demoFrame.getByRole("tab", { name: "Forecast", exact: true }),
    );
    await waitForIframeText(page, "Tab: forecast", 5000);
    await page.waitForTimeout(1700);
    await clickControl(
      page,
      demoFrame.getByRole("tab", { name: "Overview", exact: true }),
    );
    await waitForIframeText(page, "Tab: overview", 5000);
    await page.waitForTimeout(1250);
    await clickControl(
      page,
      demoFrame.getByRole("tab", { name: "Forecast", exact: true }),
    );
    await waitForIframeText(page, "Tab: forecast", 5000);
    await page.waitForTimeout(2100);

    await action(
      page,
      '<strong>Closed filter</strong> reruns <span style="color:#7df9ff">listTickets({status: "closed"})</span> through the tool registry.',
    );
    await clickControl(
      page,
      demoFrame.getByRole("button", { name: "Closed", exact: true }),
    );
    await waitForIframeText(page, "Ticket filter: closed", 5000);
    await page.waitForTimeout(2600);

    await action(
      page,
      "<strong>Typing a note</strong> updates the live input and bound form state on the rendered canvas.",
    );
    await typeIntoNote(
      page,
      demoFrame.getByRole("textbox", { name: "Add a note", exact: true }),
      "Q4 renewal follow-up",
    );
    await page.waitForTimeout(2700);

    await action(
      page,
      "<strong>Replay stream</strong> resets the parser, renderer, and state store, then starts chunk 1 again.",
    );
    await clickControl(
      page,
      demoFrame.getByRole("button", { name: "Replay stream", exact: true }),
    );
    await waitForIframeText(page, "streaming chunk", 5000);
    await page.waitForTimeout(3200);

    await action(
      page,
      "<strong>Finish now</strong> drains the remaining parser chunks immediately; the rendered tree completes in place.",
    );
    await clickControl(
      page,
      demoFrame.getByRole("button", { name: "Finish now", exact: true }),
    );
    await waitForIframeText(page, "stream complete", 5000);
    await page.waitForTimeout(3750);

    await action(
      page,
      "<strong>Same stream, same UI.</strong> OpenUI Lang source, MoonBit parser, MoUI view tree, one interactive canvas.",
    );
    await page.waitForTimeout(2250);
    await page.evaluate(() => window.recordingUI.setPhase("end"));
    await page.waitForTimeout(11600);
  } finally {
    video = page.video();
    await page.close().catch(() => {});
    await context.close().catch(() => {});
    await browser.close().catch(() => {});
    await new Promise(resolveClose => server.close(resolveClose));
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
  const transcribed = transcodeVideo({
    input: recorded,
    output: options.output,
    trimStart: options.trimStart,
    trimEnd: options.trimEnd,
  });
  console.log(
    JSON.stringify(
      {
        output: options.output,
        sourceVideo: recorded,
        sourceDurationSeconds: Number(transcribed.sourceDuration.toFixed(3)),
        durationSeconds: Number(transcribed.targetDuration.toFixed(3)),
        width: FRAME_WIDTH,
        height: FRAME_HEIGHT,
        fps: FPS,
        codec: "h264",
      },
      null,
      2,
    ),
  );
  rmSync(videoDir, { recursive: true, force: true });
};

main().catch(error => {
  console.error(error.stack || String(error));
  process.exitCode = 1;
});
