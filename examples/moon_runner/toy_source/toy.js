const LOGICAL_WIDTH = 960;
const LOGICAL_HEIGHT = 540;
const MAX_DPR = 2;

const canvas = document.querySelector("#game");
const loading = document.querySelector("#loading");
const failure = document.querySelector("#failure");
const ctx = canvas.getContext("2d", {
  alpha: false,
  desynchronized: true,
});

let dpr = Math.max(1, Math.min(MAX_DPR, window.devicePixelRatio || 1));
let instance = null;
let textHandles = new Map();
let nextTextHandle = 1;

function fail(error) {
  console.error(error);
  loading?.classList.add("is-hidden");
  if (failure) {
    failure.hidden = false;
    failure.textContent =
      "Moon Runner 启动失败。请通过本地 HTTP 服务打开页面，并确认 app.wasm 存在。";
  }
  window.__moonRunnerState = "failed";
}

function configureCanvas() {
  dpr = Math.max(1, Math.min(MAX_DPR, window.devicePixelRatio || 1));
  canvas.width = Math.round(LOGICAL_WIDTH * dpr);
  canvas.height = Math.round(LOGICAL_HEIGHT * dpr);
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = "high";
}

function colorChannels(r, g, b) {
  return `rgb(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)})`;
}

function alpha(value) {
  return Math.max(0, Math.min(1, Number(value) || 0));
}

function roundedRectPath(x, y, w, h, radius) {
  const max = Math.max(0, Math.min(Math.abs(w), Math.abs(h)) / 2);
  const r = Math.max(0, Math.min(radius, max));
  ctx.beginPath();
  if (typeof ctx.roundRect === "function") {
    ctx.roundRect(x, y, w, h, r);
    return;
  }
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + r);
  ctx.lineTo(x + w, y + h - r);
  ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
  ctx.lineTo(x + r, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - r);
  ctx.lineTo(x, y + r);
  ctx.quadraticCurveTo(x, y, x + r, y);
  ctx.closePath();
}

function setStrokeStyle(r, g, b, a, lineWidth, cap, join) {
  ctx.strokeStyle = colorChannels(r, g, b);
  ctx.globalAlpha = alpha(a);
  ctx.lineWidth = Math.max(0.01, Number(lineWidth) || 1);
  ctx.lineCap = ["round", "square", "butt"][Number(cap) || 0] || "round";
  ctx.lineJoin =
    ["miter", "bevel", "round"][Number(join) || 0] || "miter";
}

const compositeModes = [
  "source-over",
  "multiply",
  "screen",
  "overlay",
  "darken",
  "lighten",
  "lighter",
  "difference",
  "exclusion",
  "hard-light",
  "soft-light",
  "color-dodge",
  "color-burn",
];

const canvasImports = {
  begin_frame(width, height) {
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = "source-over";
    ctx.clearRect(0, 0, width * dpr, height * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  },

  end_frame() {},

  set_transform(a, b, c, d, tx, ty) {
    ctx.setTransform(a * dpr, b * dpr, c * dpr, d * dpr, tx * dpr, ty * dpr);
  },

  save() {
    ctx.save();
  },

  restore() {
    ctx.restore();
  },

  fill_rect(x, y, w, h, r, g, b, a) {
    ctx.fillStyle = colorChannels(r, g, b);
    ctx.globalAlpha = alpha(a);
    ctx.fillRect(x, y, w, h);
  },

  fill_rounded_rect(x, y, w, h, radius, r, g, b, a) {
    roundedRectPath(x, y, w, h, radius);
    ctx.fillStyle = colorChannels(r, g, b);
    ctx.globalAlpha = alpha(a);
    ctx.fill();
  },

  stroke_rounded_rect(x, y, w, h, radius, width, r, g, b, a) {
    roundedRectPath(x, y, w, h, radius);
    setStrokeStyle(r, g, b, a, width, 0, 0);
    ctx.stroke();
  },

  clear_rect(x, y, w, h) {
    ctx.clearRect(x, y, w, h);
  },

  begin_path() {
    ctx.beginPath();
  },

  path_move_to(x, y) {
    ctx.moveTo(x, y);
  },

  path_line_to(x, y) {
    ctx.lineTo(x, y);
  },

  path_quad_to(cx, cy, x, y) {
    ctx.quadraticCurveTo(cx, cy, x, y);
  },

  path_cubic_to(c1x, c1y, c2x, c2y, x, y) {
    ctx.bezierCurveTo(c1x, c1y, c2x, c2y, x, y);
  },

  path_close() {
    ctx.closePath();
  },

  fill_path(r, g, b, a) {
    ctx.fillStyle = colorChannels(r, g, b);
    ctx.globalAlpha = alpha(a);
    ctx.fill();
  },

  stroke_path(r, g, b, a, width, cap, join) {
    setStrokeStyle(r, g, b, a, width, cap, join);
    ctx.stroke();
  },

  clip_path() {
    ctx.save();
    ctx.clip();
  },

  clip_end() {
    ctx.restore();
  },

  begin_text() {
    const handle = nextTextHandle++;
    textHandles.set(handle, "");
    return handle;
  },

  text_append(handle, codePoint) {
    const value = textHandles.get(handle);
    if (value !== undefined) {
      textHandles.set(handle, value + String.fromCodePoint(Number(codePoint)));
    }
  },

  fill_text(
    handle,
    x,
    y,
    r,
    g,
    b,
    a,
    fontSize,
    fontWeight,
    italic,
    alignH,
    alignV,
    hasStroke,
    sr,
    sg,
    sb,
    sa,
    strokeWidth,
  ) {
    const value = textHandles.get(handle) ?? "";
    textHandles.delete(handle);
    if (value.length === 0) {
      return;
    }
    const style = Number(italic) ? "italic " : "";
    const weight = Number(fontWeight) >= 700 ? 700 : 400;
    ctx.font = `${style}${weight} ${Math.max(1, Number(fontSize))}px system-ui, -apple-system, "Segoe UI", "PingFang SC", "Microsoft YaHei", sans-serif`;
    ctx.textAlign = ["left", "center", "right"][Number(alignH) || 0] ?? "left";
    ctx.textBaseline =
      ["top", "middle", "bottom", "alphabetic"][Number(alignV) || 0] ??
      "alphabetic";
    ctx.fillStyle = colorChannels(r, g, b);
    ctx.globalAlpha = alpha(a);
    ctx.fillText(value, x, y);
    if (Number(hasStroke)) {
      setStrokeStyle(sr, sg, sb, sa, strokeWidth, 0, 0);
      ctx.strokeText(value, x, y);
    }
  },

  set_blend_mode(mode) {
    ctx.globalCompositeOperation =
      compositeModes[Number(mode) || 0] ?? "source-over";
  },

  set_smoothing(enabled) {
    ctx.imageSmoothingEnabled = Boolean(Number(enabled));
  },
};

function callPrimary(down) {
  instance?.exports.toy_primary?.(down ? 1 : 0);
}

function bindInput() {
  canvas.addEventListener("pointerdown", event => {
    canvas.focus({ preventScroll: true });
    event.preventDefault();
    callPrimary(true);
  });
  canvas.addEventListener("pointerup", event => {
    event.preventDefault();
    callPrimary(false);
  });
  canvas.addEventListener("pointercancel", () => callPrimary(false));
  canvas.addEventListener("pointerleave", event => {
    if (event.buttons === 0) {
      callPrimary(false);
    }
  });
  canvas.addEventListener("contextmenu", event => event.preventDefault());

  window.addEventListener("keydown", event => {
    const code = event.code;
    if (code === "Space" || code === "ArrowUp" || code === "KeyW") {
      event.preventDefault();
      if (!event.repeat) {
        callPrimary(true);
      }
      return;
    }
    if (code === "KeyD" || code === "ShiftLeft" || code === "ShiftRight" || code === "ArrowDown") {
      event.preventDefault();
      if (!event.repeat) {
        instance?.exports.toy_dash?.();
      }
      return;
    }
    if (code === "KeyP" || code === "Escape") {
      event.preventDefault();
      if (!event.repeat) {
        instance?.exports.toy_pause?.();
      }
      return;
    }
    if (code === "KeyR") {
      event.preventDefault();
      if (!event.repeat) {
        instance?.exports.toy_restart?.();
      }
    }
  });

  window.addEventListener("keyup", event => {
    const code = event.code;
    if (code === "Space" || code === "ArrowUp" || code === "KeyW") {
      event.preventDefault();
      callPrimary(false);
    }
  });
}

async function boot() {
  window.__moonRunnerState = "loading";
  configureCanvas();
  bindInput();
  const response = await fetch("./app.wasm", { cache: "no-store" });
  if (!response.ok) {
    throw new Error(`app.wasm: ${response.status} ${response.statusText}`);
  }
  const bytes = await response.arrayBuffer();
  const result = await WebAssembly.instantiate(bytes, {
    moon_runner_canvas: canvasImports,
  });
  instance = result.instance;
  instance.exports._start?.();
  loading?.classList.add("is-hidden");
  window.__moonRunnerState = "running";
  let last = 0;
  const frame = now => {
    const next = Math.max(now, last);
    last = next;
    instance.exports.toy_tick?.(next);
    requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);
}

window.addEventListener("resize", () => {
  const next = Math.max(1, Math.min(MAX_DPR, window.devicePixelRatio || 1));
  if (next !== dpr) {
    configureCanvas();
  }
});

window.__moonRunnerState = "loading";
boot().catch(fail);
