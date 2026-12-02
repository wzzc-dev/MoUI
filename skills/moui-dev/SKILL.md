---
name: moui-dev
description: Inspect, validate, screenshot, and scaffold MoUI projects through the stable `moui agent` CLI. Use when an external agent needs to read a MoUI view/layout/render/semantics report, run project checks, capture an offscreen UI screenshot, or create a MoUI project from a workspace.
---

# MoUI Dev

Use this skill when an external agent host drives a MoUI project. The MoUI CLI
is the only integration surface: do not import MoUI packages, invent an IR, or
write a second tool registry.

## Preflight

```sh
moui --version --json
```

The result must report a version inside the range declared by `skill.json`.
A missing `moui` binary, an out-of-range version, or a missing allowlist entry
is a hard failure; do not fall back to guessing commands.

## Read-only commands

These are the only commands that may run as fixed-argv skill invocations. All
of them use the current workspace as the project root and return one JSON
object on stdout.

| Name | argv |
|---|---|
| `moui.version` | `moui --version --json` |
| `moui.inspect` | `moui agent inspect --project . --json` |
| `moui.doctor` | `moui doctor --json` |
| `moui.validate` | `moui agent validate --project . --json` |

`moui.inspect` mounts the app's `program()` in an offscreen runtime, paints one
frame, and returns `report` (`runtime`, `view_tree`, `layout`, `render`,
`semantics`) plus `diagnostics`. The report is derived for that invocation and
is never persisted. It is not project source and must not be written back.

`moui.validate` folds doctor checks, `moon check --target native`, project
tests, and existing runtime evidence manifests into `checks[]`. Missing
evidence is `skipped`, not a synthetic device run.

## Write operations

These are ordinary agent tools, not read-only skill entries. They need the
host's normal approval/Decision path.

```sh
moui agent screenshot --project . --out .monexus/artifacts/ui.png --json
moui agent init --here --json
```

- `screenshot` returns `artifact.path`; open the PNG from the workspace. V1
  does not create an image Artifact record.
- `init` writes a project into the current directory. Run it only in an empty
  directory (no `moon.mod`).
- Source edits are ordinary file edits. Always show the owner the source diff,
  the screenshot path, and the validation result.

## Recommended loop

1. `moui.inspect` (or `moui agent inspect --project . --json`) to read the
   current view/layout/render/semantics state.
2. Edit source files in the workspace. There is no persistent IR to update.
3. `moui agent screenshot --project . --out <workspace path> --json` to render
   a preview.
4. `moui agent validate --project . --json` until `ok` is true.
5. Ask the owner to review the source diff, the PNG, and the validation report.

## Boundaries

- The workspace root is one MoUI project; V1 has no multi-project selector.
- Never pass arbitrary argv through the skill host: only the fixed commands in
  `skill.json` are invocable.
- Keep `--project .` and screenshot output inside the workspace.
- Do not download or install `moui` automatically, and do not run remote/SSH
  commands.
