#!/usr/bin/env node

// Parse actual Narrator spoken output from the Microsoft-Windows-Narrator
// ETW provider. Narrator does not expose a transcript log, but EventID 5
// carries the SpokenText it sent to the synthesizer. `tracerpt` renders that
// field as XML, including the SSML wrappers used for spelling and language
// changes. Only the normalized SpokenText is evidence; UIA names, SAPI, and
// hand-written transcripts are not.

const EVENT_BLOCK = /<Event(?:\s[^>]*)?>([\s\S]*?)<\/Event>/g;
const EVENT_ID = /<EventID>(\d+)<\/EventID>/;
const SYSTEM_TIME = /<TimeCreated\s+SystemTime="([^"]+)"/;
const PROCESS_ID = /<Execution\s+ProcessID="(\d+)"/;
const CULTURE = /<RenderingInfo\s+Culture="([^"]*)"/;
const SPOKEN_TEXT = /<Data\s+Name="SpokenText">([\s\S]*?)<\/Data>/;
const WALL_TIME = /^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{7})/;
const SSML_TAG =
  /<\/?(?:say-as|break|prosody|voice|emphasis|audio|mark|phoneme|sub|lang|p|s|w)(?:\s[^>]*)?\s*\/?>/gi;

const NAMED_ENTITIES = new Map([
  ["amp", "&"],
  ["lt", "<"],
  ["gt", ">"],
  ["quot", '"'],
  ["apos", "'"],
]);

export const decodeXmlEntities = value => {
  let text = String(value ?? "");
  text = text.replace(/&(amp|lt|gt|quot|apos);/gi, (_, name) =>
    NAMED_ENTITIES.get(name.toLowerCase()) ?? `&${name};`);
  text = text.replace(/&#x([0-9a-f]+);/gi, (_, hex) =>
    String.fromCodePoint(Number.parseInt(hex, 16)));
  text = text.replace(/&#(\d+);/g, (_, decimal) =>
    String.fromCodePoint(Number.parseInt(decimal, 10)));
  return text.replace(/&(amp|lt|gt|quot|apos);/gi, (_, name) =>
    NAMED_ENTITIES.get(name.toLowerCase()) ?? `&${name};`);
};

export const normalizeNarratorSpeech = value => {
  const text = decodeXmlEntities(value)
    .replace(SSML_TAG, " ")
    .replace(/\s+/g, " ")
    .replace(/\s+,/g, ",")
    .trim()
    .replace(/,+$/g, "")
    .trim();
  return text;
};

export const parseNarratorEtlXml = xmlText => {
  const results = [];
  const text = String(xmlText ?? "");
  let match;
  EVENT_BLOCK.lastIndex = 0;
  while ((match = EVENT_BLOCK.exec(text)) !== null) {
    const block = match[1];
    const eventId = block.match(EVENT_ID);
    if (!eventId || eventId[1] !== "5") continue;
    const spoken = block.match(SPOKEN_TEXT);
    if (!spoken) continue;
    const normalized = normalizeNarratorSpeech(spoken[1]);
    if (!normalized) continue;
    const systemTime = block.match(SYSTEM_TIME)?.[1] ?? "";
    const wallMatch = systemTime.match(WALL_TIME);
    const processId = Number.parseInt(block.match(PROCESS_ID)?.[1] ?? "", 10);
    results.push({
      eventIndex: results.length + 1,
      etwTime: systemTime,
      wallTime: wallMatch ? wallMatch[1] : "",
      processId: Number.isInteger(processId) ? processId : null,
      culture: block.match(CULTURE)?.[1] ?? "",
      text: normalized,
    });
  }
  return results;
};

export const narratorSpeechToUtc = (wallTime, localUtcOffsetMinutes) => {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?$/.test(String(wallTime ?? ""))) {
    return "";
  }
  const offset = Number(localUtcOffsetMinutes);
  if (!Number.isFinite(offset)) return "";
  const parsed = Date.parse(`${wallTime}Z`) - offset * 60000;
  return Number.isNaN(parsed) ? "" : new Date(parsed).toISOString();
};

export const NARRATOR_SPEECH_TOKENS = {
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
  const tokens = NARRATOR_SPEECH_TOKENS[identifier] ?? [];
  return tokens.some(token => lower.includes(token));
};

export const selectSpeechForIdentifier = (events, identifier, usedIndexes) => {
  for (const event of events) {
    if (usedIndexes.has(event.eventIndex)) continue;
    if (speechMatchesIdentifier(event.text, identifier)) return event;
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
