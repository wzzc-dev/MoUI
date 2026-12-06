#!/usr/bin/env node

// Parse actual spoken output from an NVDA debug log.
//
// NVDA writes one debug record as two lines:
//   IO - speech.speech.speak (20:20:43.709) - MainThread (10184):
//   Speaking [LangChangeCommand ('zh_CN'), 'Open probe dialog', 'button', ...]
//
// Only the second line contains speech; the first carries the wall-clock time.
// This parser keeps both so evidence can point at the exact log line.

const SPEECH_HEADER = /^(?:IO|DEBUG) - speech\.speech\.speak \((\d{2}:\d{2}:\d{2}\.\d{3})\)/;
const SPEAKING_LINE = /^Speaking \[(.*)\]\s*$/;
const PY_STRING = /'((?:[^'\\]|\\.)*)'/g;
const COMMAND_PREFIX = /^[A-Za-z][A-Za-z0-9_.]*Command\b/;
const COMMAND_WITH_ARGUMENTS = /[A-Za-z][A-Za-z0-9_.]*Command\s*\([^)]*\)/g;

const unescapePythonString = value =>
  value.replace(/\\(['"\\])/g, "$1").replace(/\\n/g, "\n").replace(/\\t/g, "\t");

export const speechTextFromTokens = tokens =>
  tokens
    .filter(token => token.length > 0 && !COMMAND_PREFIX.test(token))
    .map(unescapePythonString)
    .join(" ")
    .replace(/\s+/g, " ")
    .trim();

export const parseNvdaSpeakingLines = text => {
  const results = [];
  const lines = String(text).split(/\r?\n/);
  let lastTime = "";
  for (let index = 0; index < lines.length; index += 1) {
    const line = lines[index];
    const header = line.match(SPEECH_HEADER);
    if (header) {
      lastTime = header[1];
      continue;
    }
    const speaking = line.match(SPEAKING_LINE);
    if (!speaking) continue;
    const tokens = [];
    const payload = speaking[1].replace(COMMAND_WITH_ARGUMENTS, "");
    PY_STRING.lastIndex = 0;
    let match = PY_STRING.exec(payload);
    while (match) {
      tokens.push(match[1]);
      match = PY_STRING.exec(payload);
    }
    const spoken = speechTextFromTokens(tokens);
    if (!spoken) continue;
    results.push({
      lineNumber: index + 1,
      time: lastTime,
      text: spoken,
      raw: line,
    });
  }
  return results;
};

export const NVDA_SPEECH_TOKENS = {
  "a11y.button": ["open probe dialog"],
  "a11y.checkbox": ["enable feature"],
  "a11y.slider": ["coverage"],
  "a11y.textfield": ["probe text"],
  "a11y.tree": ["project tree"],
  "a11y.grid": ["responsive grid"],
  "a11y.scroll": ["scrollable content", "probe scroll area"],
  "a11y.status": ["actions:"],
  "a11y.alert": ["probe alert"],
  "a11y.image": ["moonbit logo"],
  "a11y.dialog": ["probe dialog"],
  "a11y.separator": ["probe separator"],
};

export const speechMatchesIdentifier = (text, identifier) => {
  const lower = String(text ?? "").toLowerCase();
  if (identifier === "a11y.dialog") {
    return lower.includes("probe dialog") && !lower.includes("open probe dialog");
  }
  const tokens = NVDA_SPEECH_TOKENS[identifier] ?? [];
  return tokens.some(token => lower.includes(token));
};

export const selectSpeechForIdentifier = (entries, identifier, usedLines) => {
  for (const entry of entries) {
    if (usedLines.has(entry.lineNumber)) continue;
    if (speechMatchesIdentifier(entry.text, identifier)) return entry;
  }
  return null;
};

export const isPlaceholderSpeech = text => {
  const value = String(text ?? "").trim();
  if (!value) return true;
  if (value.length < 2) return true;
  return /^(tbd|todo|n\/?a|none|unknown|placeholder|spoken output|expected speech|<[^>]+>)$/i
    .test(value);
};
