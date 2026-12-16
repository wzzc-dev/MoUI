#!/usr/bin/env node

/**
 * Adds a local voiceover to the OpenUI Buildathon recording.
 *
 * The narration is aligned to the real recorder trace, so the spoken beats
 * follow the actual prompt, stream, validation, Prioritize, Forecast, and end
 * card events. Audio is synthesized with macOS `say`; no network service or
 * credential is used.
 */

import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";

const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(SCRIPT_DIR, "..");
const DEFAULT_VIDEO = join(
  ROOT,
  "artifacts",
  "openui-buildathon",
  "openui-buildathon-live-demo.mp4",
);
const DEFAULT_EVIDENCE = join(
  ROOT,
  "artifacts",
  "openui-buildathon",
  "live-recording-evidence.json",
);
const DEFAULT_VOICE = "Samantha";
const DEFAULT_RATE = 205;
const DEFAULT_TRIM_START = 0.15;

const NARRATION = Object.freeze({
  intro:
    "OpenUI Lang to MoUI: real model output, rendered live.",
  prompt:
    "I'm typing the request into the editable prompt: a Q4 revenue cockpit with metrics, tabs, a ticket table, signup, and a Prioritize action.",
  sending: "Send starts a real request to nx GPT 6.2 Sol.",
  receiving:
    "The left pane shows the model's actual OpenUI Lang arriving chunk by chunk, while MoUI parses and renders it live on the right.",
  prioritize: "Validation passed. Prioritize updates state.",
  forecast: "Forecast switches tabs.",
  end:
    "Repository and run commands are on screen. Real model stream, no canned fallback.",
});

const usage = () => {
  console.error(`Usage: node scripts/openui-buildathon-voiceover.mjs [options]

Options:
  --video PATH       Silent MP4 to narrate (default: ${DEFAULT_VIDEO})
  --evidence PATH    Live recording evidence JSON (default: ${DEFAULT_EVIDENCE})
  --out PATH         Narrated MP4 (default: same as --video)
  --voice NAME       macOS say voice (default: ${DEFAULT_VOICE})
  --rate WPM         Speech rate (default: ${DEFAULT_RATE})
  --trim-start SEC   Seconds already trimmed before the title card (default: ${DEFAULT_TRIM_START})
  --keep-audio       Keep the generated WAV beside the MP4
  --help             Show this help

The script reads recorder trace events to place narration on the real prompt,
stream, validation, Prioritize, Forecast, and end-card beats.
`);
};

const parseArgs = argv => {
  const options = {
    video: DEFAULT_VIDEO,
    evidence: DEFAULT_EVIDENCE,
    output: undefined,
    voice: DEFAULT_VOICE,
    rate: DEFAULT_RATE,
    trimStart: DEFAULT_TRIM_START,
    keepAudio: false,
  };
  for (let index = 0; index < argv.length; index += 1) {
    const argument = argv[index];
    if (argument === "--video") {
      options.video = resolve(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--evidence") {
      options.evidence = resolve(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--out") {
      options.output = resolve(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--voice") {
      options.voice = argv[index + 1] ?? options.voice;
      index += 1;
    } else if (argument === "--rate") {
      options.rate = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--trim-start") {
      options.trimStart = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (argument === "--keep-audio") {
      options.keepAudio = true;
    } else if (argument === "--help" || argument === "-h") {
      usage();
      process.exit(0);
    } else {
      usage();
      throw new Error(`Unknown argument: ${argument}`);
    }
  }
  options.output ??= options.video;
  if (options.voice.trim() === "") {
    throw new Error("--voice must not be empty");
  }
  if (!Number.isFinite(options.rate) || options.rate < 120 || options.rate > 300) {
    throw new Error("--rate must be between 120 and 300 words per minute");
  }
  if (!Number.isFinite(options.trimStart) || options.trimStart < 0) {
    throw new Error("--trim-start must be a non-negative number");
  }
  return options;
};

const sha256File = path =>
  createHash("sha256").update(readFileSync(path)).digest("hex");

const probeDuration = path => {
  const result = spawnSync(
    "ffprobe",
    [
      "-v",
      "error",
      "-show_entries",
      "format=duration",
      "-of",
      "default=noprint_wrappers=1:nokey=1",
      path,
    ],
    { encoding: "utf8" },
  );
  if (result.status !== 0) {
    throw new Error(`ffprobe failed for ${path}: ${result.stderr}`);
  }
  const duration = Number(result.stdout.trim());
  if (!Number.isFinite(duration) || duration <= 0) {
    throw new Error(`Could not read a positive duration from ${path}`);
  }
  return duration;
};

const findTrace = (trace, predicate, label) => {
  const event = trace.find(predicate);
  if (!event) {
    throw new Error(`Recording evidence is missing the ${label} trace event`);
  }
  return event;
};

/**
 * Maps the recorder's actual event trace onto narration start times in the
 * trimmed MP4. Exported for deterministic alignment tests.
 */
export const planNarration = (trace, trimStart = DEFAULT_TRIM_START) => {
  if (!Array.isArray(trace) || trace.length === 0) {
    throw new Error("Recording evidence has no trace");
  }
  const typing = findTrace(
    trace,
    event => event.phase === "recording" && event.status === "typing prompt",
    "typing prompt",
  );
  const sending = findTrace(
    trace,
    event => event.phase === "sending",
    "sending",
  );
  const receiving = findTrace(
    trace,
    event => event.phase === "receiving",
    "receiving",
  );
  const prioritize = findTrace(
    trace,
    event => event.priority === "high",
    "Prioritize state",
  );
  const forecast = findTrace(
    trace,
    event => event.tab === "forecast",
    "Forecast tab",
  );
  const end = findTrace(
    trace,
    event => event.phase === "recording" && event.status === "end card",
    "end-card",
  );
  const at = (event, offset = 0) =>
    Math.max(0.05, event.elapsedMs / 1000 - trimStart + offset);
  const sendingAt = at(sending, 0.1);
  return [
    { key: "intro", start: 0.18, text: NARRATION.intro },
    { key: "prompt", start: at(typing, -0.15), text: NARRATION.prompt },
    { key: "sending", start: sendingAt, text: NARRATION.sending },
    {
      key: "receiving",
      start: Math.max(at(receiving, -0.2), sendingAt + 4.4),
      text: NARRATION.receiving,
    },
    { key: "prioritize", start: at(prioritize, 0.1), text: NARRATION.prioritize },
    { key: "forecast", start: at(forecast, 0.1), text: NARRATION.forecast },
    { key: "end", start: at(end, 0.12), text: NARRATION.end },
  ];
};

const ensureTools = () => {
  if (process.platform !== "darwin") {
    throw new Error("Voice synthesis requires macOS `say`");
  }
  for (const tool of ["say", "ffmpeg", "ffprobe"]) {
    const check = spawnSync("which", [tool], {
      encoding: "utf8",
    });
    if (check.status !== 0) {
      throw new Error(`Missing required tool: ${tool}`);
    }
  }
};

const synthesizeSegment = ({ text, index, tempDir, voice, rate }) => {
  const aiffPath = join(tempDir, `segment-${index}.aiff`);
  const wavPath = join(tempDir, `segment-${index}.wav`);
  const speech = spawnSync(
    "say",
    ["-v", voice, "-r", String(rate), "-o", aiffPath, text],
    { encoding: "utf8" },
  );
  if (speech.status !== 0) {
    throw new Error(`say failed for segment ${index}: ${speech.stderr}`);
  }
  const convert = spawnSync(
    "ffmpeg",
    [
      "-y",
      "-i",
      aiffPath,
      "-ar",
      "48000",
      "-ac",
      "2",
      "-c:a",
      "pcm_s16le",
      wavPath,
    ],
    { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  if (convert.status !== 0) {
    throw new Error(`ffmpeg audio conversion failed: ${convert.stderr}`);
  }
  return {
    path: wavPath,
    durationSeconds: probeDuration(wavPath),
  };
};

const mixNarration = ({
  segments,
  targetDuration,
  outputPath,
}) => {
  const inputs = [];
  const filters = [];
  segments.forEach((segment, index) => {
    inputs.push("-i", segment.path);
    const delay = Math.round(segment.start * 1000);
    filters.push(`[${index}:a]adelay=${delay}|${delay}[s${index}]`);
  });
  const mixedInputs = segments.map((_, index) => `[s${index}]`).join("");
  const fadeStart = Math.max(0, targetDuration - 0.55);
  filters.push(
    `${mixedInputs}amix=inputs=${segments.length}:duration=longest:normalize=0,` +
      `volume=0.92,alimiter=limit=0.95,apad,atrim=0:${targetDuration.toFixed(3)},` +
      `afade=t=out:st=${fadeStart.toFixed(3)}:d=0.55[out]`,
  );
  const result = spawnSync(
    "ffmpeg",
    [
      "-y",
      ...inputs,
      "-filter_complex",
      filters.join(";"),
      "-map",
      "[out]",
      "-c:a",
      "pcm_s16le",
      "-ar",
      "48000",
      "-ac",
      "2",
      outputPath,
    ],
    { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  if (result.status !== 0) {
    throw new Error(`ffmpeg narration mix failed: ${result.stderr}`);
  }
  if (!existsSync(outputPath)) {
    throw new Error(`Narration mix did not create ${outputPath}`);
  }
};

const muxNarration = ({ video, narration, output }) => {
  const temporaryOutput = `${output}.voiceover-tmp.mp4`;
  rmSync(temporaryOutput, { force: true });
  const result = spawnSync(
    "ffmpeg",
    [
      "-y",
      "-i",
      video,
      "-i",
      narration,
      "-map",
      "0:v:0",
      "-map",
      "1:a:0",
      "-c:v",
      "copy",
      "-c:a",
      "aac",
      "-b:a",
      "160k",
      "-ar",
      "48000",
      "-movflags",
      "+faststart",
      "-shortest",
      temporaryOutput,
    ],
    { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  if (result.status !== 0) {
    throw new Error(`ffmpeg mux failed: ${result.stderr}`);
  }
  rmSync(output, { force: true });
  renameSync(temporaryOutput, output);
};

const main = async () => {
  const options = parseArgs(process.argv.slice(2));
  ensureTools();
  if (!existsSync(options.video)) {
    throw new Error(`Missing video: ${options.video}`);
  }
  if (!existsSync(options.evidence)) {
    throw new Error(`Missing evidence: ${options.evidence}`);
  }
  const evidence = JSON.parse(readFileSync(options.evidence, "utf8"));
  const segments = planNarration(evidence.trace, options.trimStart);
  const duration = probeDuration(options.video);
  for (const segment of segments) {
    if (segment.start >= duration - 0.2) {
      throw new Error(
        `Narration segment ${segment.key} starts after the video ends`,
      );
    }
  }
  const outputDir = dirname(options.output);
  mkdirSync(outputDir, { recursive: true });
  const tempDir = join(outputDir, `.voiceover-${process.pid}`);
  rmSync(tempDir, { recursive: true, force: true });
  mkdirSync(tempDir, { recursive: true });
  const synthesized = segments.map((segment, index) => ({
    ...segment,
    ...synthesizeSegment({
      text: segment.text,
      index,
      tempDir,
      voice: options.voice,
      rate: options.rate,
    }),
  }));
  for (let index = 0; index < synthesized.length - 1; index += 1) {
    const current = synthesized[index];
    const next = synthesized[index + 1];
    const end = current.start + current.durationSeconds;
    if (end > next.start - 0.05) {
      throw new Error(
        `Narration segment ${current.key} overlaps ${next.key}: ` +
          `${end.toFixed(2)}s > ${next.start.toFixed(2)}s`,
      );
    }
  }
  const narrationPath = join(tempDir, "narration.wav");
  mixNarration({
    segments: synthesized,
    targetDuration: duration,
    outputPath: narrationPath,
  });
  const narrationDuration = probeDuration(narrationPath);
  muxNarration({
    video: options.video,
    narration: narrationPath,
    output: options.output,
  });
  const keptAudio = join(outputDir, "openui-buildathon-voiceover.wav");
  if (options.keepAudio) {
    writeFileSync(keptAudio, readFileSync(narrationPath));
  }
  const voiceoverEvidence = {
    schemaVersion: 1,
    video: options.output,
    videoSha256: sha256File(options.output),
    voice: {
      provider: "macOS say",
      voice: options.voice,
      rate: options.rate,
    },
    narration: {
      path: options.keepAudio ? keptAudio : null,
      durationSeconds: Number(narrationDuration.toFixed(3)),
      sha256: sha256File(narrationPath),
    },
    segments: synthesized.map(segment => ({
      key: segment.key,
      startSeconds: Number(segment.start.toFixed(3)),
      durationSeconds: Number(segment.durationSeconds.toFixed(3)),
      text: segment.text,
    })),
  };
  const evidencePath = join(outputDir, "live-voiceover-evidence.json");
  writeFileSync(evidencePath, JSON.stringify(voiceoverEvidence, null, 2) + "\n");
  console.log(
    JSON.stringify(
      {
        output: options.output,
        durationSeconds: Number(narrationDuration.toFixed(3)),
        evidence: evidencePath,
        voice: options.voice,
        segments: voiceoverEvidence.segments,
      },
      null,
      2,
    ),
  );
  rmSync(tempDir, { recursive: true, force: true });
};

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  main().catch(error => {
    console.error(error.stack || String(error));
    process.exitCode = 1;
  });
}
