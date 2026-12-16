#!/usr/bin/env node

/**
 * Adds a local voiceover to the OpenUI Buildathon recording.
 *
 * The narration is aligned to the real recorder trace, so the spoken beats
 * follow the actual prompt, stream, validation, Prioritize, Forecast, and end
 * card events. Audio is synthesized with edge-tts neural voices by default;
 * macOS `say` remains available as a local fallback. Neither provider reads
 * credentials from the repository or writes secrets into evidence.
 */

import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  renameSync,
  rmSync,
  statSync,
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
const DEFAULT_PROVIDER = "edge-tts";
const DEFAULT_EDGE_VOICE = "en-US-AndrewNeural";
const DEFAULT_SAY_VOICE = "Samantha";
const DEFAULT_EDGE_RATE = -5;
const DEFAULT_SAY_RATE = 205;
const NARRATION_GAP_SECONDS = 0.12;
const DEFAULT_TRIM_START = 0.15;

const NARRATION = Object.freeze({
  intro:
    "OpenUI Lang to MoUI: three real model turns, streamed and rendered live.",
  prompt1:
    "I type the first request into an editable field: a Q4 revenue cockpit with metrics, tabs, a ticket table, signup, and Prioritize.",
  sending1: "Send starts a real request to DeepSeek V4.1 Flash.",
  receiving1:
    "The model's actual OpenUI Lang arrives chunk by chunk, and MoUI renders it live.",
  prioritize1: "Prioritize writes high into shared state.",
  forecast1: "Forecast switches the live render to its second tab.",
  prompt2:
    "Now I replace the prompt: retitle it Q4 Revenue Command Center, and add a quarterly revenue bar chart.",
  sending2:
    "A second real request streams a complete replacement program.",
  receiving2:
    "This response validates with the new bar chart and keeps the controls interactive.",
  prompt3:
    "Finally, I ask for a Reset priority button and another complete program.",
  sending3: "The third real request streams it.",
  receiving3:
    "The stream adds Reset priority, then writes normal back into state.",
  reset3: "Reset priority restores the normal state in the live renderer.",
  renderReview:
    "No canned fallback: three real requests, real streams, and one interactive MoUI result.",
  end:
    "Repository and run commands are on screen. The video and request evidence stay local.",
});

const usage = () => {
  console.error(`Usage: node scripts/openui-buildathon-voiceover.mjs [options]

Options:
  --video PATH       Silent MP4 to narrate (default: ${DEFAULT_VIDEO})
  --evidence PATH    Live recording evidence JSON (default: ${DEFAULT_EVIDENCE})
  --out PATH         Narrated MP4 (default: same as --video)
  --provider NAME    edge-tts (default) or say
  --voice NAME       Voice (default: ${DEFAULT_EDGE_VOICE} for edge-tts; ${DEFAULT_SAY_VOICE} for say)
  --rate VALUE       edge-tts percent (default: ${DEFAULT_EDGE_RATE}%); say WPM (default: ${DEFAULT_SAY_RATE})
  --trim-start SEC   Seconds already trimmed before the title card (default: ${DEFAULT_TRIM_START})
  --keep-audio       Keep the generated WAV beside the MP4
  --help             Show this help

The script reads recorder trace events to place narration on the real prompt,
stream, validation, Prioritize, Forecast, and end-card beats. edge-tts is
resolved from EDGE_TTS_BIN or PATH; set --provider say to use the local macOS
fallback.
`);
};

const parseArgs = argv => {
  const options = {
    video: DEFAULT_VIDEO,
    evidence: DEFAULT_EVIDENCE,
    output: undefined,
    provider: DEFAULT_PROVIDER,
    voice: undefined,
    rate: undefined,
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
    } else if (argument === "--provider") {
      options.provider = argv[index + 1] ?? options.provider;
      index += 1;
    } else if (argument === "--voice") {
      options.voice = argv[index + 1] ?? options.voice;
      index += 1;
    } else if (argument === "--rate") {
      options.rate = argv[index + 1] ?? options.rate;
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
  if (!["edge-tts", "say"].includes(options.provider)) {
    throw new Error("--provider must be edge-tts or say");
  }
  options.voice ??=
    options.provider === "edge-tts" ? DEFAULT_EDGE_VOICE : DEFAULT_SAY_VOICE;
  if (options.voice.trim() === "") {
    throw new Error("--voice must not be empty");
  }
  options.speechRate = normalizeSpeechRate(options.provider, options.rate);
  if (!Number.isFinite(options.trimStart) || options.trimStart < 0) {
    throw new Error("--trim-start must be a non-negative number");
  }
  return options;
};

/**
 * Normalize the provider-specific rate flag into a value, label, and unit.
 * Exported for deterministic CLI/evidence tests.
 */
export const normalizeSpeechRate = (provider, value) => {
  if (provider === "edge-tts") {
    const raw =
      value === undefined || value === null
        ? `${DEFAULT_EDGE_RATE}%`
        : String(value).trim();
    const match = raw.match(/^([+-]?\d+(?:\.\d+)?)%?$/);
    if (!match) {
      throw new Error("--rate for edge-tts must be a percent, for example -5%");
    }
    const percent = Number(match[1]);
    if (!Number.isFinite(percent) || percent < -20 || percent > 20) {
      throw new Error("--rate for edge-tts must be between -20% and 20%");
    }
    const label = `${percent >= 0 ? "+" : ""}${percent}%`;
    return {
      value: percent,
      label,
      unit: "percent",
    };
  }
  if (provider === "say") {
    const raw =
      value === undefined || value === null
        ? String(DEFAULT_SAY_RATE)
        : String(value).trim();
    const wordsPerMinute = Number(raw);
    if (
      !Number.isInteger(wordsPerMinute) ||
      wordsPerMinute < 120 ||
      wordsPerMinute > 300
    ) {
      throw new Error("--rate for say must be between 120 and 300 WPM");
    }
    return {
      value: wordsPerMinute,
      label: String(wordsPerMinute),
      unit: "words-per-minute",
    };
  }
  throw new Error("--provider must be edge-tts or say");
};

const sha256File = path =>
  createHash("sha256").update(readFileSync(path)).digest("hex");

const probeDuration = (path, ffprobe = "ffprobe") => {
  const result = spawnSync(
    ffprobe,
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
  const turnEvent = (turn, predicate, label) =>
    findTrace(
      trace,
      event => event.turn === turn && predicate(event),
      `turn ${turn} ${label}`,
    );
  const typing1 = turnEvent(
    1,
    event => event.phase === "recording" && event.status === "typing prompt 1",
    "typing prompt",
  );
  const sending1 = turnEvent(1, event => event.phase === "sending", "sending");
  const receiving1 = turnEvent(
    1,
    event => event.phase === "receiving",
    "receiving",
  );
  const prioritize1 = turnEvent(
    1,
    event => event.priority === "high" && event.phase === "complete",
    "Prioritize state",
  );
  const forecast1 = turnEvent(
    1,
    event => event.tab === "forecast" && event.phase === "complete",
    "Forecast tab",
  );
  const typing2 = turnEvent(
    2,
    event => event.phase === "recording" && event.status === "typing prompt 2",
    "typing prompt",
  );
  const sending2 = turnEvent(2, event => event.phase === "sending", "sending");
  const receiving2 = turnEvent(
    2,
    event => event.phase === "receiving",
    "receiving",
  );
  const typing3 = turnEvent(
    3,
    event => event.phase === "recording" && event.status === "typing prompt 3",
    "typing prompt",
  );
  const sending3 = turnEvent(3, event => event.phase === "sending", "sending");
  const receiving3 = turnEvent(
    3,
    event => event.phase === "receiving",
    "receiving",
  );
  const reset3 = turnEvent(
    3,
    event =>
      event.phase === "complete" &&
      event.status === "reset priority action",
    "Reset priority state",
  );
  const renderReview = turnEvent(
    3,
    event =>
      event.phase === "recording" && event.status === "render review",
    "render-review",
  );
  const end = findTrace(
    trace,
    event =>
      event.turn === 3 &&
      event.phase === "recording" &&
      event.status === "end card",
    "end-card",
  );
  const at = (event, offset = 0) =>
    Math.max(0.05, event.elapsedMs / 1000 - trimStart + offset);
  const sending1At = at(sending1, 0.05);
  const sending2At = at(sending2, 0.05);
  const sending3At = at(sending3, 0.05);
  return [
    { key: "intro", start: 0.18, text: NARRATION.intro },
    { key: "prompt1", start: at(typing1, 0.05), text: NARRATION.prompt1 },
    { key: "sending1", start: sending1At, text: NARRATION.sending1 },
    {
      key: "receiving1",
      start: Math.max(at(receiving1, 0.1), sending1At + 3.8),
      text: NARRATION.receiving1,
    },
    {
      key: "prioritize1",
      start: at(prioritize1, 0.1),
      text: NARRATION.prioritize1,
    },
    { key: "forecast1", start: at(forecast1, 0.1), text: NARRATION.forecast1 },
    { key: "prompt2", start: at(typing2, 0.05), text: NARRATION.prompt2 },
    { key: "sending2", start: sending2At, text: NARRATION.sending2 },
    {
      key: "receiving2",
      start: Math.max(at(receiving2, 0.1), sending2At + 3.8),
      text: NARRATION.receiving2,
    },
    { key: "prompt3", start: at(typing3, 0.05), text: NARRATION.prompt3 },
    { key: "sending3", start: sending3At, text: NARRATION.sending3 },
    {
      key: "receiving3",
      start: Math.max(at(receiving3, 0.1), sending3At + 3.8),
      text: NARRATION.receiving3,
    },
    { key: "reset3", start: at(reset3, 0.1), text: NARRATION.reset3 },
    {
      key: "renderReview",
      start: Math.max(at(renderReview, 0.1), at(reset3, 0.1) + 3.4),
      text: NARRATION.renderReview,
    },
    { key: "end", start: at(end, 0.12), text: NARRATION.end },
  ];
};

/**
 * Keep narration anchored to each real trace beat while preventing overlap.
 * A segment never starts before its planned trace time; if the previous
 * spoken segment is still running, it waits for the configured gap instead.
 * Exported for deterministic alignment tests.
 */
export const alignSegments = (segments, gap = NARRATION_GAP_SECONDS) => {
  if (!Array.isArray(segments) || segments.length === 0) {
    throw new Error("Narration segments must be a non-empty array");
  }
  if (!Number.isFinite(gap) || gap < 0) {
    throw new Error("Narration gap must be a non-negative number");
  }
  let previousEnd = Number.NEGATIVE_INFINITY;
  return segments.map((segment, index) => {
    if (
      !segment ||
      !Number.isFinite(segment.start) ||
      !Number.isFinite(segment.durationSeconds) ||
      segment.start < 0 ||
      segment.durationSeconds <= 0
    ) {
      throw new Error(`Narration segment ${index} has invalid timing`);
    }
    const start =
      index === 0
        ? segment.start
        : Math.max(segment.start, previousEnd + gap);
    previousEnd = start + segment.durationSeconds;
    return {
      ...segment,
      plannedStartSeconds: segment.start,
      start,
      alignmentDelaySeconds: start - segment.start,
    };
  });
};

const commandPath = command => {
  if (command.includes("/")) {
    const resolved = resolve(command);
    return existsSync(resolved) ? resolved : null;
  }
  const check = spawnSync("which", [command], { encoding: "utf8" });
  return check.status === 0 ? check.stdout.trim().split(/\r?\n/)[0] : null;
};

const requireCommand = (command, hint) => {
  const path = commandPath(command);
  if (!path) {
    throw new Error(`Missing required tool: ${command}${hint ? `. ${hint}` : ""}`);
  }
  return path;
};

const edgeTtsVersion = edgeTtsBin => {
  const result = spawnSync(edgeTtsBin, ["--version"], {
    encoding: "utf8",
  });
  if (result.status !== 0) {
    throw new Error(
      `edge-tts is not executable: ${result.stderr || result.stdout}`,
    );
  }
  const output = `${result.stdout}\n${result.stderr}`;
  return output.match(/\b\d+\.\d+\.\d+\b/)?.[0] ?? null;
};

const ensureTools = provider => {
  const ffmpeg = requireCommand("ffmpeg");
  const ffprobe = requireCommand("ffprobe");
  if (provider === "edge-tts") {
    const configured = process.env.EDGE_TTS_BIN || "edge-tts";
    const edgeTtsBin = requireCommand(
      configured,
      "Install edge-tts or set EDGE_TTS_BIN",
    );
    return {
      provider,
      ffmpeg,
      ffprobe,
      edgeTtsBin,
      edgeTtsVersion: edgeTtsVersion(edgeTtsBin),
    };
  }
  if (process.platform !== "darwin") {
    throw new Error("The `say` fallback requires macOS");
  }
  return {
    provider,
    ffmpeg,
    ffprobe,
    say: requireCommand("say"),
    edgeTtsVersion: null,
  };
};

const convertToPcmWav = ({ ffmpeg, input, output, label }) => {
  const convert = spawnSync(
    ffmpeg,
    [
      "-y",
      "-i", input,
      "-ar",
      "48000",
      "-ac",
      "2",
      "-c:a",
      "pcm_s16le",
      output,
    ],
    { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  );
  if (convert.status !== 0) {
    throw new Error(`${label} audio conversion failed: ${convert.stderr}`);
  }
  if (!existsSync(output) || statSync(output).size === 0) {
    throw new Error(`${label} audio conversion produced an empty file`);
  }
};

const synthesizeSegment = ({
  text,
  index,
  tempDir,
  provider,
  voice,
  speechRate,
  tools,
}) => {
  const sourcePath = join(
    tempDir,
    `segment-${index}.${provider === "edge-tts" ? "mp3" : "aiff"}`,
  );
  const wavPath = join(tempDir, `segment-${index}.wav`);
  if (provider === "edge-tts") {
    const speech = spawnSync(
      tools.edgeTtsBin,
      [
        "--voice",
        voice,
        `--rate=${speechRate.label}`,
        "--text",
        text,
        "--write-media",
        sourcePath,
      ],
      { encoding: "utf8" },
    );
    if (speech.status !== 0) {
      throw new Error(
        `edge-tts failed for segment ${index}: ${speech.stderr || speech.stdout}`,
      );
    }
    if (!existsSync(sourcePath) || statSync(sourcePath).size === 0) {
      throw new Error(`edge-tts wrote no audio for segment ${index}`);
    }
  } else {
    const speech = spawnSync(
      tools.say,
      ["-v", voice, "-r", String(speechRate.value), "-o", sourcePath, text],
      { encoding: "utf8" },
    );
    if (speech.status !== 0) {
      throw new Error(`say failed for segment ${index}: ${speech.stderr}`);
    }
  }
  convertToPcmWav({
    ffmpeg: tools.ffmpeg,
    input: sourcePath,
    output: wavPath,
    label: `${provider} segment ${index}`,
  });
  return {
    path: wavPath,
    durationSeconds: probeDuration(wavPath, tools.ffprobe),
  };
};

const mixNarration = ({ segments, targetDuration, outputPath, ffmpeg }) => {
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
    ffmpeg,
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

const muxNarration = ({ video, narration, output, ffmpeg }) => {
  const temporaryOutput = `${output}.voiceover-tmp.mp4`;
  rmSync(temporaryOutput, { force: true });
  const result = spawnSync(
    ffmpeg,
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
  const tools = ensureTools(options.provider);
  if (!existsSync(options.video)) {
    throw new Error(`Missing video: ${options.video}`);
  }
  if (!existsSync(options.evidence)) {
    throw new Error(`Missing evidence: ${options.evidence}`);
  }
  const evidence = JSON.parse(readFileSync(options.evidence, "utf8"));
  const duration = probeDuration(options.video, tools.ffprobe);
  const sourceVideoSha256 = sha256File(options.video);
  const plannedSegments = planNarration(evidence.trace, options.trimStart);
  for (const segment of plannedSegments) {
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
  try {
    const synthesized = plannedSegments.map((segment, index) => ({
      ...segment,
      ...synthesizeSegment({
        text: segment.text,
        index,
        tempDir,
        provider: options.provider,
        voice: options.voice,
        speechRate: options.speechRate,
        tools,
      }),
    }));
    const aligned = alignSegments(synthesized);
    for (const segment of aligned) {
      const end = segment.start + segment.durationSeconds;
      if (segment.start >= duration - 0.2) {
        throw new Error(
          `Narration segment ${segment.key} starts after the video ends`,
        );
      }
      if (end > duration - 0.25) {
        throw new Error(
          `Narration segment ${segment.key} is truncated at ${duration.toFixed(3)}s: ` +
            `ends at ${end.toFixed(3)}s`,
        );
      }
    }
    const narrationPath = join(tempDir, "narration.wav");
    mixNarration({
      segments: aligned,
      targetDuration: duration,
      outputPath: narrationPath,
      ffmpeg: tools.ffmpeg,
    });
    const narrationDuration = probeDuration(narrationPath, tools.ffprobe);
    muxNarration({
      video: options.video,
      narration: narrationPath,
      output: options.output,
      ffmpeg: tools.ffmpeg,
    });
    const keptAudio = join(outputDir, "openui-buildathon-voiceover.wav");
    if (options.keepAudio) {
      writeFileSync(keptAudio, readFileSync(narrationPath));
    }
    const voiceoverEvidence = {
      schemaVersion: 1,
      video: options.output,
      videoDurationSeconds: Number(duration.toFixed(3)),
      sourceVideoSha256,
      videoSha256: sha256File(options.output),
      voice: {
        provider: options.provider,
        providerVersion: tools.edgeTtsVersion,
        voice: options.voice,
        rate: {
          value: options.speechRate.value,
          label: options.speechRate.label,
          unit: options.speechRate.unit,
        },
      },
      alignment: {
        gapSeconds: NARRATION_GAP_SECONDS,
        speechEndSeconds: Number(
          Math.max(
            ...aligned.map(
              segment => segment.start + segment.durationSeconds,
            ),
          ).toFixed(3),
        ),
      },
      narration: {
        path: options.keepAudio ? keptAudio : null,
        durationSeconds: Number(narrationDuration.toFixed(3)),
        sha256: sha256File(narrationPath),
      },
      segments: aligned.map(segment => ({
        key: segment.key,
        plannedStartSeconds: Number(segment.plannedStartSeconds.toFixed(3)),
        startSeconds: Number(segment.start.toFixed(3)),
        durationSeconds: Number(segment.durationSeconds.toFixed(3)),
        alignmentDelaySeconds: Number(
          segment.alignmentDelaySeconds.toFixed(3),
        ),
        text: segment.text,
      })),
    };
    const evidencePath = join(outputDir, "live-voiceover-evidence.json");
    writeFileSync(
      evidencePath,
      JSON.stringify(voiceoverEvidence, null, 2) + "\n",
    );
    console.log(
      JSON.stringify(
        {
          output: options.output,
          durationSeconds: voiceoverEvidence.videoDurationSeconds,
          speechEndSeconds: voiceoverEvidence.alignment.speechEndSeconds,
          evidence: evidencePath,
          provider: options.provider,
          providerVersion: tools.edgeTtsVersion,
          voice: options.voice,
          rate: options.speechRate.label,
          segments: voiceoverEvidence.segments,
        },
        null,
        2,
      ),
    );
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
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
