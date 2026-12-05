export const splitBrowserProduct = product => {
  const [name, ...versionParts] = `${product ?? ""}`.split("/");
  return {
    product: name || "unknown",
    version: versionParts.join("/") || "unknown",
  };
};

export const inferBrowserIdentity = (product, userAgent) => {
  if (product.includes("Edg") || userAgent.includes("Edg/")) {
    return { family: "edge", engine: "chromium" };
  }
  if (product.includes("Firefox") || userAgent.includes("Firefox/")) {
    return { family: "firefox", engine: "gecko" };
  }
  if (product.includes("Chromium") || userAgent.includes("Chromium")) {
    return { family: "chromium", engine: "chromium" };
  }
  if (product.includes("Chrome") || userAgent.includes("Chrome/")) {
    return { family: "chrome", engine: "chromium" };
  }
  if (product.includes("Safari") || userAgent.includes("Safari/")) {
    return { family: "safari", engine: "webkit" };
  }
  return { family: "unknown", engine: "unknown" };
};

export const observedPresenterRoute = targets => {
  const signals = targets.map(target => target?.runtimeSignals ?? {});
  if (signals.some(signal => signal.webGpuDeviceReady === true)) {
    return "browser-webgpu";
  }
  if (signals.some(signal => signal.canvas2dFallback === true)) {
    return "browser-canvas2d";
  }
  return "unavailable";
};
