import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  LINUX_ORCA_APP,
  LINUX_ORCA_ROUTE,
} from "./validate-linux-orca-evidence.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));

const spawn = (command, args, options = {}) =>
  spawnSync(command, args, {
    cwd: repoRoot,
    encoding: "utf8",
    timeout: 5000,
    ...options,
  });

const text = (command, args, options = {}) => {
  const result = spawn(command, args, options);
  return (result.stdout ?? "").trim();
};

const commandExists = command => {
  const result = spawn("sh", ["-c", `command -v ${JSON.stringify(command)}`]);
  return result.status === 0 && Boolean(result.stdout.trim());
};

const osRelease = () => {
  try {
    const content = readFileSync("/etc/os-release", "utf8");
    const fields = Object.fromEntries(
      content.split(/\r?\n/)
        .map(line => line.match(/^([A-Z0-9_]+)=(.*)$/))
        .filter(Boolean)
        .map(match => [match[1], match[2].replace(/^"|"$/g, "")]),
    );
    return {
      os: fields.PRETTY_NAME ?? "Linux",
      versionId: fields.VERSION_ID ?? "",
      kernel: text("uname", ["-r"]),
    };
  } catch {
    return { os: "Linux", versionId: "", kernel: text("uname", ["-r"]) };
  }
};

const readlink = path => {
  const result = spawn("readlink", ["-f", path]);
  return result.status === 0 ? result.stdout.trim() : path;
};

const processLines = () => {
  const uid = typeof process.getuid === "function" ? process.getuid() : 0;
  const result = spawn("ps", ["-u", String(uid), "-o", "pid=,args="]);
  if (result.status !== 0) return [];
  return result.stdout
    .split(/\r?\n/)
    .map(line => line.trim())
    .filter(Boolean)
    .map(line => {
      const match = line.match(/^(\d+)\s+(.*)$/);
      return match ? { pid: Number(match[1]), args: match[2] } : null;
    })
    .filter(Boolean);
};

const isOrcaCodingCli = line =>
  line.includes("/.orca/") ||
  line.includes("/orca-remote/") ||
  line.includes("/.orca/cli/");

const isGnomeOrcaLine = line => {
  if (isOrcaCodingCli(line)) return false;
  if (line.includes("/usr/bin/orca")) return true;
  if (line.includes("/usr/lib/python3/dist-packages/orca")) return true;
  const tokens = line.split(/\s+/);
  return tokens.some(token => {
    if (!token.includes("/orca") || token.includes("/.orca")) return false;
    const real = readlink(token);
    return real === "/usr/bin/orca" ||
      real.startsWith("/usr/lib/python3/dist-packages/orca") ||
      real.startsWith("/usr/share/orca");
  });
};

const tokenBasename = token => {
  const normalized = token.replace(/[),;]+$/g, "");
  const slash = normalized.lastIndexOf("/");
  return slash >= 0 ? normalized.slice(slash + 1) : normalized;
};

export const isGnomeShellLine = line => {
  if (isOrcaCodingCli(line)) return false;
  return line.split(/\s+/).some(token => tokenBasename(token) === "gnome-shell");
};

export const isSpeechDispatcherLine = line =>
  line.split(/\s+/).some(token => tokenBasename(token) === "speech-dispatcher");

const processStart = pid => text("ps", ["-o", "lstart=", "-p", String(pid)]);
const processExe = pid => readlink(`/proc/${pid}/exe`);
const processCmdline = pid => {
  try {
    return readFileSync(`/proc/${pid}/cmdline`, "utf8")
      .split("\0")
      .filter(Boolean)
      .join(" ");
  } catch {
    return "";
  }
};

const packageFacts = packageName => {
  const result = spawn("dpkg-query", [
    "-W",
    "-f=${Status}\t${Version}\n",
    packageName,
  ]);
  if (result.status !== 0) {
    return { installed: false, packageVersion: null, status: null };
  }
  const [status, version] = result.stdout.trim().split("\t");
  return {
    installed: status?.includes("install ok installed") ?? false,
    packageVersion: version ?? null,
    status: status ?? null,
  };
};

const versionFromPackage = packageVersion =>
  packageVersion ? packageVersion.split("-")[0] : null;

const atspiBusAddress = () => {
  if (!commandExists("gdbus")) return null;
  const result = spawn("gdbus", [
    "call",
    "--session",
    "--dest",
    "org.a11y.Bus",
    "--object-path",
    "/org/a11y/bus",
    "--method",
    "org.a11y.Bus.GetAddress",
  ]);
  if (result.status !== 0) return null;
  const match = result.stdout.match(/\(\s*'([^']+)'/);
  return match?.[1] ?? null;
};

const pythonAtspiAvailable = () => {
  const result = spawn("python3", [
    "-c",
    "import pyatspi; print(pyatspi.__version__)",
  ]);
  return result.status === 0 ? result.stdout.trim() : null;
};

const pulseFacts = () => {
  if (!commandExists("pactl")) {
    return { available: false, server: null, defaultSink: null };
  }
  const result = spawn("pactl", ["info"]);
  if (result.status !== 0) {
    return { available: false, server: null, defaultSink: null };
  }
  const server = result.stdout.match(/^Server Name:\s*(.+)$/m)?.[1]?.trim() ?? null;
  const defaultSink = result.stdout.match(/^Default Sink:\s*(.+)$/m)?.[1]?.trim() ?? null;
  return { available: Boolean(server), server, defaultSink };
};

const audioFacts = () => {
  let pcmDevices = [];
  try {
    pcmDevices = readdirSync("/dev/snd")
      .filter(name => /^pcmC\d+D\d+p$/.test(name))
      .map(name => `/dev/snd/${name}`);
  } catch {
    pcmDevices = [];
  }
  const pulse = pulseFacts();
  const pipewire = processLines().some(process =>
    /(^|\s)(pipewire|wireplumber)(\s|$)/.test(process.args),
  );
  const aplay = spawn("aplay", ["-l"]);
  const alsaCards = aplay.status === 0
    ? aplay.stdout.split(/\r?\n/).filter(line => /^card \d+:/.test(line)).length
    : 0;
  const audioOutputAvailable =
    pulse.available || alsaCards > 0 || pcmDevices.length > 0;
  return {
    pcmDevices,
    alsaCards,
    pulseServer: pulse.server,
    pulseSink: pulse.defaultSink,
    pipewireRunning: pipewire,
    audioServer: pulse.available ? "pulseaudio" : pipewire ? "pipewire" : "unavailable",
    audioDevice: pulse.defaultSink ?? pcmDevices[0] ?? (alsaCards > 0 ? "alsa" : ""),
    audioOutputAvailable,
  };
};

const loginctlFacts = sessionId => {
  if (!sessionId || !commandExists("loginctl")) return {};
  const result = spawn("loginctl", [
    "show-session",
    sessionId,
    "-p",
    "Type",
    "-p",
    "Class",
    "-p",
    "Active",
    "-p",
    "Remote",
  ]);
  if (result.status !== 0) return {};
  return Object.fromEntries(
    result.stdout.split(/\r?\n/).filter(Boolean).map(line => {
      const [key, ...rest] = line.split("=");
      return [key, rest.join("=")];
    }),
  );
};

export const chooseActiveGraphicalSession = sessions =>
  sessions.find(session =>
    ["x11", "wayland"].includes(session.Type) &&
    session.Class === "user" &&
    session.Active === "yes" &&
    session.Remote !== "yes",
  )?.id ?? "";

const activeGraphicalSessionId = () => {
  if (!commandExists("loginctl")) return "";
  const result = spawn("loginctl", ["list-sessions", "--no-legend"]);
  if (result.status !== 0) return "";
  const uid = typeof process.getuid === "function" ? String(process.getuid()) : "";
  const sessions = result.stdout
    .split(/\r?\n/)
    .map(line => line.trim())
    .filter(Boolean)
    .map(line => {
      const [id, sessionUid] = line.split(/\s+/);
      return { id, uid: sessionUid };
    })
    .filter(session => session.id && session.uid === uid)
    .map(session => ({ ...session, ...loginctlFacts(session.id) }));
  return chooseActiveGraphicalSession(sessions);
};

const drmFacts = () => {
  const root = "/sys/class/drm";
  if (!existsSync(root)) return { connectors: [], physicalDisplay: false };
  let connectors = [];
  try {
    connectors = readdirSync(root)
      .filter(name => name.includes("-"))
      .map(name => ({
        name,
        status: readFileSync(resolve(root, name, "status"), "utf8").trim(),
      }))
      .filter(connector => connector.status === "connected");
  } catch {
    connectors = [];
  }
  return {
    connectors,
    physicalDisplay: connectors.some(connector => !/Virtual/i.test(connector.name)),
  };
};

const collectSession = () => {
  const ssh = Boolean(process.env.SSH_CONNECTION);
  const envType = process.env.XDG_SESSION_TYPE ?? "";
  const sessionId = process.env.XDG_SESSION_ID || activeGraphicalSessionId();
  const login = loginctlFacts(sessionId);
  const type = envType || login.Type || "";
  const display = process.env.DISPLAY ?? "";
  const waylandDisplay = process.env.WAYLAND_DISPLAY ?? "";
  const desktop = process.env.XDG_CURRENT_DESKTOP ?? "";
  const gnomeShellRunning = processLines().some(process => isGnomeShellLine(process.args));
  const sessionClass = process.env.XDG_SESSION_CLASS ?? login.Class ?? "";
  const active = login.Active === "yes";
  const remote = ssh || login.Remote === "yes";
  const interactive =
    (type === "wayland" || type === "x11") &&
    Boolean(display || waylandDisplay) &&
    gnomeShellRunning &&
    !remote &&
    sessionClass === "user" &&
    (!sessionId || active);
  const drm = drmFacts();
  return {
    type,
    desktop,
    display: waylandDisplay || display,
    x11Display: display,
    waylandDisplay,
    sessionId,
    sessionClass,
    active,
    remote,
    ssh,
    gnomeShellRunning,
    interactive,
    headless: !interactive,
    physicalDisplay: drm.physicalDisplay,
    drmConnectors: drm.connectors,
    loginctl: login,
  };
};

const collectReader = () => {
  const systemPath = "/usr/bin/orca";
  const packageInfo = packageFacts("orca");
  const processes = processLines()
    .filter(process => isGnomeOrcaLine(process.args))
    .map(process => ({
      pid: process.pid,
      cmdline: processCmdline(process.pid) || process.args,
      exePath: processExe(process.pid),
      startedAt: processStart(process.pid),
    }));
  const running = processes.length > 0;
  const installed = existsSync(systemPath) || packageInfo.installed;
  return {
    kind: "gnome-orca",
    installed,
    running,
    binaryPath: existsSync(systemPath) ? systemPath : "",
    launcherPath: commandExists("orca") ? text("sh", ["-c", "command -v orca"]) : "",
    packageVersion: packageInfo.packageVersion,
    version: versionFromPackage(packageInfo.packageVersion),
    pid: processes[0]?.pid ?? null,
    startedAt: processes[0]?.startedAt ?? null,
    cmdline: processes[0]?.cmdline ?? "",
    exePath: processes[0]?.exePath ?? "",
    atspiBusAddress: atspiBusAddress(),
    pythonAtspiVersion: pythonAtspiAvailable(),
    processes,
  };
};

const collectSpeech = () => {
  const systemPaths = ["/usr/bin/speech-dispatcher", "/usr/libexec/speech-dispatcher"];
  const systemPath = systemPaths.find(path => existsSync(path)) ?? "";
  const packageInfo = packageFacts("speech-dispatcher");
  const processes = processLines()
    .filter(process =>
      isSpeechDispatcherLine(process.args) &&
      !process.args.includes("record-linux-orca-evidence"),
    )
    .map(process => ({
      pid: process.pid,
      cmdline: processCmdline(process.pid) || process.args,
      exePath: processExe(process.pid),
      startedAt: processStart(process.pid),
    }));
  const running = processes.length > 0;
  const socketCandidates = [
    `/run/user/${typeof process.getuid === "function" ? process.getuid() : 1000}/speech-dispatcher/speechd.sock`,
    `${process.env.HOME ?? ""}/.cache/speech-dispatcher/speechd.sock`,
    `${process.env.HOME ?? ""}/.speech-dispatcher/speechd.sock`,
  ];
  const socketPath = socketCandidates.find(path => path && existsSync(path)) ?? "";
  const audio = audioFacts();
  return {
    kind: "speech-dispatcher",
    installed: Boolean(systemPath) || packageInfo.installed,
    running,
    binaryPath: systemPath || processes[0]?.exePath || "",
    spdSayPath: commandExists("spd-say") ? text("sh", ["-c", "command -v spd-say"]) : "",
    packageVersion: packageInfo.packageVersion,
    version: versionFromPackage(packageInfo.packageVersion),
    pid: processes[0]?.pid ?? null,
    startedAt: processes[0]?.startedAt ?? null,
    socketPath,
    ...audio,
  };
};

export const collectLinuxOrcaStatus = ({
  command = "node scripts/record-linux-orca-evidence.mjs --status",
  observedAt = new Date().toISOString(),
} = {}) => {
  const facts = osRelease();
  const session = collectSession();
  const reader = collectReader();
  const speech = collectSpeech();
  return {
    schemaVersion: 1,
    observedAt,
    commit: text("git", ["rev-parse", "HEAD"]),
    host: text("uname", ["-n"]),
    os: facts.os,
    osVersionId: facts.versionId,
    osBuild: facts.kernel,
    kernel: facts.kernel,
    architecture: text("uname", ["-m"]),
    platformSupported: process.platform === "linux",
    probe: {
      app: LINUX_ORCA_APP,
      route: LINUX_ORCA_ROUTE,
    },
    session,
    reader,
    speech,
    automation: {
      screenReaderLaunchedByProducer: false,
      screenReaderToggledByProducer: false,
      screenReaderControlAutomationUsed: false,
      speechDispatcherStartedByProducer: false,
    },
    command,
  };
};
