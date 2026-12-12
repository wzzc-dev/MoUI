#!/usr/bin/env node

import { createWebGpuImportsAsync } from "../moui_web_renderer/runtime.js";

const assert = (condition, message) => {
  if (!condition) {
    console.error(message);
    process.exit(1);
  }
};

const measureFeatureSettings = [];
const fillFeatureSettings = [];

class FakeCanvas {
  constructor() {
    this.width = 0;
    this.height = 0;
    this.style = {};
    this.parentElement = {
      getBoundingClientRect() {
        return { width: 320, height: 240 };
      },
    };
  }

  getContext(kind) {
    if (kind === "2d") {
      const context = {
        imageSmoothingEnabled: false,
        imageSmoothingQuality: "low",
        letterSpacing: "0px",
        font: "",
        fontFeatureSettings: "normal",
        fontKerning: "normal",
        fontVariantLigatures: "normal",
        measureText(value) {
          measureFeatureSettings.push(this.fontFeatureSettings ?? "normal");
          const featureWidth = this.fontFeatureSettings?.includes('"tnum" 1') ? 2 : 0;
          return { width: `${value ?? ""}`.length * 8 + featureWidth };
        },
        setTransform() {},
        fillText() {
          fillFeatureSettings.push(this.fontFeatureSettings ?? "normal");
        },
      };
      this.last2d = context;
      return context;
    }
    if (kind === "webgpu") {
      return {
        configure() {},
      };
    }
    return null;
  }
}

const previousDocument = globalThis.document;
const previousWindow = globalThis.window;
const previousNavigator = globalThis.navigator;
const previousHtmlCanvasElement = globalThis.HTMLCanvasElement;
const previousGpuTextureUsage = globalThis.GPUTextureUsage;

const canvas = new FakeCanvas();
const fakeDocument = {
  createElement(tagName) {
    return tagName === "canvas" ? new FakeCanvas() : {};
  },
  getElementById(id) {
    return id === "canvas" ? canvas : null;
  },
};

Object.defineProperty(globalThis, "document", {
  configurable: true,
  value: fakeDocument,
});
Object.defineProperty(globalThis, "window", {
  configurable: true,
  value: { devicePixelRatio: 2, innerWidth: 320, innerHeight: 240 },
});
Object.defineProperty(globalThis, "HTMLCanvasElement", {
  configurable: true,
  value: FakeCanvas,
});
Object.defineProperty(globalThis, "GPUTextureUsage", {
  configurable: true,
  value: { RENDER_ATTACHMENT: 1, TEXTURE_BINDING: 2 },
});

const restoreGlobal = (name, previous) => {
  if (previous === undefined) {
    delete globalThis[name];
  } else {
    Object.defineProperty(globalThis, name, {
      configurable: true,
      value: previous,
    });
  }
};

try {
  const webGpuStatuses = [];
  const fakeDevice = {
    addEventListener() {},
    lost: new Promise(() => {}),
    createSampler() {
      return {};
    },
    createBindGroupLayout() {
      return {};
    },
    createPipelineLayout() {
      return {};
    },
    createShaderModule() {
      return {};
    },
    createRenderPipeline() {
      return {};
    },
    createBuffer() {
      return {};
    },
    queue: {
      writeBuffer() {},
    },
  };
  Object.defineProperty(globalThis, "navigator", {
    configurable: true,
    value: {
      gpu: {
        async requestAdapter() {
          return {
            async requestDevice() {
              return fakeDevice;
            },
          };
        },
        getPreferredCanvasFormat() {
          return "rgba8unorm";
        },
      },
    },
  });

  const webgpu = await createWebGpuImportsAsync({
    onStatus: message => webGpuStatuses.push(message),
  });
  assert(webgpu.webgpu_available() === true, "mock WebGPU path should be available");
  assert(
    !webGpuStatuses.some(message => message.includes("Canvas2D renderer")),
    "mock WebGPU path should not load Canvas2D fallback",
  );

  let resolveLost;
  let deviceRequests = 0;
  const recoverableDevice = {
    ...fakeDevice,
    lost: new Promise(resolve => {
      resolveLost = resolve;
    }),
  };
  Object.defineProperty(globalThis, "navigator", {
    configurable: true,
    value: {
      gpu: {
        async requestAdapter() {
          return {
            async requestDevice() {
              deviceRequests += 1;
              if (deviceRequests === 1) return recoverableDevice;
              throw new Error("simulated recovery failure");
            },
          };
        },
        getPreferredCanvasFormat() {
          return "rgba8unorm";
        },
      },
    },
  });
  const recoveryStatuses = [];
  const recovering = await createWebGpuImportsAsync({
    onStatus: message => recoveryStatuses.push(message),
  });
  resolveLost({ reason: "unknown", message: "simulated device loss" });
  for (let index = 0; index < 50; index += 1) {
    if (recoveryStatuses.some(message => message.includes("switched to Canvas2D"))) break;
    await new Promise(resolve => setTimeout(resolve, 0));
  }
  assert(
    recoveryStatuses.filter(message => message.includes("recovery attempt")).length === 2,
    "device loss should attempt WebGPU recovery twice",
  );
  assert(
    recovering.__moui_recovery_diagnostics().state === "fallback-to-canvas2d",
    "device loss should switch the stable imports proxy to Canvas2D",
  );
  assert(
    recovering.__moui_recovery_diagnostics().readbackCount === 0,
    "WebGPU recovery diagnostics should preserve zero readback",
  );

  const fallbackStatuses = [];
  const fallback = await createWebGpuImportsAsync({
    forceUnavailable: true,
    onStatus: message => fallbackStatuses.push(message),
  });
  assert(
    fallbackStatuses.some(message => message.includes("Canvas2D renderer")),
    "forced unavailable path should report Canvas2D fallback",
  );
  assert(
    fallback.webgpu_available() === true && fallback.can_render() === true,
    "Canvas2D fallback should expose a render-capable webgpu-compatible import surface",
  );
  const canvasId = fallback.begin_create_string();
  for (const ch of "canvas") {
    fallback.string_append_char(canvasId, ch.codePointAt(0));
  }
  const finishedCanvasId = fallback.finish_create_string(canvasId);
  const surface = fallback.create_surface(finishedCanvasId, 160, 120, 2);
  assert(surface > 0, "Canvas2D fallback should create a surface through dynamic import");
  assert(
    fallback.create_surface(finishedCanvasId, 160, 120, 2) === 0,
    "Canvas2D string handles should be consumed after one host call",
  );
  assert(canvas.width === 640 && canvas.height === 480, "Canvas2D fallback should size canvas with host DPR");
  const renderer = fallback.create_renderer(surface);
  assert(renderer > 0, "Canvas2D fallback should create a renderer for the surface");
  assert(
    fallback.begin_frame(renderer, 160, 120) === 0,
    "Canvas2D fallback should begin a frame at the logical size",
  );
  const textHandle = value => {
    const handle = fallback.begin_create_string();
    for (const ch of value) fallback.string_append_char(handle, ch.codePointAt(0));
    return fallback.finish_create_string(handle);
  };
  const measure = (text, spacing, features) =>
    fallback.measure_text_width(
      textHandle(text),
      textHandle("system-ui"),
      textHandle("normal"),
      16,
      400,
      spacing,
      features === undefined ? undefined : textHandle(features),
    );
  const plainTextWidth = measure("ABC", 0);
  assert(plainTextWidth === 24, `Canvas2D fallback plain width changed: ${plainTextWidth}`);
  assert(
    measure("ABC", 4) === plainTextWidth + 8,
    "Canvas2D fallback should add one tracking gap per cluster boundary",
  );
  assert(measure("A", 4) === 8, "Canvas2D fallback must not track a single cluster");
  const draw = (text, spacing, features) =>
    fallback.draw_text(
      renderer,
      textHandle(text),
      0,
      0,
      100,
      20,
      textHandle("system-ui"),
      textHandle("normal"),
      16,
      400,
      0,
      0,
      0,
      255,
      0,
      spacing,
      features === undefined ? undefined : textHandle(features),
    );
  const drawnFontPx = () => {
    const match = /([\d.]+)px/.exec(canvas.last2d.font ?? "");
    return match ? Number(match[1]) : NaN;
  };
  const drawStatus = draw("ABC", 4);
  assert(drawStatus === 0, `Canvas2D fallback should draw tracked text, got ${drawStatus}`);
  // The canvas is a physical-pixel buffer, so tracking has to be multiplied by
  // the same factor the font size gets; comparing against the drawn font keeps
  // this true whatever the renderer scale turns out to be.
  const expectedTracking = 4 * (drawnFontPx() / 16);
  assert(
    canvas.last2d.letterSpacing === `${expectedTracking}px`,
    `Canvas2D tracking should scale with the font (font=${canvas.last2d.font}, tracking=${canvas.last2d.letterSpacing})`,
  );
  assert(draw("ABC", 0) === 0, "Canvas2D fallback should redraw untracked text");
  assert(
    canvas.last2d.letterSpacing === "0px",
    `Canvas2D fallback must reset tracking on the next run, got ${canvas.last2d.letterSpacing}`,
  );
  const featureMeasure = measure("123", 0, "tnum=1");
  assert(
    featureMeasure === 24 + 2,
    `Canvas2D feature measurement should reach measureText, got ${featureMeasure}`,
  );
  assert(
    measureFeatureSettings.at(-1) === '"tnum" 1',
    `expected tnum settings on Canvas2D measure, got ${measureFeatureSettings.at(-1)}`,
  );
  assert(
    !measureFeatureSettings.includes('"kern" 0, "liga" 0, "clig" 0, "calt" 0'),
    "Canvas2D measurement must not use the old hardcoded disabled-feature override",
  );
  assert(draw("fi", 0, "liga=0") === 0, "Canvas2D feature draw failed");
  assert(
    canvas.last2d.fontFeatureSettings === '"liga" 0',
    `expected liga=0 on Canvas2D draw, got ${canvas.last2d.fontFeatureSettings}`,
  );
  assert(
    canvas.last2d.fontKerning === "normal" &&
      canvas.last2d.fontVariantLigatures === "normal",
    "Canvas2D draw must keep default kerning/ligature policies",
  );
  assert(
    fillFeatureSettings.includes('"liga" 0'),
    "Canvas2D fillText must receive the feature settings",
  );
  assert(draw("fi", 0) === 0, "Canvas2D untracked draw failed");
  assert(
    canvas.last2d.fontFeatureSettings === "normal",
    `Canvas2D must reset feature settings on the next run, got ${canvas.last2d.fontFeatureSettings}`,
  );
} finally {
  restoreGlobal("document", previousDocument);
  restoreGlobal("window", previousWindow);
  restoreGlobal("navigator", previousNavigator);
  restoreGlobal("HTMLCanvasElement", previousHtmlCanvasElement);
  restoreGlobal("GPUTextureUsage", previousGpuTextureUsage);
}

console.log("web Canvas2D lazy fallback tests: ok");
