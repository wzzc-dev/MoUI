import assert from "node:assert/strict";
import test from "node:test";

import {
  alignSegments,
  normalizeSpeechRate,
} from "./openui-buildathon-voiceover.mjs";

test("edge-tts defaults to a natural -5 percent rate", () => {
  assert.deepEqual(normalizeSpeechRate("edge-tts"), {
    value: -5,
    label: "-5%",
    unit: "percent",
  });
  assert.deepEqual(normalizeSpeechRate("edge-tts", "0%"), {
    value: 0,
    label: "+0%",
    unit: "percent",
  });
  assert.deepEqual(normalizeSpeechRate("edge-tts", "-2.5"), {
    value: -2.5,
    label: "-2.5%",
    unit: "percent",
  });
});

test("say keeps its words-per-minute rate contract", () => {
  assert.deepEqual(normalizeSpeechRate("say"), {
    value: 205,
    label: "205",
    unit: "words-per-minute",
  });
  assert.deepEqual(normalizeSpeechRate("say", "180"), {
    value: 180,
    label: "180",
    unit: "words-per-minute",
  });
});

test("invalid provider rates fail closed", () => {
  assert.throws(
    () => normalizeSpeechRate("edge-tts", "fast"),
    /must be a percent/,
  );
  assert.throws(
    () => normalizeSpeechRate("edge-tts", "25%"),
    /between -20% and 20%/,
  );
  assert.throws(
    () => normalizeSpeechRate("say", "300.5"),
    /between 120 and 300 WPM/,
  );
  assert.throws(
    () => normalizeSpeechRate("other", 0),
    /edge-tts or say/,
  );
});

test("trace-anchored segments are delayed to prevent overlap", () => {
  const input = [
    { key: "intro", start: 0.18, durationSeconds: 5.5 },
    { key: "prompt", start: 4.7, durationSeconds: 9.9 },
    { key: "sending", start: 17.8, durationSeconds: 4.3 },
  ];
  const aligned = alignSegments(input, 0.12);

  assert.deepEqual(
    aligned.map(segment => segment.key),
    ["intro", "prompt", "sending"],
  );
  assert.equal(aligned[0].start, 0.18);
  assert.equal(aligned[0].plannedStartSeconds, 0.18);
  assert.equal(aligned[1].start, 5.8);
  assert.equal(aligned[1].plannedStartSeconds, 4.7);
  assert.equal(
    Number(aligned[1].alignmentDelaySeconds.toFixed(2)),
    1.1,
  );
  assert.ok(
    aligned[0].start + aligned[0].durationSeconds + 0.12 <=
      aligned[1].start,
  );
  assert.equal(aligned[2].start, 17.8);
  assert.equal(aligned[2].alignmentDelaySeconds, 0);
  assert.equal(input[1].start, 4.7);
});

test("invalid narration timing is rejected", () => {
  assert.throws(() => alignSegments([], 0.12), /non-empty array/);
  assert.throws(
    () => alignSegments([{ start: 0, durationSeconds: 1 }], -1),
    /non-negative/,
  );
  assert.throws(
    () =>
      alignSegments([
        { start: 0, durationSeconds: 0 },
      ]),
    /invalid timing/,
  );
});
