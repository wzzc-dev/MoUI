---
name: moui-dev
description: Inspect, validate, test, drive, screenshot, and scaffold MoUI projects through the stable `moui agent` CLI. Use when an external agent needs to read a MoUI view/layout/render/semantics report, run project checks or tests, replay semantic actions with assertions, capture an offscreen UI screenshot, or create a MoUI project from a workspace.
---

# MoUI Dev

Use this skill when an external agent host drives a MoUI project. The MoUI CLI
is the only integration surface: do not import MoUI packages, invent an IR, or
write a second tool registry.

## Preflight

```sh
moui --version --json
moui agent capabilities --json
```

The version result must fall inside the range declared by `skill.json`.
`capabilities` is the machine-readable catalog: use it to confirm command
names, features, schema versions, and error codes instead of guessing. The
bundle also contains `reference/catalog.md` and `reference/catalog.json`,
generated from `skill.json`; they are a view of the manifest, not a second
command registry. A missing
`moui` binary, an out-of-range version, or a missing allowlist entry is a hard
failure; do not fall back to inventing commands.

## Read-only commands

These are the only commands that may run as fixed-argv skill invocations. All
of them use the current workspace as the project root and return one JSON
object on stdout.

| Name | argv |
|---|---|
| `moui.version` | `moui --version --json` |
| `moui.capabilities` | `moui agent capabilities --json` |
| `moui.inspect` | `moui agent inspect --project . --json` |
| `moui.describe` | `moui agent describe --project . --json` |
| `moui.doctor` | `moui doctor --json` |
| `moui.validate` | `moui agent validate --project . --json` |
| `moui.test` | `moui agent test --project . --json` |

`moui.inspect` mounts the app's `program()` in an offscreen runtime, paints one
frame, and returns `report` (`runtime`, `view_tree`, `layout`, `render`,
`semantics`) plus `diagnostics`. The report is derived for that invocation and
is never persisted. It is not project source and must not be written back. Use
`--only semantics`, `--compact`, and `--node ID` when the report would be too
large for the host context.

`moui.describe` is the compact semantics view: it returns node records and
suggested drive targets, preferring app-authored `semanticId` values, then
unique labels, then `nodeId`. Use it to choose stable handles before writing a
drive script; `--limit` bounds the response.

`moui.validate` folds doctor checks, `moon check --target native`, project
tests, and existing runtime evidence manifests into `checks[]`. Missing
evidence is `skipped`, not a synthetic device run. `--checks doctor,build,test,verify`
selects a subset.

`moui.test` runs the project tests and returns `summary` plus per-test
`failures[]` (`package`, `file`, `line`, `name`, `detail`). Use it instead of
parsing raw `moon test` text.

## Write operations

These are ordinary agent tools, not read-only skill entries. They need the
host's normal approval/Decision path.

```sh
moui agent drive --project . --script .monexus/drive.json --out .monexus/artifacts/drive --json
moui agent screenshot --project . --out .monexus/artifacts/ui.png --json
moui agent screenshot --project . --out .monexus/artifacts/ui.png --baseline .monexus/artifacts/baseline.png --json
moui agent init --here --json
```

- `drive` replays a JSON script of semantic actions and assertions against one
  offscreen runtime, writing PNGs for screenshot steps. Actions are dispatched
  by `semanticId`, `nodeId`, or `label` through the committed semantics API; it
  is not a second action protocol or an IR. A failing step returns
  `error.code = drive_failed` (exit 1) with the steps completed so far.
- `screenshot` returns `artifact.path`; open the PNG from the workspace. V1
  does not create an image Artifact record. With `--baseline PATH` it compares
  RGBA pixels, writes `<out>.diff.png` (changed pixels in red), and returns
  `error.code = baseline_mismatch` (exit 1) when the changed-pixel count exceeds
  `--max-diff-pixels` (default 0).
- `init` writes a project into the current directory. Run it only in an empty
  directory (no `moon.mod`).
- Source edits are ordinary file edits. Always show the owner the source diff,
  the screenshot path, and the validation result.

## Drive scripts

One JSON object with a non-empty `steps` array. Each step is exactly one of
`action`, `wait`, `assert`, or `screenshot`:

```json
{"steps": [
  {"action": {"target": {"semanticId": "counter.increment"}, "kind": "Activate"}},
  {"wait": {"ms": 100, "frames": 2}},
  {"assert": {"contains": "Count: 1"}},
  {"assert": {"present": {"label": "Reset"}}},
  {"screenshot": "after-increment"}
]}
```

Prefer `semanticId` targets when the app declares them; fall back to `label`
for controls without app-authored IDs. The probe stops at the first failure,
so order steps from setup through assertion and put screenshots after the
assertions they support.

## Recommended loop

1. `moui.inspect` (or `moui agent inspect --project . --json`) to read the
   current view/layout/render/semantics state.
2. Edit source files in the workspace. There is no persistent IR to update.
3. `moui agent test --project . --json` to catch behavior regressions.
4. `moui agent describe --project . --json` when writing a drive script, so the
   script targets semantic IDs instead of screen coordinates.
5. `moui agent drive --project . --script <workspace path> --json` to replay a
   user path and check the resulting semantics.
6. `moui agent screenshot --project . --out <workspace path> --json` to render
   a preview; add `--baseline` for a visual regression check.
7. `moui agent validate --project . --json` until `ok` is true.
8. Ask the owner to review the source diff, the screenshots, the drive report,
   and the validation report.

## Boundaries

- The workspace root is one MoUI project; V1 has no multi-project selector.
- Never pass arbitrary argv through the skill host: only the fixed commands in
  `skill.json` are invocable.
- Keep `--project .`, drive scripts, and screenshot output inside the workspace.
- Do not download or install `moui` automatically, and do not run remote/SSH
  commands.
