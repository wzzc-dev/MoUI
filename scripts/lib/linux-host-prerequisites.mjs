export const HOST_CHECK_REPRO_COMMAND =
  "bash scripts/linux-platform-evidence.sh --host-check-only " +
  "--log-dir artifacts/platform-evidence/linux";

export const FULL_EVIDENCE_REPRO_COMMAND =
  "bash scripts/linux-platform-evidence.sh --skia-provider release " +
  "--link-mode static";

export const REQUIRED_HOST_PREREQUISITES = Object.freeze([
  "a DRM render node at /dev/dri/renderD*",
  "a live Wayland compositor socket",
  "vulkaninfo --summary with a non-CPU Vulkan physical device",
]);

export const parseVulkanDeviceTypes = text =>
  [...text.matchAll(/\bdeviceType\s*=\s*([A-Za-z0-9_]+)/g)].map(
    match => match[1],
  );

export const isPhysicalGpuDeviceType = deviceType =>
  typeof deviceType === "string" &&
  deviceType.length > 0 &&
  !/^PHYSICAL_DEVICE_TYPE_CPU$/i.test(deviceType);

const check = (id, label, ok, expected, observed, remedy) => ({
  id,
  label,
  ok,
  expected,
  observed,
  remedy,
});

export const evaluateLinuxGpuHost = input => {
  const renderNodes = Array.isArray(input.renderNodes)
    ? input.renderNodes.filter(Boolean)
    : [];
  const driEntries = Array.isArray(input.driEntries)
    ? input.driEntries
    : [];
  const waylandDisplay = `${input.waylandDisplay ?? ""}`.trim();
  const waylandSocketPath = `${input.waylandSocketPath ?? ""}`.trim();
  const vulkanDeviceTypes = Array.isArray(input.vulkanDeviceTypes)
    ? input.vulkanDeviceTypes
    : [];
  const physicalVulkanDevices = vulkanDeviceTypes.filter(isPhysicalGpuDeviceType);

  const renderNodeObserved =
    renderNodes.length > 0
      ? renderNodes.join(", ")
      : `/dev/dri/renderD* not found (entries: ${
          driEntries.length > 0 ? driEntries.join(", ") : "<none>"
        })`;
  const waylandObserved = !waylandDisplay
    ? "WAYLAND_DISPLAY is unset"
    : !waylandSocketPath
      ? `WAYLAND_DISPLAY=${waylandDisplay} has no resolvable socket path`
      : input.waylandSocketExists
        ? `${waylandDisplay} at ${waylandSocketPath}`
        : `${waylandDisplay} is not a socket at ${waylandSocketPath}`;
  const vulkanObserved = !input.vulkanInfoAvailable
    ? "vulkaninfo is not installed"
    : input.vulkanInfoStatus !== 0
      ? `vulkaninfo --summary exited ${input.vulkanInfoStatus}`
      : vulkanDeviceTypes.length === 0
        ? "vulkaninfo --summary reported no deviceType entries"
        : `vulkaninfo --summary deviceType=${
            vulkanDeviceTypes.join(",")
          } (physical GPU count=${physicalVulkanDevices.length})`;

  const checks = [
    check(
      "render_node",
      "DRM render node",
      renderNodes.length > 0,
      "at least one /dev/dri/renderD* node from a real GPU driver",
      renderNodeObserved,
      "run on a matching GPU host (not a bochs/virtio display-only VM); install the vendor DRM driver and confirm /dev/dri/renderD128 appears",
    ),
    check(
      "wayland_socket",
      "Wayland compositor socket",
      Boolean(waylandDisplay && waylandSocketPath && input.waylandSocketExists),
      "a live Wayland compositor socket referenced by WAYLAND_DISPLAY under XDG_RUNTIME_DIR",
      waylandObserved,
      "start a Wayland compositor (for example Weston) or run inside a matching Wayland desktop session; then export WAYLAND_DISPLAY and XDG_RUNTIME_DIR",
    ),
    check(
      "vulkan_gpu",
      "Vulkan physical GPU",
      Boolean(
        input.vulkanInfoAvailable &&
          input.vulkanInfoStatus === 0 &&
          physicalVulkanDevices.length > 0,
      ),
      "vulkaninfo --summary exits 0 and lists a non-CPU physical device",
      vulkanObserved,
      "install vulkan-tools plus the vendor Vulkan driver (mesa-vulkan-drivers is only sufficient when it exposes a non-CPU physical device)",
    ),
  ];

  return {
    ok: checks.every(entry => entry.ok),
    checks,
    renderNodes,
    driEntries,
    waylandDisplay,
    waylandSocketPath,
    vulkanDeviceTypes,
    physicalVulkanDevices,
  };
};

export const hostCheckReport = result => {
  const lines = [
    `Linux GPU/Wayland host prerequisite check: ${
      result.ok ? "passed" : "failed"
    }`,
  ];
  for (const entry of result.checks) {
    lines.push(`  ${entry.ok ? "PASS" : "FAIL"} ${entry.label}`);
    lines.push(`    expected: ${entry.expected}`);
    lines.push(`    observed: ${entry.observed}`);
    if (!entry.ok) {
      lines.push(`    remedy: ${entry.remedy}`);
    }
  }
  lines.push("Required host:");
  for (const prerequisite of REQUIRED_HOST_PREREQUISITES) {
    lines.push(`  - ${prerequisite}`);
  }
  lines.push(
    `Reproduce host check: ${HOST_CHECK_REPRO_COMMAND}`,
    `Run full evidence on a matching host: ${FULL_EVIDENCE_REPRO_COMMAND}`,
  );
  if (!result.ok) {
    lines.push(
      "The gate fails closed: no build or first-frame claim is recorded without these prerequisites.",
    );
  }
  return lines;
};
