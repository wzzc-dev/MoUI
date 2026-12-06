#!/usr/bin/env node

import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { relative, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const DEFAULT_PROBE = "checks/accessibility-probe.json";
const DEFAULT_WORK_PACKAGES = "checks/accessibility-work-packages.json";
const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));
const SEMANTICS_CONTRACT_PATH = "moui/core/semantics.mbt";
const REQUIRED_WORK_PACKAGES = Array.from(
  { length: 10 },
  (_, index) => `NA-${String(index).padStart(2, "0")}`,
);
const REQUIRED_PROBE_IDS = [
  "a11y.button",
  "a11y.checkbox",
  "a11y.slider",
  "a11y.textfield",
  "a11y.dialog",
  "a11y.tree",
  "a11y.grid",
  "a11y.scroll",
  "a11y.status",
  "a11y.alert",
  "a11y.image",
  "a11y.separator",
];
const REQUIRED_PLATFORM_QUERIES = ["web", "macos", "windows", "linux"];
const REQUIRED_EVIDENCE_FIELDS = [
  "level",
  "commit",
  "host",
  "os",
  "architecture",
  "window",
  "backend",
  "generations",
  "semanticsCommits",
  "nativeTree",
  "actions",
  "keyboardFocus",
  "accessibilityFocus",
  "announcements",
  "environment",
  "result",
  "failures",
  "unverifiedCapabilities",
];
const REQUIRED_SCREEN_READER_FIELDS = [
  "screenReader",
  "navigation",
  "spokenOutput",
  "structuralEvidence",
];
const SCREEN_READER_ARTIFACT_KINDS = new Set([
  "voiceover-transcript",
  "voiceover-status-start",
  "voiceover-status-end",
  "ax-l2-manifest",
  "audio-recording",
  "voiceover-caption-screenshot",
]);
const BLOCKED_ARTIFACT_KINDS = new Set([
  "voiceover-status",
  "voiceover-session-transcript",
]);
const SPOKEN_OUTPUT_SOURCES = new Set([
  "listened",
  "recorded-audio",
  "voiceover-speech-log",
  "voiceover-caption-ocr",
]);
const PLACEHOLDER_TEXTS = new Set([
  "todo",
  "tbd",
  "unknown",
  "n/a",
  "na",
  "placeholder",
  "example",
  "sample",
]);
const REQUIRED_HANDOFF_FIELDS = [
  "task",
  "changed_files",
  "tests",
  "api_diff",
  "evidence",
  "known_gaps",
  "blocked_by",
];
const ALLOWED_SCHEMA_TYPES = new Set([
  "array",
  "boolean",
  "integer",
  "number",
  "object",
  "string",
]);

const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);

const isNonEmptyString = value =>
  typeof value === "string" && value.trim().length > 0;

const isIsoTimestamp = value =>
  isNonEmptyString(value) && !Number.isNaN(Date.parse(value));

const isSafeArtifactPath = value =>
  isNonEmptyString(value) &&
  !value.startsWith("/") &&
  !value.includes("..") &&
  value.startsWith("artifacts/");

const push = (failures, path, message) => {
  failures.push(`${path}: ${message}`);
};

const validateStringArray = (
  value,
  path,
  failures,
  { nonEmpty = false, unique = true } = {},
) => {
  if (!Array.isArray(value)) {
    push(failures, path, "must be an array of non-empty strings");
    return [];
  }
  if (nonEmpty && value.length === 0) {
    push(failures, path, "must not be empty");
  }
  const seen = new Set();
  for (const [index, item] of value.entries()) {
    if (typeof item !== "string" || item.length === 0) {
      push(failures, `${path}[${index}]`, "must be a non-empty string");
      continue;
    }
    if (unique && seen.has(item)) {
      push(failures, path, `contains duplicate value ${JSON.stringify(item)}`);
    }
    seen.add(item);
  }
  return value.filter(item => typeof item === "string" && item.length > 0);
};

const validateSchemaDescriptor = (schema, path, failures) => {
  if (!isObject(schema)) {
    push(failures, path, "must be a schema object");
    return;
  }
  if (!ALLOWED_SCHEMA_TYPES.has(schema.type)) {
    push(failures, `${path}.type`, "must be a supported JSON value type");
    return;
  }
  if (schema.enum !== undefined) {
    if (!Array.isArray(schema.enum) || schema.enum.length === 0) {
      push(failures, `${path}.enum`, "must be a non-empty array");
    } else if (new Set(schema.enum.map(value => JSON.stringify(value))).size !== schema.enum.length) {
      push(failures, `${path}.enum`, "must not contain duplicate values");
    }
  }
  if (schema.type === "array") {
    if (!isObject(schema.items)) {
      push(failures, `${path}.items`, "is required for array schemas");
    } else {
      validateSchemaDescriptor(schema.items, `${path}.items`, failures);
    }
  }
  if (schema.type !== "object") return;
  if (schema.additionalProperties !== undefined &&
      typeof schema.additionalProperties !== "boolean") {
    push(failures, `${path}.additionalProperties`, "must be boolean");
  }
  if (schema.properties !== undefined && !isObject(schema.properties)) {
    push(failures, `${path}.properties`, "must be an object");
    return;
  }
  const properties = isObject(schema.properties) ? schema.properties : {};
  const required = validateStringArray(
    schema.required ?? [],
    `${path}.required`,
    failures,
  );
  for (const field of required) {
    if (!Object.hasOwn(properties, field)) {
      push(failures, `${path}.properties`, `is missing required field ${field}`);
    }
  }
  for (const [field, childSchema] of Object.entries(properties)) {
    validateSchemaDescriptor(childSchema, `${path}.properties.${field}`, failures);
  }
};

const matchesType = (value, type) => {
  switch (type) {
    case "array": return Array.isArray(value);
    case "boolean": return typeof value === "boolean";
    case "integer": return Number.isInteger(value);
    case "number": return typeof value === "number" && Number.isFinite(value);
    case "object": return isObject(value);
    case "string": return typeof value === "string";
    default: return false;
  }
};

const validateValueAgainstSchema = (value, schema, path, failures) => {
  if (!isObject(schema) || !matchesType(value, schema.type)) {
    push(failures, path, `must be of type ${schema?.type ?? "unknown"}`);
    return;
  }
  if (Array.isArray(schema.enum) && !schema.enum.some(item => Object.is(item, value))) {
    push(failures, path, `must be one of ${schema.enum.join(", ")}`);
  }
  if (schema.type === "array") {
    for (const [index, item] of value.entries()) {
      validateValueAgainstSchema(item, schema.items, `${path}[${index}]`, failures);
    }
  }
  if (schema.type !== "object") return;
  const required = Array.isArray(schema.required) ? schema.required : [];
  for (const field of required) {
    if (!Object.hasOwn(value, field)) {
      push(failures, path, `is missing required field ${field}`);
    }
  }
  const properties = isObject(schema.properties) ? schema.properties : {};
  for (const [field, child] of Object.entries(value)) {
    if (Object.hasOwn(properties, field)) {
      validateValueAgainstSchema(child, properties[field], `${path}.${field}`, failures);
    } else if (schema.additionalProperties === false) {
      push(failures, path, `contains unsupported field ${field}`);
    }
  }
};

const globToRegExp = pattern => {
  let source = "^";
  for (const char of pattern) {
    if (char === "*") source += ".*";
    else if ("\\^$+?.()|{}[]".includes(char)) source += `\\${char}`;
    else source += char;
  }
  return new RegExp(`${source}(?:/.*)?$`);
};

const ownerPathMatches = (pattern, path) => globToRegExp(pattern).test(path);

export const validateProbeCatalog = probe => {
  const failures = [];
  const controlIds = new Set();
  if (!isObject(probe)) return ["probe: must be a JSON object"];
  if (probe.schemaVersion !== 1) push(failures, "probe.schemaVersion", "must be 1");
  if (typeof probe.description !== "string" || probe.description.length === 0) {
    push(failures, "probe.description", "is required");
  }
  if (typeof probe.route !== "string" || probe.route.length === 0) {
    push(failures, "probe.route", "is required");
  }
  if (!Array.isArray(probe.controls) || probe.controls.length === 0) {
    push(failures, "probe.controls", "must be a non-empty array");
  } else {
    const ids = new Set();
    for (const [index, control] of probe.controls.entries()) {
      const path = `probe.controls[${index}]`;
      if (!isObject(control)) {
        push(failures, path, "must be an object");
        continue;
      }
      if (typeof control.id !== "string" || !/^a11y\.[a-z][a-z0-9_-]*$/.test(control.id)) {
        push(failures, `${path}.id`, "must use stable a11y.<name> notation");
      } else if (ids.has(control.id)) {
        push(failures, "probe.controls", `contains duplicate id ${control.id}`);
      } else {
        ids.add(control.id);
        controlIds.add(control.id);
      }
      if (typeof control.role !== "string" || control.role.length === 0) {
        push(failures, `${path}.role`, "is required");
      }
      const requiredFields = validateStringArray(
        control.requiredFields,
        `${path}.requiredFields`,
        failures,
      );
      const actions = control.actions === undefined
        ? []
        : validateStringArray(control.actions, `${path}.actions`, failures, { nonEmpty: true });
      for (const action of actions) {
        if (!/^[a-z][a-z0-9_]*$/.test(action)) {
          push(failures, `${path}.actions`, `invalid action name ${action}`);
        }
      }
      if (requiredFields.includes("actions") !== (actions.length > 0)) {
        push(
          failures,
          path,
          "requiredFields must include actions exactly when actions are advertised",
        );
      }
    }
    for (const id of REQUIRED_PROBE_IDS) {
      if (!ids.has(id)) push(failures, "probe.controls", `is missing canonical id ${id}`);
    }
  }
  if (!isObject(probe.screenReaderCoverage)) {
    push(failures, "probe.screenReaderCoverage", "must be an object");
  } else {
    const navigable = validateStringArray(
      probe.screenReaderCoverage.navigable,
      "probe.screenReaderCoverage.navigable",
      failures,
      { nonEmpty: true },
    );
    const structural = validateStringArray(
      probe.screenReaderCoverage.structural,
      "probe.screenReaderCoverage.structural",
      failures,
      { nonEmpty: false },
    );
    const covered = new Set();
    for (const id of navigable) {
      if (!controlIds.has(id)) {
        push(failures, "probe.screenReaderCoverage.navigable", `contains unknown control ${id}`);
      }
      if (covered.has(id)) {
        push(failures, "probe.screenReaderCoverage", `contains duplicate coverage for ${id}`);
      }
      covered.add(id);
    }
    for (const id of structural) {
      if (!controlIds.has(id)) {
        push(failures, "probe.screenReaderCoverage.structural", `contains unknown control ${id}`);
      }
      if (covered.has(id)) {
        push(failures, "probe.screenReaderCoverage", `contains duplicate coverage for ${id}`);
      }
      covered.add(id);
    }
    for (const id of controlIds) {
      if (!covered.has(id)) {
        push(failures, "probe.screenReaderCoverage", `does not classify canonical id ${id}`);
      }
    }
    if (!isObject(probe.screenReaderCoverage.structuralPolicy)) {
      push(failures, "probe.screenReaderCoverage.structuralPolicy", "must be an object");
    } else {
      for (const id of structural) {
        if (!isNonEmptyString(probe.screenReaderCoverage.structuralPolicy[id])) {
          push(
            failures,
            `probe.screenReaderCoverage.structuralPolicy.${id}`,
            "must explain why this control is structurally evidence-only",
          );
        }
      }
    }
  }
  if (!isObject(probe.platformQueries)) {
    push(failures, "probe.platformQueries", "must be an object");
  } else {
    for (const platform of REQUIRED_PLATFORM_QUERIES) {
      if (typeof probe.platformQueries[platform] !== "string" || probe.platformQueries[platform].length === 0) {
        push(failures, `probe.platformQueries.${platform}`, "is required");
      }
    }
  }
  if (!isObject(probe.evidence)) {
    push(failures, "probe.evidence", "must be an object");
  } else {
    if (typeof probe.evidence.artifactRoot !== "string" || !probe.evidence.artifactRoot.startsWith("artifacts/")) {
      push(failures, "probe.evidence.artifactRoot", "must stay under artifacts/");
    }
    validateSchemaDescriptor(
      probe.evidence.manifestSchema,
      "probe.evidence.manifestSchema",
      failures,
    );
    const required = new Set(probe.evidence.manifestSchema?.required ?? []);
    for (const field of REQUIRED_EVIDENCE_FIELDS) {
      if (!required.has(field)) {
        push(failures, "probe.evidence.manifestSchema.required", `is missing ${field}`);
      }
    }
    const screenReaderRequired = validateStringArray(
      probe.evidence.screenReaderRequired,
      "probe.evidence.screenReaderRequired",
      failures,
      { nonEmpty: true },
    );
    for (const field of REQUIRED_SCREEN_READER_FIELDS) {
      if (!screenReaderRequired.includes(field)) {
        push(failures, "probe.evidence.screenReaderRequired", `is missing ${field}`);
      }
      if (!Object.hasOwn(probe.evidence.manifestSchema?.properties ?? {}, field)) {
        push(failures, "probe.evidence.manifestSchema.properties", `is missing ${field}`);
      }
    }
  }
  return failures;
};

const findDependencyCycles = packages => {
  const dependencies = new Map(packages.map(pkg => [pkg.id, pkg.depends_on ?? []]));
  const visiting = new Set();
  const visited = new Set();
  const stack = [];
  const cycles = [];
  const visit = id => {
    if (visiting.has(id)) {
      const start = stack.indexOf(id);
      cycles.push([...stack.slice(start), id].join(" -> "));
      return;
    }
    if (visited.has(id) || !dependencies.has(id)) return;
    visiting.add(id);
    stack.push(id);
    for (const dependency of dependencies.get(id)) visit(dependency);
    stack.pop();
    visiting.delete(id);
    visited.add(id);
  };
  for (const id of dependencies.keys()) visit(id);
  return [...new Set(cycles)];
};

export const validateWorkPackageCatalog = catalog => {
  const failures = [];
  if (!isObject(catalog)) return ["workPackages: must be a JSON object"];
  if (catalog.schemaVersion !== 1) push(failures, "workPackages.schemaVersion", "must be 1");
  if (typeof catalog.description !== "string" || catalog.description.length === 0) {
    push(failures, "workPackages.description", "is required");
  }
  validateSchemaDescriptor(catalog.handoffSchema, "workPackages.handoffSchema", failures);
  const handoffRequired = new Set(catalog.handoffSchema?.required ?? []);
  for (const field of REQUIRED_HANDOFF_FIELDS) {
    if (!handoffRequired.has(field)) {
      push(failures, "workPackages.handoffSchema.required", `is missing ${field}`);
    }
  }
  if (catalog.handoffSchema?.additionalProperties !== false) {
    push(failures, "workPackages.handoffSchema.additionalProperties", "must be false");
  }
  if (!Array.isArray(catalog.packages) || catalog.packages.length === 0) {
    push(failures, "workPackages.packages", "must be a non-empty array");
    return failures;
  }
  const ids = new Set();
  const validPackages = [];
  for (const [index, pkg] of catalog.packages.entries()) {
    const path = `workPackages.packages[${index}]`;
    if (!isObject(pkg)) {
      push(failures, path, "must be an object");
      continue;
    }
    validPackages.push(pkg);
    if (typeof pkg.id !== "string" || !/^NA-\d{2}$/.test(pkg.id)) {
      push(failures, `${path}.id`, "must use NA-xx notation");
    } else if (ids.has(pkg.id)) {
      push(failures, "workPackages.packages", `contains duplicate id ${pkg.id}`);
    } else {
      ids.add(pkg.id);
    }
    validateStringArray(pkg.owner_paths, `${path}.owner_paths`, failures, { nonEmpty: true });
    validateStringArray(pkg.depends_on, `${path}.depends_on`, failures);
    validateStringArray(pkg.validation, `${path}.validation`, failures, { nonEmpty: true });
    if (!new Set(["L0", "L1", "L2", "L3"]).has(pkg.evidence_level)) {
      push(failures, `${path}.evidence_level`, "must be L0, L1, L2, or L3");
    }
    if (typeof pkg.can_parallel !== "boolean") {
      push(failures, `${path}.can_parallel`, "must be boolean");
    }
  }
  for (const id of REQUIRED_WORK_PACKAGES) {
    if (!ids.has(id)) push(failures, "workPackages.packages", `is missing ${id}`);
  }
  for (const pkg of validPackages) {
    for (const dependency of pkg.depends_on ?? []) {
      if (dependency === pkg.id) {
        push(failures, `workPackages.${pkg.id}.depends_on`, "cannot include itself");
      } else if (!ids.has(dependency)) {
        push(failures, `workPackages.${pkg.id}.depends_on`, `references unknown package ${dependency}`);
      }
    }
  }
  for (const cycle of findDependencyCycles(validPackages)) {
    push(failures, "workPackages.packages", `dependency cycle detected: ${cycle}`);
  }
  const semanticsOwners = validPackages.filter(pkg =>
    (pkg.owner_paths ?? []).some(pattern =>
      typeof pattern === "string" && ownerPathMatches(pattern, SEMANTICS_CONTRACT_PATH),
    ),
  );
  if (!semanticsOwners.some(pkg => pkg.id === "NA-01")) {
    push(failures, "workPackages.NA-01.owner_paths", `must own ${SEMANTICS_CONTRACT_PATH}`);
  }
  for (const pkg of semanticsOwners) {
    if (pkg.id !== "NA-01") {
      push(
        failures,
        `workPackages.${pkg.id}.owner_paths`,
        `must not overlap ${SEMANTICS_CONTRACT_PATH}; it is exclusively owned by NA-01`,
      );
    }
  }
  return failures;
};

export const validateHandoff = (handoff, workPackages) => {
  const failures = [];
  validateValueAgainstSchema(handoff, workPackages.handoffSchema, "handoff", failures);
  if (!isObject(handoff)) return failures;
  const pkg = workPackages.packages.find(item => item.id === handoff.task);
  if (!pkg) {
    push(failures, "handoff.task", "must reference a known work package");
    return failures;
  }
  for (const [index, file] of (handoff.changed_files ?? []).entries()) {
    if (typeof file !== "string") continue;
    if (file.startsWith("/") || file.includes("..")) {
      push(failures, `handoff.changed_files[${index}]`, "must be a repository-relative path");
    } else if (!(pkg.owner_paths ?? []).some(pattern => ownerPathMatches(pattern, file))) {
      push(failures, `handoff.changed_files[${index}]`, `is outside ${handoff.task} owner_paths`);
    }
  }
  return failures;
};

const isPlaceholderText = value => {
  const normalized = value.trim().toLowerCase();
  return normalized.length < 2 ||
    PLACEHOLDER_TEXTS.has(normalized) ||
    /^<[^>]+>$/.test(normalized);
};

const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");

const validateArtifactRecords = (
  manifest,
  failures,
  repoRoot,
  artifactKinds,
) => {
  const artifacts = manifest.artifacts;
  if (!Array.isArray(artifacts) || artifacts.length === 0) {
    push(failures, "evidence.artifacts", "must contain at least one artifact");
    return [];
  }
  const seenPaths = new Set();
  const seenKinds = new Set();
  for (const [index, artifact] of artifacts.entries()) {
    const path = `evidence.artifacts[${index}]`;
    if (!isObject(artifact)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!isSafeArtifactPath(artifact.path)) {
      push(failures, `${path}.path`, "must be a repository-relative artifacts/ path");
      continue;
    }
    if (seenPaths.has(artifact.path)) {
      push(failures, "evidence.artifacts", `contains duplicate path ${artifact.path}`);
    }
    seenPaths.add(artifact.path);
    if (!/^[0-9a-f]{64}$/.test(String(artifact.sha256 ?? ""))) {
      push(failures, `${path}.sha256`, "must be a lowercase SHA-256 digest");
    }
    if (!isNonEmptyString(artifact.kind) || !artifactKinds.has(artifact.kind)) {
      push(failures, `${path}.kind`, `must be one of ${[...artifactKinds].join(", ")}`);
    }
    seenKinds.add(artifact.kind);
    if (repoRoot) {
      const absolute = resolve(repoRoot, artifact.path);
      const workspacePath = relative(repoRoot, absolute);
      if (!workspacePath.startsWith("artifacts/")) {
        push(failures, `${path}.path`, "resolves outside the repository artifacts directory");
      } else if (!existsSync(absolute)) {
        push(failures, `${path}.path`, "artifact file does not exist");
      } else if (/^[0-9a-f]{64}$/.test(String(artifact.sha256 ?? "")) &&
          sha256(absolute) !== artifact.sha256) {
        push(failures, `${path}.sha256`, "does not match the artifact file");
      }
    }
  }
  if (!isSafeArtifactPath(manifest.artifactPath)) {
    push(failures, "evidence.artifactPath", "must be a repository-relative artifacts/ path");
  } else if (!seenPaths.has(manifest.artifactPath)) {
    push(failures, "evidence.artifactPath", "must match an entry in evidence.artifacts");
  }
  return artifacts;
};

const validateScreenReaderPermissions = (manifest, failures, allowUnknown) => {
  const permissions = manifest.permissions;
  if (!isObject(permissions)) {
    push(failures, "evidence.permissions", "must be an object");
    return;
  }
  for (const field of [
    "accessibilityTrusted",
    "automationUsed",
    "voiceOverRunningAtBegin",
    "voiceOverRunningAtEnd",
  ]) {
    if (typeof permissions[field] !== "boolean" &&
        !(allowUnknown && permissions[field] === null)) {
      push(failures, `evidence.permissions.${field}`, "must be boolean");
    }
  }
  if (!isNonEmptyString(permissions.automationPermission)) {
    push(
      failures,
      "evidence.permissions.automationPermission",
      "must record whether automation permission was granted, absent, or not required",
    );
  }
  const mode = manifest.screenReaderSession?.mode;
  if (mode === "owner-authorized-assisted") {
    if (permissions.voiceOverControlAutomationUsed !== false) {
      push(
        failures,
        "evidence.permissions.voiceOverControlAutomationUsed",
        "must be false; the session sends ordinary keyboard shortcuts, not VoiceOver control automation",
      );
    }
    if (permissions.keyboardShortcutsSent !== true) {
      push(
        failures,
        "evidence.permissions.keyboardShortcutsSent",
        "must be true for an owner-authorized assisted session",
      );
    }
    if (permissions.captionCaptureAutomationUsed !== true) {
      push(
        failures,
        "evidence.permissions.captionCaptureAutomationUsed",
        "must be true when speech captions are captured through OCR",
      );
    }
  }
};

const validateScreenReaderSession = (manifest, failures, requirePassed) => {
  const session = manifest.screenReaderSession;
  if (!isObject(session)) {
    push(failures, "evidence.screenReaderSession", "must be an object");
    return;
  }
  for (const field of ["mode", "app", "route"]) {
    if (!isNonEmptyString(session[field])) {
      push(failures, `evidence.screenReaderSession.${field}`, "must be a non-empty string");
    }
  }
  if (session.route !== manifest.window) {
    push(
      failures,
      "evidence.screenReaderSession.route",
      "must match the probe window identity",
    );
  }
  if (requirePassed) {
    if (!isIsoTimestamp(session.startedAt) || !isIsoTimestamp(session.endedAt) ||
        Date.parse(session.endedAt) <= Date.parse(session.startedAt)) {
      push(
        failures,
        "evidence.screenReaderSession",
        "passed evidence requires ordered session start/end timestamps",
      );
    }
    if (!Number.isInteger(session.voiceOverPid) || session.voiceOverPid <= 0) {
      push(
        failures,
        "evidence.screenReaderSession.voiceOverPid",
        "passed evidence must identify the observed VoiceOver process",
      );
    }
    if (!isNonEmptyString(session.voiceOverVersion)) {
      push(
        failures,
        "evidence.screenReaderSession.voiceOverVersion",
        "passed evidence must identify the observed VoiceOver version",
      );
    }
  }
};

const validateProvenance = (
  manifest,
  failures,
  repoRoot,
  artifacts,
  requirePassed,
) => {
  const provenance = manifest.provenance;
  if (!isObject(provenance)) {
    push(failures, "evidence.provenance", "must be an object");
    return;
  }
  if (!isIsoTimestamp(provenance.recordedAt)) {
    push(failures, "evidence.provenance.recordedAt", "must be an ISO timestamp");
  }
  if (!isNonEmptyString(provenance.command)) {
    push(failures, "evidence.provenance.command", "must record the evidence command");
  } else if (provenance.command !== manifest.command) {
    push(failures, "evidence.provenance.command", "must match evidence.command");
  }
  const artifactPaths = new Map(artifacts.map(artifact => [artifact.kind, artifact.path]));
  const requireArtifact = (kind, path, message) => {
    if (!isNonEmptyString(path)) {
      push(failures, `evidence.provenance.${kind}`, message);
    } else if (artifactPaths.get(kind) !== path) {
      push(
        failures,
        `evidence.provenance.${kind}`,
        `must match the ${kind} artifact path`,
      );
    }
  };
  if (!requirePassed) {
    requireArtifact(
      "voiceover-status",
      provenance.statusPath,
      "must identify the recorded VoiceOver status artifact",
    );
    return;
  }
  if (!isNonEmptyString(provenance.recordedBy)) {
    push(failures, "evidence.provenance.recordedBy", "must identify the operator");
  }
  if (!isNonEmptyString(provenance.transcriptionMethod)) {
    push(
      failures,
      "evidence.provenance.transcriptionMethod",
      "must record how spoken output was captured",
    );
  }
  if (!isNonEmptyString(provenance.sessionCommand)) {
    push(
      failures,
      "evidence.provenance.sessionCommand",
      "must record the command that created the session transcript",
    );
  }
  requireArtifact(
    "voiceover-transcript",
    provenance.transcriptPath,
    "must identify the VoiceOver session transcript artifact",
  );
  requireArtifact(
    "ax-l2-manifest",
    provenance.l2ManifestPath,
    "must identify the matching AX L2 manifest artifact",
  );
  if (provenance.transcriptPath !== manifest.artifactPath) {
    push(
      failures,
      "evidence.artifactPath",
      "must point at the VoiceOver session transcript",
    );
  }
  for (const kind of [
    "voiceover-transcript",
    "voiceover-status-start",
    "voiceover-status-end",
    "ax-l2-manifest",
  ]) {
    if (!artifactPaths.has(kind)) {
      push(failures, "evidence.artifacts", `is missing ${kind}`);
    }
  }
  if (!repoRoot) return;
  const l2Path = resolve(repoRoot, provenance.l2ManifestPath);
  if (!existsSync(l2Path)) {
    push(failures, "evidence.provenance.l2ManifestPath", "L2 manifest does not exist");
    return;
  }
  let l2;
  try {
    l2 = JSON.parse(readFileSync(l2Path, "utf8"));
  } catch (error) {
    push(failures, "evidence.provenance.l2ManifestPath", `is not valid JSON: ${error.message}`);
    return;
  }
  if (l2.level !== "L2" || l2.result !== "passed") {
    push(
      failures,
      "evidence.provenance.l2ManifestPath",
      "must reference a passed L2 AX manifest",
    );
  }
  for (const field of ["commit", "host", "os", "architecture", "window", "backend"]) {
    if (l2[field] !== manifest[field]) {
      push(
        failures,
        `evidence.provenance.l2ManifestPath`,
        `L2 ${field} must match the L3 manifest`,
      );
    }
  }
  if (l2.backend !== "macos" || l2.nativeTree?.source !== "ax-api") {
    push(
      failures,
      "evidence.provenance.l2ManifestPath",
      "must reference the macOS AX L2 artifact",
    );
  }
  if (!Array.isArray(l2.actions) || l2.actions.length === 0 || l2.failures?.length > 0) {
    push(
      failures,
      "evidence.provenance.l2ManifestPath",
      "must contain passed AX actions and no failures",
    );
  }
  const nativeIdentifiers = new Set(
    (Array.isArray(l2.nativeTree?.nodes) ? l2.nativeTree.nodes : [])
      .map(node => node?.identifier)
      .filter(identifier => isNonEmptyString(identifier)),
  );
  if (isNonEmptyString(l2.nativeTree?.dialog?.identifier)) {
    nativeIdentifiers.add(l2.nativeTree.dialog.identifier);
  }
  for (const [index, event] of (manifest.navigation ?? []).entries()) {
    if (!nativeIdentifiers.has(event?.identifier)) {
      push(
        failures,
        `evidence.navigation[${index}].identifier`,
        `is absent from the referenced AX L2 tree: ${event?.identifier ?? "<missing>"}`,
      );
    }
  }
};

const validateStructuralEvidence = (manifest, probe, failures) => {
  const structuralIds = new Set(probe.screenReaderCoverage?.structural ?? []);
  if (structuralIds.size === 0) return;
  const evidence = manifest.structuralEvidence;
  if (!Array.isArray(evidence) || evidence.length === 0) {
    push(
      failures,
      "evidence.structuralEvidence",
      "passed evidence must record every structural canonical Probe control",
    );
    return;
  }
  const nativeNodes = new Map();
  for (const node of Array.isArray(manifest.nativeTree?.nodes) ? manifest.nativeTree.nodes : []) {
    if (isNonEmptyString(node?.identifier)) nativeNodes.set(node.identifier, node);
  }
  if (isNonEmptyString(manifest.nativeTree?.dialog?.identifier)) {
    nativeNodes.set(manifest.nativeTree.dialog.identifier, manifest.nativeTree.dialog);
  }
  const seen = new Set();
  for (const [index, entry] of evidence.entries()) {
    const path = `evidence.structuralEvidence[${index}]`;
    if (!isObject(entry)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!isNonEmptyString(entry.identifier) || !structuralIds.has(entry.identifier)) {
      push(failures, `${path}.identifier`, "must identify a structural canonical Probe control");
      continue;
    }
    if (seen.has(entry.identifier)) {
      push(failures, "evidence.structuralEvidence", `contains duplicate entry ${entry.identifier}`);
      continue;
    }
    seen.add(entry.identifier);
    if (!isNonEmptyString(entry.nativeRole)) {
      push(failures, `${path}.nativeRole`, "must record the observed native role");
    }
    if (!isNonEmptyString(entry.label)) {
      push(failures, `${path}.label`, "must record the observed native label");
    }
    if (entry.navigable !== false) {
      push(failures, `${path}.navigable`, "must be false for structural evidence");
    }
    if (!isNonEmptyString(entry.reason) || entry.reason.trim().length < 20) {
      push(failures, `${path}.reason`, "must explain why the control is outside linear navigation");
    }
    if (entry.result !== "observed") {
      push(failures, `${path}.result`, "must be observed");
    }
    const nativeNode = nativeNodes.get(entry.identifier);
    if (!nativeNode) {
      push(failures, `${path}.identifier`, "is absent from the referenced native AX tree");
      continue;
    }
    if (entry.nativeRole !== nativeNode.role) {
      push(failures, `${path}.nativeRole`, "does not match the native tree role");
    }
    const nativeLabel = nativeNode.description || nativeNode.value || "";
    if (entry.label !== nativeLabel) {
      push(failures, `${path}.label`, "does not match the native tree description/value");
    }
  }
  for (const id of structuralIds) {
    if (!seen.has(id)) {
      push(failures, "evidence.structuralEvidence", `is missing ${id}`);
    }
  }
  for (const [index, event] of (manifest.navigation ?? []).entries()) {
    if (structuralIds.has(event?.identifier)) {
      push(
        failures,
        `evidence.navigation[${index}].identifier`,
        "is structural evidence and must not be recorded as a navigation event",
      );
    }
  }
};

const validateNavigationAndSpeech = (manifest, probe, failures) => {
  const navigation = manifest.navigation;
  const observations = manifest.spokenOutputObservations;
  const spokenOutput = manifest.spokenOutput;
  const navigableIds = new Set(probe.screenReaderCoverage?.navigable ?? []);
  if (navigableIds.size === 0) {
    push(failures, "probe.screenReaderCoverage.navigable", "must not be empty");
    return;
  }
  if (!Array.isArray(navigation) || navigation.length < navigableIds.size) {
    push(
      failures,
      "evidence.navigation",
      "passed evidence requires observed navigation for every navigable canonical Probe control",
    );
  }
  if (!Array.isArray(spokenOutput) || spokenOutput.length < navigableIds.size) {
    push(
      failures,
      "evidence.spokenOutput",
      "passed evidence requires actual spoken output for every navigable canonical Probe control",
    );
  }
  if (!Array.isArray(observations) || observations.length < navigableIds.size) {
    push(
      failures,
      "evidence.spokenOutputObservations",
      "passed evidence requires a spoken-output observation for every navigable navigation event",
    );
  }
  if (!Array.isArray(navigation) || !Array.isArray(observations) ||
      !Array.isArray(spokenOutput)) {
    return;
  }
  const distinctIdentifiers = new Set(
    navigation.map(event => event?.identifier).filter(isNonEmptyString),
  );
  for (const id of navigableIds) {
    if (!distinctIdentifiers.has(id)) {
      push(
        failures,
        "evidence.navigation",
        `is missing observed navigation for ${id}`,
      );
    }
  }
  const allowedIdentifiers = new Set(probe.controls.map(control => control.id));
  const session = manifest.screenReaderSession;
  const start = isIsoTimestamp(session?.startedAt) ? Date.parse(session.startedAt) : null;
  const end = isIsoTimestamp(session?.endedAt) ? Date.parse(session.endedAt) : null;
  const inSession = value =>
    isIsoTimestamp(value) &&
    (start === null || Date.parse(value) >= start - 1000) &&
    (end === null || Date.parse(value) <= end + 1000);

  const navigationBySequence = new Map();
  for (const [index, event] of navigation.entries()) {
    const path = `evidence.navigation[${index}]`;
    if (!isObject(event)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (event.sequence !== index + 1) {
      push(failures, `${path}.sequence`, "must be contiguous starting at 1");
    } else {
      navigationBySequence.set(event.sequence, event);
    }
    if (!inSession(event.at)) {
      push(failures, `${path}.at`, "must be an observed timestamp inside the session");
    }
    if (!isNonEmptyString(event.action)) {
      push(failures, `${path}.action`, "must record the VoiceOver or focus action");
    }
    if (!isNonEmptyString(event.focusTraversal)) {
      push(failures, `${path}.focusTraversal`, "must record the observed focus path");
    }
    if (!allowedIdentifiers.has(event.identifier)) {
      push(failures, `${path}.identifier`, "must be a canonical a11y.* Probe identifier");
    } else if (!navigableIds.has(event.identifier)) {
      push(
        failures,
        `${path}.identifier`,
        "must be a navigable canonical Probe control",
      );
    }
    if (event.result !== "observed") {
      push(failures, `${path}.result`, "must be observed; failed navigation cannot pass L3");
    }
  }

  const seenNavigationSequences = new Set();
  for (const [index, observation] of observations.entries()) {
    const path = `evidence.spokenOutputObservations[${index}]`;
    if (!isObject(observation)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (observation.sequence !== index + 1) {
      push(failures, `${path}.sequence`, "must be contiguous starting at 1");
    }
    if (!Number.isInteger(observation.navigationSequence) ||
        !navigationBySequence.has(observation.navigationSequence)) {
      push(failures, `${path}.navigationSequence`, "must reference an observed navigation event");
    } else {
      seenNavigationSequences.add(observation.navigationSequence);
    }
    if (!inSession(observation.at)) {
      push(failures, `${path}.at`, "must be an observed timestamp inside the session");
    }
    if (!isNonEmptyString(observation.text) || isPlaceholderText(observation.text)) {
      push(failures, `${path}.text`, "must contain actual spoken text, not a placeholder");
    }
    if (!SPOKEN_OUTPUT_SOURCES.has(observation.source)) {
      push(
        failures,
        `${path}.source`,
        `must be one of ${[...SPOKEN_OUTPUT_SOURCES].join(", ")}`,
      );
    }
    if (observation.result !== "observed") {
      push(failures, `${path}.result`, "must be observed; failed speech capture cannot pass L3");
    }
  }
  for (const sequence of navigationBySequence.keys()) {
    if (!seenNavigationSequences.has(sequence)) {
      push(
        failures,
        "evidence.spokenOutputObservations",
        `is missing spoken output for navigation sequence ${sequence}`,
      );
    }
  }
  for (const [index, text] of spokenOutput.entries()) {
    if (!isNonEmptyString(text) || isPlaceholderText(text)) {
      push(failures, `evidence.spokenOutput[${index}]`, "must contain actual spoken text");
    } else if (observations[index]?.text !== text) {
      push(
        failures,
        `evidence.spokenOutput[${index}]`,
        "must match the ordered spoken-output observation",
      );
    }
  }
  validateStructuralEvidence(manifest, probe, failures);
};

const validateBlockedScreenReaderEvidence = (
  manifest,
  failures,
  repoRoot,
) => {
  if (manifest.screenReaderActive !== false) {
    push(failures, "evidence.screenReaderActive", "must be false for blocked evidence");
  }
  if (manifest.navigation?.length !== 0 || manifest.spokenOutput?.length !== 0 ||
      manifest.spokenOutputObservations?.length !== 0) {
    push(
      failures,
      "evidence",
      "blocked evidence must not contain fabricated navigation or spoken output",
    );
  }
  const blocked = manifest.blocked;
  if (!isObject(blocked)) {
    push(failures, "evidence.blocked", "is required when result=blocked");
    return;
  }
  if (!isNonEmptyString(blocked.reason) || blocked.reason.trim().length < 20) {
    push(failures, "evidence.blocked.reason", "must explain the missing prerequisite");
  }
  if (!isIsoTimestamp(blocked.observedAt)) {
    push(failures, "evidence.blocked.observedAt", "must be an ISO timestamp");
  }
  if (!isNonEmptyString(blocked.host) || blocked.host !== manifest.host) {
    push(failures, "evidence.blocked.host", "must match the observed host");
  }
  if (![true, false, null].includes(blocked.voiceOverRunning) ||
      ![true, false, null].includes(blocked.accessibilityTrusted)) {
    push(
      failures,
      "evidence.blocked",
      "must record VoiceOver and Accessibility permission state, including unknown",
    );
  }
  if (!isNonEmptyString(blocked.command)) {
    push(failures, "evidence.blocked.command", "must record the fail-closed command");
  }
  if (!isNonEmptyString(blocked.runbook) ||
      !(blocked.runbook.startsWith("docs/") || blocked.runbook.startsWith("scripts/"))) {
    push(failures, "evidence.blocked.runbook", "must point at the manual runbook");
  } else if (repoRoot && !existsSync(resolve(repoRoot, blocked.runbook))) {
    push(failures, "evidence.blocked.runbook", "runbook file does not exist");
  }
  if (!Array.isArray(blocked.missingPrerequisites) ||
      blocked.missingPrerequisites.length === 0 ||
      blocked.missingPrerequisites.some(item => !isNonEmptyString(item))) {
    push(
      failures,
      "evidence.blocked.missingPrerequisites",
      "must list at least one concrete missing prerequisite",
    );
  }
};

const validateScreenReaderEvidence = (
  manifest,
  probe,
  failures,
  { requirePassed = false, repoRoot = null } = {},
) => {
  if (!isObject(manifest)) return;
  if (!isNonEmptyString(manifest.screenReader)) {
    push(failures, "evidence.screenReader", "must identify the screen reader");
  }
  if (manifest.backend === "macos" && manifest.screenReader !== "VoiceOver") {
    push(failures, "evidence.screenReader", "must be VoiceOver for macOS L3 evidence");
  }
  if (typeof manifest.screenReaderActive !== "boolean") {
    push(failures, "evidence.screenReaderActive", "must record whether the screen reader was active");
  }
  if (manifest.window !== probe.route) {
    push(failures, "evidence.window", `must be the ${probe.route} probe route`);
  }
  if (!isIsoTimestamp(manifest.timestamp)) {
    push(failures, "evidence.timestamp", "must be an ISO timestamp");
  }
  if (!isNonEmptyString(manifest.command)) {
    push(failures, "evidence.command", "must record the evidence command");
  }
  const passed = manifest.result === "passed";
  validateScreenReaderPermissions(manifest, failures, !passed);
  validateScreenReaderSession(manifest, failures, passed);

  const artifactKinds = passed ? SCREEN_READER_ARTIFACT_KINDS : BLOCKED_ARTIFACT_KINDS;
  const artifacts = validateArtifactRecords(manifest, failures, repoRoot, artifactKinds);
  validateProvenance(manifest, failures, repoRoot, artifacts, passed);

  if (passed) {
    if (manifest.screenReaderActive !== true) {
      push(failures, "evidence.screenReaderActive", "must be true for passed L3 evidence");
    }
    if (manifest.permissions?.accessibilityTrusted !== true) {
      push(
        failures,
        "evidence.permissions.accessibilityTrusted",
        "must be true for passed L3 evidence",
      );
    }
    if (manifest.permissions?.voiceOverRunningAtBegin !== true ||
        manifest.permissions?.voiceOverRunningAtEnd !== true) {
      push(
        failures,
        "evidence.permissions",
        "must show VoiceOver running at session begin and end",
      );
    }
    const mode = manifest.screenReaderSession?.mode;
    if (!["manual", "owner-authorized-assisted"].includes(mode)) {
      push(
        failures,
        "evidence.screenReaderSession.mode",
        "must be manual or owner-authorized-assisted",
      );
    }
    if (mode === "manual" && manifest.permissions?.automationUsed !== false) {
      push(
        failures,
        "evidence.permissions.automationUsed",
        "must be false for a manual transcript",
      );
    }
    if (mode === "owner-authorized-assisted" && manifest.permissions?.automationUsed !== true) {
      push(
        failures,
        "evidence.permissions.automationUsed",
        "must be true for an owner-authorized assisted session",
      );
    }
    if (manifest.failures?.length > 0) {
      push(failures, "evidence.failures", "must be empty for passed L3 evidence");
    }
    validateNavigationAndSpeech(manifest, probe, failures);
  } else if (manifest.result === "blocked") {
    validateBlockedScreenReaderEvidence(manifest, failures, repoRoot);
  } else {
    push(failures, "evidence.result", "must be passed or blocked for L3 evidence");
  }
  if (requirePassed && manifest.result !== "passed") {
    push(failures, "evidence.result", "must be passed when screen-reader evidence is required");
  }
};

export const validateEvidenceManifest = (
  manifest,
  probe,
  requireScreenReader = false,
  requireNativeClient = false,
  options = {},
) => {
  const failures = [];
  validateValueAgainstSchema(manifest, probe.evidence.manifestSchema, "evidence", failures);
  const isL3 = isObject(manifest) && manifest.level === "L3";
  if ((requireScreenReader || isL3) && isObject(manifest)) {
    for (const field of probe.evidence.screenReaderRequired) {
      if (!Object.hasOwn(manifest, field)) {
        push(failures, "evidence", `is missing screen-reader field ${field}`);
      }
    }
    validateScreenReaderEvidence(manifest, probe, failures, {
      requirePassed: requireScreenReader,
      repoRoot: options.repoRoot ?? null,
    });
  }
  if (requireNativeClient && isObject(manifest)) {
    if (manifest.level !== "L2") {
      push(failures, "evidence.level", "must be L2 when native-client evidence is required");
    }
    if (manifest.result !== "passed") {
      push(failures, "evidence.result", "must be passed for L2 evidence");
    }
    if (!Array.isArray(manifest.generations) || manifest.generations.length < 2) {
      push(failures, "evidence.generations", "must contain at least two committed generations for L2 evidence");
    }
    if (!Array.isArray(manifest.semanticsCommits) || manifest.semanticsCommits.length < 2) {
      push(failures, "evidence.semanticsCommits", "must contain at least two full/delta commit records for L2 evidence");
    }
    const requiredNativeSources = {
      macos: ["ax-api"],
      web: [
        "chrome-accessibility-tree",
        "edge-accessibility-tree",
        "macos-axuiElement-webarea",
      ],
      windows: ["uia-client"],
      linux: ["at-spi-client"],
    };
    const allowedSources = requiredNativeSources[manifest.backend] ?? [];
    const requiredSourceLabel = allowedSources.length === 1
      ? allowedSources[0]
      : allowedSources.join(" or ");
    if (!isObject(manifest.nativeTree) ||
        (allowedSources.length > 0
          ? !allowedSources.includes(manifest.nativeTree.source)
          : typeof manifest.nativeTree.source !== "string" ||
            manifest.nativeTree.source.length === 0)) {
      push(
        failures,
        "evidence.nativeTree.source",
        allowedSources.length > 0
          ? `must be ${requiredSourceLabel} for this L2 manifest`
          : "must identify the native client for this L2 manifest",
      );
    }
    if (!Array.isArray(manifest.actions) || manifest.actions.length === 0 ||
        manifest.actions.some(action => !isObject(action) || action.result !== "passed")) {
      push(failures, "evidence.actions", "must contain only passed native-client actions for L2 evidence");
    }
    if (Array.isArray(manifest.failures) && manifest.failures.length > 0) {
      push(failures, "evidence.failures", "must be empty for L2 evidence");
    }
  }
  if (requireScreenReader && isObject(manifest) && manifest.level !== "L3") {
    push(failures, "evidence.level", "must be L3 when screen-reader evidence is required");
  }
  return failures;
};

const readJson = path => JSON.parse(readFileSync(resolve(path), "utf8"));

const usage = () => {
  console.error(
    "Usage: node scripts/validate-accessibility-foundation.mjs " +
    "[--probe PATH] [--work-packages PATH] [--handoff PATH] " +
    "[--evidence PATH] [--require-native-client] [--require-screen-reader]",
  );
};

const parseArgs = args => {
  const options = {
    probe: DEFAULT_PROBE,
    workPackages: DEFAULT_WORK_PACKAGES,
    handoff: "",
    evidence: "",
    requireScreenReader: false,
    requireNativeClient: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (["--probe", "--work-packages", "--handoff", "--evidence"].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a path`);
      if (arg === "--probe") options.probe = value;
      if (arg === "--work-packages") options.workPackages = value;
      if (arg === "--handoff") options.handoff = value;
      if (arg === "--evidence") options.evidence = value;
      index += 1;
    } else if (arg === "--require-screen-reader") {
      options.requireScreenReader = true;
    } else if (arg === "--require-native-client") {
      options.requireNativeClient = true;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (options.requireScreenReader && !options.evidence) {
    throw new Error("--require-screen-reader requires --evidence");
  }
  if (options.requireNativeClient && !options.evidence) {
    throw new Error("--require-native-client requires --evidence");
  }
  return options;
};

const main = () => {
  let options;
  try {
    options = parseArgs(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    usage();
    process.exit(2);
  }
  const failures = [];
  let probe;
  let workPackages;
  try {
    probe = readJson(options.probe);
    workPackages = readJson(options.workPackages);
  } catch (error) {
    console.error(`Accessibility foundation validation failed: ${error.message}`);
    process.exit(1);
  }
  failures.push(...validateProbeCatalog(probe));
  failures.push(...validateWorkPackageCatalog(workPackages));
  if (options.handoff) {
    try {
      failures.push(...validateHandoff(readJson(options.handoff), workPackages));
    } catch (error) {
      failures.push(`handoff: ${error.message}`);
    }
  }
  if (options.evidence) {
    try {
      failures.push(
        ...validateEvidenceManifest(
          readJson(options.evidence),
          probe,
          options.requireScreenReader,
          options.requireNativeClient,
          { repoRoot: DEFAULT_REPO_ROOT },
        ),
      );
    } catch (error) {
      failures.push(`evidence: ${error.message}`);
    }
  }
  if (failures.length > 0) {
    console.error("Accessibility foundation validation failed:");
    for (const failure of failures) console.error(`- ${failure}`);
    process.exit(1);
  }
  console.log(
    `Accessibility foundation validation passed (${probe.controls.length} probes, ` +
    `${workPackages.packages.length} work packages).`,
  );
};

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main();
}
