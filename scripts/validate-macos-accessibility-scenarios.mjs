#!/usr/bin/env node

import { createHash } from "node:crypto";
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const defaultCatalog = "checks/accessibility-macos-scenarios.json";
const defaultManifest = "artifacts/accessibility/macos/scenarios/manifest.json";
const defaultVoiceOverManifest = "artifacts/accessibility/macos/scenarios/voiceover/manifest.json";

const push = (failures, path, message) => {
  failures.push(`${path}: ${message}`);
};
const isObject = value => value !== null && typeof value === "object" && !Array.isArray(value);
const isNonEmptyString = value => typeof value === "string" && value.trim().length > 0;
const isIsoTimestamp = value =>
  isNonEmptyString(value) && !Number.isNaN(Date.parse(value));
const isArtifactPath = value =>
  isNonEmptyString(value) && value.startsWith("artifacts/") && !value.includes("..");
const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const placeholders = new Set(["", "×", "X", "todo", "tbd", "unknown"]);
const isPlaceholder = value =>
  !isNonEmptyString(value) || placeholders.has(value.trim());

const actionPassed = (result, id, action) =>
  Array.isArray(result.actions) && result.actions.some(item =>
    item?.id === id && item?.action === action && item?.result === "passed"
  );
const actionMatches = (result, id, prefix) =>
  Array.isArray(result.actions) && result.actions.some(item =>
    item?.id === id && typeof item?.action === "string" &&
    item.action.startsWith(prefix) && item?.result === "passed"
  );
const countActions = text => {
  if (!isNonEmptyString(text)) return null;
  const match = text.match(/Actions:\s*(\d+)/);
  return match ? Number(match[1]) : null;
};
const nonEmptyAnnouncement = list =>
  Array.isArray(list) && list.some(item => !isPlaceholder(item?.text));

const validateCommonManifest = (manifest, failures, root) => {
  if (!isObject(manifest)) {
    push(failures, "manifest", "must be an object");
    return;
  }
  if (manifest.schemaVersion !== 1) push(failures, "manifest.schemaVersion", "must be 1");
  if (manifest.kind !== "macos-accessibility-scenario-matrix") {
    push(failures, "manifest.kind", "must be macos-accessibility-scenario-matrix");
  }
  if (manifest.level !== "L2") push(failures, "manifest.level", "must be L2");
  if (!isNonEmptyString(manifest.commit)) push(failures, "manifest.commit", "must name the implementation commit");
  if (!isNonEmptyString(manifest.host)) push(failures, "manifest.host", "must name the matching host");
  if (!isNonEmptyString(manifest.os)) push(failures, "manifest.os", "must name the observed OS");
  if (!isNonEmptyString(manifest.architecture)) push(failures, "manifest.architecture", "must name the observed architecture");
  if (!isIsoTimestamp(manifest.recordedAt)) push(failures, "manifest.recordedAt", "must be an ISO timestamp");
  if (!isNonEmptyString(manifest.command)) push(failures, "manifest.command", "must record the producing command");
  if (!Array.isArray(manifest.apps) || manifest.apps.length === 0) {
    push(failures, "manifest.apps", "must list the launched apps");
  } else {
    const appIds = new Set();
    for (const [index, app] of manifest.apps.entries()) {
      const path = `manifest.apps[${index}]`;
      if (!isNonEmptyString(app?.id)) push(failures, `${path}.id`, "must name the app");
      if (appIds.has(app?.id)) push(failures, `${path}.id`, "must be unique");
      appIds.add(app?.id);
      if (!isArtifactPath(app?.log)) {
        push(failures, `${path}.log`, "must point under artifacts/");
      } else if (!existsSync(resolve(root, app.log))) {
        push(failures, `${path}.log`, "artifact is missing");
      } else if (app.logSha256 !== sha256(resolve(root, app.log))) {
        push(failures, `${path}.logSha256`, "does not match the recorded artifact");
      }
    }
  }
  if (!Array.isArray(manifest.scenarios)) push(failures, "manifest.scenarios", "must be an array");
  if (!Array.isArray(manifest.failures)) push(failures, "manifest.failures", "must be an array");
  if (manifest.result !== "passed" && manifest.result !== "failed") {
    push(failures, "manifest.result", "must be passed or failed");
  }
};

const validateMenu = (scenario, _manifest, failures) => {
  const result = scenario.ax;
  if (!actionPassed(result, "menu:Accessibility Probe", "AXPress")) {
    push(failures, "ax.actions", "must record a real AXPress on the Accessibility Probe menu bar item");
  }
  if (!actionPassed(result, "menu-item:Probe menu action", "AXPress")) {
    push(failures, "ax.actions", "must record a real AXPress on Probe menu action");
  }
  const bar = result.observations?.menuBarItem;
  const item = result.observations?.menuItem;
  if (bar?.role !== "AXMenuBarItem" || bar?.title !== "Accessibility Probe") {
    push(failures, "ax.observations.menuBarItem", "must identify the AXMenuBarItem titled Accessibility Probe");
  }
  if (item?.role !== "AXMenuItem" || item?.title !== "Probe menu action") {
    push(failures, "ax.observations.menuItem", "must identify the AXMenuItem titled Probe menu action");
  }
  const before = result.observations?.statusBeforeCount;
  const after = countActions(result.observations?.statusAfter);
  if (!Number.isInteger(before) || !Number.isInteger(after) || after <= before) {
    push(failures, "ax.observations", "must observe the live Action status increment after menu activation");
  }
  if (!nonEmptyAnnouncement(result.announcements) &&
      !nonEmptyAnnouncement(result.observations?.announcementText?.map?.(text => ({ text })))) {
    push(failures, "ax.announcements", "must observe AXAnnouncementRequested text after menu activation");
  }
  if (!Array.isArray(scenario.runtimeAnnouncements) ||
      !scenario.runtimeAnnouncements.some(item => /^Actions:\s*\d+/.test(item?.text ?? ""))) {
    push(failures, "runtimeAnnouncements", "must contain the runtime live-region announcement");
  }
};

const validateDialog = (scenario, _manifest, failures) => {
  const result = scenario.ax;
  if (!actionPassed(result, "a11y.button", "AXPress")) {
    push(failures, "ax.actions", "must record a real AXPress on a11y.button");
  }
  if (!actionPassed(result, "a11y.dialog", "AXCancel")) {
    push(failures, "ax.actions", "must record a real AXCancel on a11y.dialog");
  }
  const dialog = result.observations?.dialog;
  if (dialog?.modal !== true) push(failures, "ax.observations.dialog.modal", "must be true");
  if (dialog?.role !== "AXGroup" && dialog?.subrole !== "AXDialog") {
    push(failures, "ax.observations.dialog", "must expose a native dialog role");
  }
  if (result.observations?.focusedElementWhileOpen !== "a11y.dialog") {
    push(failures, "ax.observations.focusedElementWhileOpen", "must be a11y.dialog");
  }
};

const validateText = (scenario, manifest, failures, root) => {
  const result = scenario.ax;
  if (!actionPassed(result, "a11y.textfield", "AXFocus")) {
    push(failures, "ax.actions", "must focus a11y.textfield through AX");
  }
  if (!actionMatches(result, "a11y.textfield", "AXSetValue(")) {
    push(failures, "ax.actions", "must set a11y.textfield text through AX");
  }
  if (!actionMatches(result, "a11y.textfield", "AXSetSelection(")) {
    push(failures, "ax.actions", "must set an AX text selection");
  }
  if (!actionPassed(result, "a11y.textfield", "AXConfirm")) {
    push(failures, "ax.actions", "must submit a11y.textfield through AXConfirm");
  }
  const valueAfter = result.observations?.valueAfter;
  if (!isNonEmptyString(valueAfter) || result.observations?.textfield?.value !== valueAfter) {
    push(failures, "ax.observations", "must record the observed text-field value");
  }
  const range = result.observations?.selectedTextRange;
  if (!Number.isInteger(range?.location) || !Number.isInteger(range?.length) || range.length <= 0) {
    push(failures, "ax.observations.selectedTextRange", "must record the observed selection");
  }
  if (manifest.ime?.status !== "passed") {
    push(failures, "ime.status", "must be passed from the native IME fixture");
  }
  const artifact = manifest.ime?.artifact;
  if (!isArtifactPath(artifact?.path)) {
    push(failures, "ime.artifact.path", "must point under artifacts/");
  } else if (!existsSync(resolve(root, artifact.path))) {
    push(failures, "ime.artifact.path", "artifact is missing");
  } else if (artifact.sha256 !== sha256(resolve(root, artifact.path))) {
    push(failures, "ime.artifact.sha256", "does not match the recorded IME log");
  }
  const markers = String(manifest.ime?.markers ?? "").match(/markers=(\d+)\/(\d+)/);
  if (!markers || Number(markers[1]) <= 0 || markers[1] !== markers[2]) {
    push(failures, "ime.markers", "must record a complete native IME marker set");
  }
};

const validateDynamic = (scenario, _manifest, failures) => {
  const result = scenario.ax;
  const before = result.observations?.statusBeforeCount;
  const after = countActions(result.observations?.statusAfter);
  if (!Number.isInteger(before) || !Number.isInteger(after) || after <= before) {
    push(failures, "ax.observations", "must observe the status live region advance");
  }
  if (result.observations?.checkboxValueBefore === result.observations?.checkboxValueAfter) {
    push(failures, "ax.observations", "must observe the checkbox AXValue change");
  }
  if (!Array.isArray(result.announcements) ||
      !result.announcements.some(item => /^Actions:\s*\d+/.test(item?.text ?? ""))) {
    push(failures, "ax.announcements", "must observe the Actions live announcement");
  }
  const nodes = Array.isArray(result.nativeTree?.nodes) ? result.nativeTree.nodes : [];
  for (const id of ["a11y.status", "a11y.alert"]) {
    const node = nodes.find(item => item?.identifier === id);
    if (!node || node.role !== "AXStaticText") {
      push(failures, "ax.nativeTree.nodes", `must include ${id} as AXStaticText`);
    }
  }
};

const validateMultiWindow = (scenario, _manifest, failures) => {
  const result = scenario.ax;
  for (const [id, action] of [
    ["scenario.multiwindow.open", "AXPress"],
    ["scenario.multiwindow.focus", "AXPress"],
    ["scenario.multiwindow.close", "AXPress"],
    ["window:main", "AXRaise"],
  ]) {
    if (!actionPassed(result, id, action)) {
      push(failures, "ax.actions", `must record ${action} on ${id}`);
    }
  }
  const observations = result.observations ?? {};
  if (observations.windowsBefore !== 1) push(failures, "ax.observations.windowsBefore", "must be 1");
  if (observations.windowsAfterOpen !== 2) push(failures, "ax.observations.windowsAfterOpen", "must be 2");
  if (!Array.isArray(observations.windowTitlesAfterOpen) ||
      new Set(observations.windowTitlesAfterOpen).size !== 2) {
    push(failures, "ax.observations.windowTitlesAfterOpen", "must name two distinct windows");
  }
  const sets = observations.windowIdentifierSetsAfterOpen;
  const mainSet = Array.isArray(sets)
    ? sets.findIndex(set => Array.isArray(set) && set.includes("scenario.multiwindow.main.title"))
    : -1;
  const inspectorSet = Array.isArray(sets)
    ? sets.findIndex(set => Array.isArray(set) && set.includes("scenario.multiwindow.inspector.title"))
    : -1;
  if (!Array.isArray(sets) || sets.length !== 2 ||
      mainSet < 0 || inspectorSet < 0 || mainSet === inspectorSet) {
    push(failures, "ax.observations.windowIdentifierSetsAfterOpen", "must place the main and inspector titles in distinct window trees");
  }
  if (observations.mainWindowTitleAfterFocus !== "MoUI Inspector") {
    push(failures, "ax.observations.mainWindowTitleAfterFocus", "must observe the inspector as the key window");
  }
  if (observations.windowsAfterClose !== 1) push(failures, "ax.observations.windowsAfterClose", "must be 1");
};

const scenarioValidators = {
  "macos.menu.command": validateMenu,
  "macos.dialog.modal": validateDialog,
  "macos.text.ime": validateText,
  "macos.dynamic.live-region": validateDynamic,
  "macos.multiwindow": validateMultiWindow,
};

export const validateScenarioManifest = (manifest, catalog, {
  requirePassed = false,
  repoRoot: root = repoRoot,
} = {}) => {
  const failures = [];
  validateCommonManifest(manifest, failures, root);
  if (!Array.isArray(catalog?.scenarios)) {
    push(failures, "catalog.scenarios", "must be an array");
    return failures;
  }
  const apps = new Map((manifest?.apps ?? []).map(app => [app?.id, app]));
  for (const app of catalog.apps ?? []) {
    if (!apps.has(app.id)) push(failures, "manifest.apps", `is missing app ${app.id}`);
  }
  const byId = new Map();
  for (const [index, scenario] of (manifest?.scenarios ?? []).entries()) {
    const path = `manifest.scenarios[${index}]`;
    if (!isObject(scenario)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (byId.has(scenario.id)) push(failures, `${path}.id`, "must be unique");
    byId.set(scenario.id, scenario);
    const catalogScenario = catalog.scenarios.find(item => item?.id === scenario.id);
    if (!catalogScenario) {
      push(failures, `${path}.id`, "is not a canonical macOS accessibility scenario");
    } else {
      if (scenario.app !== catalogScenario.app) {
        push(failures, `${path}.app`, `must match catalog app ${catalogScenario.app}`);
      }
      const catalogApp = (catalog.apps ?? []).find(app => app?.id === catalogScenario.app);
      if (catalogApp && scenario.route !== catalogApp.route) {
        push(failures, `${path}.route`, `must match catalog route ${catalogApp.route}`);
      }
    }
    if (scenario.status !== "passed") push(failures, `${path}.status`, "must be passed");
    if (!isObject(scenario.ax)) {
      push(failures, `${path}.ax`, "must contain the AX result");
      continue;
    }
    if (scenario.ax.scenario !== scenario.id) {
      push(failures, `${path}.ax.scenario`, `must match scenario id ${scenario.id}`);
    }
    if (scenario.ax.result !== "passed") push(failures, `${path}.ax.result`, "must be passed");
    if (Array.isArray(scenario.ax.failures) && scenario.ax.failures.length > 0) {
      push(failures, `${path}.ax.failures`, "must be empty");
    }
    const validator = scenarioValidators[scenario.id];
    if (validator) {
      validator(scenario, manifest, failures, root);
    }
  }
  for (const scenario of catalog.scenarios) {
    if (!byId.has(scenario.id)) {
      push(failures, "manifest.scenarios", `is missing ${scenario.id}`);
    }
  }
  if (requirePassed && manifest?.result !== "passed") {
    push(failures, "manifest.result", "must be passed for a fail-closed gate");
  }
  return failures;
};

const validateVoiceOverScenario = (scenario, catalogScenario, failures, root) => {
  const path = `voiceover.scenarios[${scenario.id}]`;
  if (scenario.status !== "passed") {
    push(failures, `${path}.status`, "must be passed");
  }
  if (!Array.isArray(scenario.events) || scenario.events.length === 0) {
    push(failures, `${path}.events`, "must contain observed VoiceOver caption events");
    return;
  }
  const expectations = catalogScenario.voiceOverExpect ?? {};
  const seen = new Set();
  for (const [index, event] of scenario.events.entries()) {
    const eventPath = `${path}.events[${index}]`;
    if (!isNonEmptyString(event?.identifier)) push(failures, `${eventPath}.identifier`, "must name the element");
    if (!isNonEmptyString(event?.action)) push(failures, `${eventPath}.action`, "must name the action");
    if (!isIsoTimestamp(event?.at)) push(failures, `${eventPath}.at`, "must be an observed timestamp");
    if (isPlaceholder(event?.caption)) {
      push(failures, `${eventPath}.caption`, "must contain actual VoiceOver caption text");
    }
    if (!isArtifactPath(event?.screenshot)) {
      push(failures, `${eventPath}.screenshot`, "must point under artifacts/");
    } else if (!existsSync(resolve(root, event.screenshot))) {
      push(failures, `${eventPath}.screenshot`, "artifact is missing");
    } else if (event.screenshotSha256 !== sha256(resolve(root, event.screenshot))) {
      push(failures, `${eventPath}.screenshotSha256`, "does not match the recorded screenshot");
    }
    if (event?.source !== "voiceover-caption-ocr") {
      push(failures, `${eventPath}.source`, "must be voiceover-caption-ocr");
    }
    if (event?.result !== "observed") push(failures, `${eventPath}.result`, "must be observed");
    if (!isNonEmptyString(event?.expectation)) {
      push(failures, `${eventPath}.expectation`, "must name a catalog caption expectation");
    } else if (seen.has(event.expectation)) {
      push(failures, `${eventPath}.expectation`, "must be unique within the scenario");
    }
    seen.add(event?.expectation);
  }
  for (const [expectation, expect] of Object.entries(expectations)) {
    const event = scenario.events.find(item => item?.expectation === expectation);
    if (!event) {
      push(failures, `${path}.events`, `is missing the ${expectation} caption`);
      continue;
    }
    const caption = String(event.caption ?? "");
    for (const token of expect.all ?? []) {
      if (!caption.includes(token)) {
        push(failures, `${path}.events.${expectation}`, `caption is missing ${JSON.stringify(token)}; observed ${JSON.stringify(caption)}`);
      }
    }
    if (Array.isArray(expect.any) && expect.any.length > 0 &&
        !expect.any.some(token => caption.includes(token))) {
      push(failures, `${path}.events.${expectation}`, `caption is missing one of ${JSON.stringify(expect.any)}; observed ${JSON.stringify(caption)}`);
    }
  }
  for (const event of scenario.events) {
    if (!Object.hasOwn(expectations, event?.expectation)) {
      push(failures, `${path}.events`, `has unexpected expectation ${JSON.stringify(event?.expectation)}`);
    }
  }
};

export const validateVoiceOverManifest = (voiceOver, catalog, manifest, {
  repoRoot: root = repoRoot,
} = {}) => {
  const failures = [];
  if (!isObject(voiceOver)) {
    push(failures, "voiceover", "must be an object");
    return failures;
  }
  if (voiceOver.schemaVersion !== 1) push(failures, "voiceover.schemaVersion", "must be 1");
  if (voiceOver.kind !== "macos-accessibility-scenario-voiceover") {
    push(failures, "voiceover.kind", "must be macos-accessibility-scenario-voiceover");
  }
  if (voiceOver.level !== "L3") push(failures, "voiceover.level", "must be L3");
  if (voiceOver.screenReader !== "VoiceOver") push(failures, "voiceover.screenReader", "must be VoiceOver");
  if (voiceOver.commit !== manifest?.commit) {
    push(failures, "voiceover.commit", "must match the AX manifest commit");
  }
  if (voiceOver.host !== manifest?.host) push(failures, "voiceover.host", "must match the AX manifest host");
  if (voiceOver.os !== manifest?.os) push(failures, "voiceover.os", "must match the AX manifest OS");
  if (voiceOver.architecture !== manifest?.architecture) {
    push(failures, "voiceover.architecture", "must match the AX manifest architecture");
  }
  if (!isIsoTimestamp(voiceOver.recordedAt)) push(failures, "voiceover.recordedAt", "must be an ISO timestamp");
  if (!isNonEmptyString(voiceOver.authorizedBy)) push(failures, "voiceover.authorizedBy", "must identify the authorizing owner");
  if (voiceOver.session?.operator !== voiceOver.authorizedBy) {
    push(failures, "voiceover.session.operator", "must match authorizedBy");
  }
  if (!isIsoTimestamp(voiceOver.session?.startedAt) || !isIsoTimestamp(voiceOver.session?.endedAt)) {
    push(failures, "voiceover.session", "must record ordered start and end timestamps");
  } else if (Date.parse(voiceOver.session.endedAt) <= Date.parse(voiceOver.session.startedAt)) {
    push(failures, "voiceover.session", "end must be after start");
  }
  if (voiceOver.session?.mode !== "owner-authorized-assisted") {
    push(failures, "voiceover.session.mode", "must be owner-authorized-assisted");
  }
  if (voiceOver.session?.transcriptionMethod !== "voiceover-caption-ocr") {
    push(failures, "voiceover.session.transcriptionMethod", "must be voiceover-caption-ocr");
  }
  const voiceOverRunning = voiceOver.voiceOver?.running === true;
  if (!voiceOverRunning) push(failures, "voiceover.voiceOver.running", "must be observed running");
  if (voiceOver.session?.voiceOverPid !== voiceOver.voiceOver?.pid) {
    push(failures, "voiceover.session.voiceOverPid", "must match the observed VoiceOver process");
  }
  if (!isNonEmptyString(voiceOver.voiceOver?.version) || !isNonEmptyString(voiceOver.voiceOver?.build)) {
    push(failures, "voiceover.voiceOver", "must record the observed VoiceOver version and build");
  }
  if (!isArtifactPath(voiceOver.l2Evidence?.path)) {
    push(failures, "voiceover.l2Evidence.path", "must point under artifacts/");
  } else if (!existsSync(resolve(root, voiceOver.l2Evidence.path))) {
    push(failures, "voiceover.l2Evidence.path", "artifact is missing");
  } else if (voiceOver.l2Evidence.sha256 !== sha256(resolve(root, voiceOver.l2Evidence.path))) {
    push(failures, "voiceover.l2Evidence.sha256", "does not match the recorded AX manifest");
  }
  if (!Array.isArray(voiceOver.scenarios)) {
    push(failures, "voiceover.scenarios", "must be an array");
    return failures;
  }
  const byId = new Map(voiceOver.scenarios.map(scenario => [scenario?.id, scenario]));
  if (byId.size !== voiceOver.scenarios.length) {
    push(failures, "voiceover.scenarios", "scenario ids must be unique");
  }
  for (const catalogScenario of catalog.scenarios) {
    const scenario = byId.get(catalogScenario.id);
    if (!scenario) {
      push(failures, "voiceover.scenarios", `is missing ${catalogScenario.id}`);
      continue;
    }
    validateVoiceOverScenario(scenario, catalogScenario, failures, root);
  }
  for (const scenario of voiceOver.scenarios) {
    if (!catalog.scenarios.some(item => item.id === scenario?.id)) {
      push(failures, "voiceover.scenarios", `contains non-canonical scenario ${scenario?.id}`);
    }
  }
  if (voiceOver.result !== "passed") push(failures, "voiceover.result", "must be passed");
  return failures;
};

const readJson = path => {
  const absolute = resolve(path);
  if (!existsSync(absolute)) return null;
  return JSON.parse(readFileSync(absolute, "utf8"));
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-macos-accessibility-scenarios.mjs " +
    "[--manifest PATH] [--voiceover-manifest PATH] [--catalog PATH] " +
    "[--require-passed] [--require-head] [--require-voiceover]",
  );
};

const parseArgs = args => {
  const options = {
    manifest: defaultManifest,
    voiceOverManifest: null,
    catalog: defaultCatalog,
    requirePassed: false,
    requireHead: false,
    requireVoiceOver: false,
    help: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (["--manifest", "--voiceover-manifest", "--catalog"].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--manifest") options.manifest = value;
      if (arg === "--voiceover-manifest") options.voiceOverManifest = value;
      if (arg === "--catalog") options.catalog = value;
      index += 1;
    } else if (arg === "--require-passed") {
      options.requirePassed = true;
    } else if (arg === "--require-head") {
      options.requireHead = true;
    } else if (arg === "--require-voiceover") {
      options.requireVoiceOver = true;
    } else if (arg === "--help" || arg === "-h") {
      options.help = true;
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  return options;
};

const main = () => {
  const options = parseArgs(process.argv.slice(2));
  if (options.help) {
    usage();
    return 0;
  }
  const catalog = readJson(options.catalog);
  if (!catalog) throw new Error(`catalog not found: ${options.catalog}`);
  const manifest = readJson(options.manifest);
  if (!manifest) {
    throw new Error(
      `scenario manifest not found: ${options.manifest}; run ` +
      "node scripts/record-macos-accessibility-scenarios.mjs --require-passed on a matching host",
    );
  }
  const failures = validateScenarioManifest(manifest, catalog, {
    requirePassed: options.requirePassed,
  });
  const head = options.requireHead
    ? spawnSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" })
    : null;
  if (head) {
    if (head.status !== 0) {
      failures.push("manifest.commit: cannot determine the current git HEAD");
    } else if (manifest.commit !== head.stdout.trim()) {
      failures.push(
        `manifest.commit: ${manifest.commit} does not match current HEAD ${head.stdout.trim()}`,
      );
    }
  }
  if (options.requireVoiceOver && !options.voiceOverManifest) {
    failures.push(
      "voiceover: a VoiceOver manifest is required; pass --voiceover-manifest " +
      defaultVoiceOverManifest,
    );
  }
  if (options.voiceOverManifest) {
    const voiceOver = readJson(options.voiceOverManifest);
    if (!voiceOver) {
      failures.push(
        `voiceover: manifest not found: ${options.voiceOverManifest}; run ` +
        "node scripts/capture-macos-voiceover-scenarios.mjs --authorized-by OWNER",
      );
    } else {
      failures.push(...validateVoiceOverManifest(voiceOver, catalog, manifest));
      if (head) {
        if (head.status !== 0) {
          failures.push("voiceover.commit: cannot determine the current git HEAD");
        } else if (voiceOver.commit !== head.stdout.trim()) {
          failures.push(
            `voiceover.commit: ${voiceOver.commit} does not match current HEAD ${head.stdout.trim()}`,
          );
        }
      }
    }
  }
  if (failures.length > 0) {
    console.error("macOS accessibility scenario validation failed:");
    for (const failure of failures) console.error(`- ${failure}`);
    return 1;
  }
  console.log(
    `macOS accessibility scenarios passed: ${manifest.scenarios.length} scenarios; ` +
    `L3 ${options.voiceOverManifest ? "validated" : "not required"}`,
  );
  return 0;
};

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    process.exit(main());
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
}
