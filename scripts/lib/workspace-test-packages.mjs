const PLATFORM_TAG_ALIASES = new Map([
  ["macos", "macos"],
  ["ios", "ios"],
  ["linux", "linux"],
  ["windows", "windows"],
  ["win32", "windows"],
  ["android", "android"],
  ["harmonyos", "harmonyos"],
  ["wechat", "wechat"],
]);

const HOST_TAGS = new Map([
  ["darwin", "macos"],
  ["macos", "macos"],
  ["linux", "linux"],
  ["win32", "windows"],
  ["windows", "windows"],
  ["android", "android"],
  ["ios", "ios"],
  ["harmonyos", "harmonyos"],
  ["wechat", "wechat"],
]);

// Provider package names do not carry a platform directory, so map their
// implementation aliases to the host that owns the native text backend.
const PROVIDER_TAGS = new Map([
  ["moui_text_providers/coretext", "macos"],
  ["moui_text_providers/directwrite", "windows"],
  ["moui_text_providers/fontconfig", "linux"],
]);

const MANIFEST_IMPORT_RE =
  /\b(?:wzzc-dev\/)?(?:window|moui\/backend|moui_3d\/backend|moui_webview\/backend)\/(macos|linux|windows|ios|android|harmonyos|wechat)\b/g;
const MANIFEST_STUB_RE =
  /["']((?:macos|linux|windows|win32|ios|android|harmonyos|wechat)_[A-Za-z0-9_.-]*\.(?:c|cc|cpp|m|mm|mbt))["']/g;

const normalizePackagePath = packagePath =>
  packagePath
    .replaceAll("\\", "/")
    .replace(/^(\.\/)+/, "")
    .replace(/\/+$/, "")
    .toLowerCase();

export const hostPlatformTag = platform =>
  HOST_TAGS.get(String(platform).toLowerCase()) ?? null;

export const packagePlatformTags = (packagePath, manifestText = "") => {
  const normalized = normalizePackagePath(packagePath);
  const tags = new Set();
  for (const [providerPath, tag] of PROVIDER_TAGS) {
    if (normalized === providerPath || normalized.startsWith(`${providerPath}/`)) {
      tags.add(tag);
    }
  }
  for (const segment of normalized.split("/")) {
    for (const [alias, tag] of PLATFORM_TAG_ALIASES) {
      if (segment === alias || segment.startsWith(`${alias}_`) || segment.endsWith(`_${alias}`)) {
        tags.add(tag);
      }
    }
  }
  for (const match of manifestText.matchAll(MANIFEST_IMPORT_RE)) {
    tags.add(match[1]);
  }
  for (const match of manifestText.matchAll(MANIFEST_STUB_RE)) {
    const alias = match[1].split("_")[0];
    tags.add(PLATFORM_TAG_ALIASES.get(alias) ?? alias);
  }
  return [...tags].sort();
};

export const selectHostPackages = (packages, platform = process.platform, manifests = new Map()) => {
  const hostTag = hostPlatformTag(platform);
  const selected = [];
  const skipped = [];
  for (const packagePath of packages) {
    const hostTags = packagePlatformTags(packagePath, manifests.get(packagePath) ?? "");
    if (hostTags.length === 0 || hostTags.includes(hostTag)) {
      selected.push(packagePath);
    } else {
      skipped.push({ packagePath, hostTags });
    }
  }
  return { hostTag, selected, skipped };
};
