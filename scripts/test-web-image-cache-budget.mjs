#!/usr/bin/env node

import { createWebGpuImports } from "../moui_web_renderer/runtime.js";
import { createCanvas2dImports } from "../moui_web_renderer/canvas2d_runtime.js";

globalThis.GPUBufferUsage = { VERTEX: 1, COPY_DST: 2 };
globalThis.GPUTextureUsage = {
  RENDER_ATTACHMENT: 1,
  TEXTURE_BINDING: 2,
  COPY_SRC: 4,
  COPY_DST: 8,
};

const MIB = 1024 * 1024;
const IMAGE_BUDGET = 32 * MIB;
const imagePlans = new Map();
const imageRequestCounts = new Map();

const planImage = (source, plan) => {
  imagePlans.set(source, plan);
};

class FakeImage {
  constructor() {
    this.complete = false;
    this.naturalWidth = 0;
    this.naturalHeight = 0;
    this.width = 0;
    this.height = 0;
  }

  set src(value) {
    this.value = value;
    imageRequestCounts.set(value, (imageRequestCounts.get(value) ?? 0) + 1);
    const plan = imagePlans.get(value) ?? { width: 64, height: 64 };
    if (plan.fail) {
      this.onerror?.();
      return;
    }
    this.naturalWidth = plan.width;
    this.naturalHeight = plan.height;
    this.width = plan.width;
    this.height = plan.height;
    this.complete = true;
    this.onload?.();
  }
}

class FakeDomElement {
  constructor(tagName) {
    this.tagName = `${tagName ?? ""}`.toUpperCase();
    this.style = {};
    this.dataset = {};
    this.className = "";
    this.children = [];
    this.parentElement = null;
  }

  appendChild(child) {
    child.remove?.();
    this.children.push(child);
    child.parentElement = this;
    return child;
  }

  remove() {
    if (!this.parentElement) return;
    this.parentElement.children = this.parentElement.children.filter(child => child !== this);
    this.parentElement = null;
  }

  setAttribute() {}

  addEventListener() {}
}

const fakeWebGpuContext = {
  configure() {},
  getCurrentTexture() {
    return {
      createView() {
        return {};
      },
    };
  },
};

class FakeCanvas {
  constructor() {
    this.width = 64;
    this.height = 64;
    this.style = {};
    this.parentElement = null;
  }

  getContext(kind) {
    if (kind === "webgpu") return fakeWebGpuContext;
    if (kind !== "2d") return null;
    this.context2d ??= {
      globalAlpha: 1,
      fillStyle: "",
      imageSmoothingEnabled: false,
      imageSmoothingQuality: "low",
      font: "",
      drawImage() {},
      fillRect() {},
      fillText() {},
      measureText(text) {
        return { width: `${text ?? ""}`.length * 8 };
      },
      setTransform() {},
    };
    return this.context2d;
  }
}

const fakePass = {
  setScissorRect() {},
  setPipeline() {},
  setVertexBuffer() {},
  setBindGroup() {},
  draw() {},
  end() {},
};

const fakePipeline = {
  getBindGroupLayout() {
    return {};
  },
};

const fakeDevice = {
  createShaderModule() {
    return {};
  },
  createRenderPipeline() {
    return fakePipeline;
  },
  createSampler() {
    return {};
  },
  createTexture() {
    return {
      createView() {
        return {};
      },
      destroy() {},
    };
  },
  createBindGroup() {
    return {};
  },
  createBuffer() {
    return {};
  },
  createCommandEncoder() {
    return {
      beginRenderPass() {
        return fakePass;
      },
      copyTextureToTexture() {},
      finish() {
        return {};
      },
    };
  },
  queue: {
    writeBuffer() {},
    writeTexture() {},
    copyExternalImageToTexture() {},
    submit() {},
  },
};

const canvasById = new Map();
globalThis.HTMLCanvasElement = FakeCanvas;
globalThis.Image = FakeImage;
globalThis.window = {
  devicePixelRatio: 1,
  innerWidth: 320,
  innerHeight: 240,
};
globalThis.document = {
  body: new FakeDomElement("body"),
  createElement(tagName) {
    return tagName === "canvas" ? new FakeCanvas() : new FakeDomElement(tagName);
  },
  getElementById(id) {
    return canvasById.get(id) ?? null;
  },
};

const assert = (condition, message) => {
  if (!condition) throw new Error(message);
};

const assertBudget = (stats, label) => {
  assert(stats.maxBytes === IMAGE_BUDGET, `${label}: default budget must be 32 MiB`);
  assert(stats.bytes <= IMAGE_BUDGET, `${label}: resident bytes ${stats.bytes} exceed ${IMAGE_BUDGET}`);
};

const makeString = (imports, value) => {
  const handle = imports.begin_create_string();
  for (const char of value) imports.string_append_char(handle, char.codePointAt(0));
  return imports.finish_create_string(handle);
};

const createSurfaceAndRenderer = (imports, canvasId) => {
  const canvas = new FakeCanvas();
  canvasById.set(canvasId, canvas);
  const surface = imports.create_surface(makeString(imports, canvasId), 320, 240, 1);
  assert(surface > 0, `${canvasId}: expected a surface`);
  const renderer = imports.create_renderer(surface);
  assert(renderer > 0, `${canvasId}: expected a renderer`);
  return renderer;
};

const drawImage = (imports, renderer, source, width = 64, height = 64) => {
  const result = imports.draw_image(
    renderer,
    makeString(imports, source),
    0,
    0,
    width,
    height,
    1,
    0,
  );
  assert(result === 0, `${source}: draw_image failed`);
};

const resetPlans = () => {
  imagePlans.clear();
};

const testWebGpuBudget = () => {
  resetPlans();
  const imports = createWebGpuImports({ device: fakeDevice, format: "rgba8unorm" });
  const renderer = createSurfaceAndRenderer(imports, "webgpu-cache");

  const sources = ["a", "b", "c", "d", "e", "f", "g", "h"].map(name => `gpu-${name}.png`);
  for (const source of sources) planImage(source, { width: 1024, height: 1024 });
  for (const source of sources.slice(0, 7)) drawImage(imports, renderer, source);
  drawImage(imports, renderer, sources[0]);
  drawImage(imports, renderer, sources[7]);

  const stats = imports.__moui_image_cache_stats(renderer);
  assertBudget(stats, "WebGPU LRU");
  assert(stats.entries === 7, `WebGPU LRU: expected 7 resident entries, got ${stats.entries}`);
  assert(!stats.lru.includes(sources[1]), "WebGPU LRU: least-recently-used entry was not evicted");
  assert(stats.lru[stats.lru.length - 1] === sources[7], "WebGPU LRU: newest entry is not most recent");
  assert(stats.lru[stats.lru.length - 2] === sources[0], "WebGPU LRU: repaint did not refresh LRU order");
  assert(imports.image_resource_status(renderer, makeString(imports, sources[1])) === 0, "WebGPU LRU: evicted source still claims a resource");

  imports.renderer_reset_image_cache(renderer);
  planImage("gpu-small.png", { width: 8, height: 8 });
  planImage("gpu-oversized.png", { width: 4096, height: 4096 });
  drawImage(imports, renderer, "gpu-small.png");
  drawImage(imports, renderer, "gpu-oversized.png");
  const oversized = imports.__moui_image_cache_stats(renderer);
  assert(oversized.bytes > IMAGE_BUDGET, "WebGPU oversized: fixture must exceed the budget");
  assert(oversized.entries === 1, "WebGPU oversized: entry must remain alone");
  assert(oversized.lru.length === 1 && oversized.lru[0] === "gpu-oversized.png", "WebGPU oversized: LRU must contain only the oversized entry");

  planImage("gpu-failed.png", { fail: true });
  drawImage(imports, renderer, "gpu-failed.png");
  const disposedStats = (() => {
    imports.renderer_dispose(renderer);
    return imports.__moui_image_cache_stats(renderer);
  })();
  assert(disposedStats.bytes === 0, "WebGPU dispose: byte accounting was not cleared");
  assert(disposedStats.entries === 0, "WebGPU dispose: images map was not cleared");
  assert(disposedStats.failed === 0, "WebGPU dispose: failed map was not cleared");
};

const testCanvas2dBudget = () => {
  resetPlans();
  const imports = createCanvas2dImports();
  const renderer = createSurfaceAndRenderer(imports, "canvas2d-cache");

  const sources = ["a", "b", "c", "d", "e", "f", "g", "h"].map(name => `2d-${name}.png`);
  for (const source of sources) planImage(source, { width: 1024, height: 1024 });
  for (const source of sources.slice(0, 7)) drawImage(imports, renderer, source);
  drawImage(imports, renderer, sources[0]);
  drawImage(imports, renderer, sources[7]);

  const stats = imports.__moui_image_cache_stats(renderer);
  assertBudget(stats, "Canvas2D LRU");
  assert(stats.entries === 7, `Canvas2D LRU: expected 7 resident entries, got ${stats.entries}`);
  assert(!stats.lru.includes(sources[1]), "Canvas2D LRU: least-recently-used entry was not evicted");
  assert(stats.lru[stats.lru.length - 1] === sources[7], "Canvas2D LRU: newest entry is not most recent");
  assert(stats.lru[stats.lru.length - 2] === sources[0], "Canvas2D LRU: repaint did not refresh LRU order");

  imports.renderer_reset_image_cache(renderer);
  planImage("2d-small.png", { width: 8, height: 8 });
  planImage("2d-oversized.png", { width: 4096, height: 4096 });
  drawImage(imports, renderer, "2d-small.png");
  drawImage(imports, renderer, "2d-oversized.png");
  const oversized = imports.__moui_image_cache_stats(renderer);
  assert(oversized.bytes > IMAGE_BUDGET, "Canvas2D oversized: fixture must exceed the budget");
  assert(oversized.entries === 1, "Canvas2D oversized: entry must remain alone");
  assert(oversized.lru.length === 1 && oversized.lru[0] === "2d-oversized.png", "Canvas2D oversized: LRU must contain only the oversized entry");

  for (let index = 0; index < 300; index += 1) {
    const source = `2d-fail-${index}.png`;
    planImage(source, { fail: true });
    drawImage(imports, renderer, source);
  }
  const failed = imports.__moui_image_cache_stats(renderer);
  assert(failed.failed === 256, `Canvas2D failures: expected 256 retained failures, got ${failed.failed}`);
  assert(!failed.failedSources.includes("2d-fail-0.png"), "Canvas2D failures: oldest failure was not evicted");
  assert(failed.failedSources[0] === "2d-fail-44.png", "Canvas2D failures: wrong least-recently-failed order");

  planImage("2d-fail-0.png", { width: 256, height: 128 });
  drawImage(imports, renderer, "2d-fail-0.png");
  drawImage(imports, renderer, "2d-fail-0.png");
  assert(imageRequestCounts.get("2d-fail-0.png") === 2, "Canvas2D failures: evicted source was not retried");
  assert(imports.image_resource_status(renderer, makeString(imports, "2d-fail-0.png")) === 2, "Canvas2D failures: retried source did not become ready");

  imports.renderer_reset_image_cache(renderer);
  const reset = imports.__moui_image_cache_stats(renderer);
  assert(reset.bytes === 0, "Canvas2D reset: byte accounting was not cleared");
  assert(reset.entries === 0 && reset.loaded === 0 && reset.failed === 0, "Canvas2D reset: image maps were not cleared");

  planImage("2d-dispose.png", { width: 16, height: 16 });
  drawImage(imports, renderer, "2d-dispose.png");
  imports.renderer_dispose(renderer);
  const disposed = imports.__moui_image_cache_stats(renderer);
  assert(disposed.bytes === 0, "Canvas2D dispose: byte accounting was not cleared");
  assert(disposed.entries === 0 && disposed.loaded === 0 && disposed.failed === 0, "Canvas2D dispose: image maps were not cleared");
};

testWebGpuBudget();
testCanvas2dBudget();
console.log("web image cache budget tests passed");
