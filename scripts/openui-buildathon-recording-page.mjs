/**
 * Serves the OpenUI Buildathon live-recording wrapper page and demo assets.
 */

import { createReadStream, existsSync, statSync } from "node:fs";
import { createServer } from "node:http";
import { dirname, extname, join, normalize, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(SCRIPT_DIR, "..");

export const FRAME_WIDTH = 1440;
export const FRAME_HEIGHT = 810;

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
      <div class="subhead">Real model turns, streamed and rendered live</div>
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
        <span id="end-turns"></span>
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
          document.querySelector("#end-turns").textContent =
            summary.turns + " live model turns";
          document.querySelector("#end-chunks").textContent =
            summary.chunks + " streamed SSE chunks · final request " +
            summary.requestId.slice(0, 8);
          document.querySelector("#end-endpoint").textContent =
            "Endpoint: " + summary.endpoint;
        },
      };
    </script>
  </body>
</html>`;

export const makeStaticServer = ({ relay, model }) => {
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
