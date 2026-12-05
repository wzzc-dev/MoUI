#!/usr/bin/env node

import assert from "node:assert/strict";
import { test } from "node:test";

import {
  evaluateLinuxGpuHost,
  hostCheckReport,
  isPhysicalGpuDeviceType,
  parseVulkanDeviceTypes,
  REQUIRED_HOST_PREREQUISITES,
} from "./lib/linux-host-prerequisites.mjs";

const host = overrides => ({
  renderNodes: ["/dev/dri/renderD128"],
  driEntries: ["card0", "renderD128"],
  waylandDisplay: "wayland-0",
  waylandSocketPath: "/run/user/1000/wayland-0",
  waylandSocketExists: true,
  vulkanInfoAvailable: true,
  vulkanInfoStatus: 0,
  vulkanDeviceTypes: ["PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU"],
  ...overrides,
});

test("a matching render-node, Wayland, and Vulkan GPU host passes", () => {
  const result = evaluateLinuxGpuHost(host());
  assert.equal(result.ok, true);
  assert.equal(result.checks.length, 3);
  assert.deepEqual(result.renderNodes, ["/dev/dri/renderD128"]);
  assert.match(hostCheckReport(result)[0], /passed/);
});

test("a display-only VM without /dev/dri/renderD* fails closed", () => {
  const result = evaluateLinuxGpuHost(
    host({ renderNodes: [], driEntries: ["card0", "by-path"] }),
  );
  assert.equal(result.ok, false);
  assert.equal(result.checks[0].id, "render_node");
  assert.equal(result.checks[0].ok, false);
  assert.match(result.checks[0].observed, /bochs|card0/);
  const report = hostCheckReport(result).join("\n");
  assert.match(report, /DRM render node/);
  assert.match(report, /reproduce host check/i);
  assert.match(report, /--host-check-only/);
  assert.match(report, /fails closed/);
});

test("a missing Wayland socket fails even when Vulkan and DRM are present", () => {
  const result = evaluateLinuxGpuHost(
    host({ waylandSocketExists: false }),
  );
  assert.equal(result.ok, false);
  assert.equal(result.checks[1].id, "wayland_socket");
  assert.match(result.checks[1].observed, /not a socket/);
});

test("missing vulkaninfo fails with an installable remedy", () => {
  const result = evaluateLinuxGpuHost(
    host({
      vulkanInfoAvailable: false,
      vulkanInfoStatus: 1,
      vulkanDeviceTypes: [],
    }),
  );
  assert.equal(result.ok, false);
  assert.equal(result.checks[2].id, "vulkan_gpu");
  assert.match(result.checks[2].observed, /not installed/);
  assert.match(result.checks[2].remedy, /vulkan-tools/);
});

test("a CPU-only Vulkan device cannot satisfy the GPU prerequisite", () => {
  const result = evaluateLinuxGpuHost(
    host({ vulkanDeviceTypes: ["PHYSICAL_DEVICE_TYPE_CPU"] }),
  );
  assert.equal(result.ok, false);
  assert.equal(result.checks[2].ok, false);
  assert.match(result.checks[2].observed, /physical GPU count=0/);
});

test("Vulkan summary device types are parsed and classified", () => {
  const types = parseVulkanDeviceTypes(
    [
      "Devices:",
      "  deviceType = PHYSICAL_DEVICE_TYPE_CPU",
      "  deviceType = PHYSICAL_DEVICE_TYPE_DISCRETE_GPU",
      "  deviceType = PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU",
    ].join("\n"),
  );
  assert.deepEqual(types, [
    "PHYSICAL_DEVICE_TYPE_CPU",
    "PHYSICAL_DEVICE_TYPE_DISCRETE_GPU",
    "PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU",
  ]);
  assert.equal(isPhysicalGpuDeviceType("PHYSICAL_DEVICE_TYPE_CPU"), false);
  assert.equal(
    isPhysicalGpuDeviceType("PHYSICAL_DEVICE_TYPE_DISCRETE_GPU"),
    true,
  );
  assert.equal(REQUIRED_HOST_PREREQUISITES.length, 3);
});
