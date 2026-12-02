# Plan: Agent module convergence and moui_cli package split
- **Status**: active
- **Goal**: one `moui_agent` module; split `moui_cli` into common, command
  packages, and thin dispatch; move retired Studio form logic to `design`.
- **Non-goals**: no new release module; no Studio dependency; no command
  behavior change; no persistent design IR.
`moui_agent/`: root protocol/host, `mcp/`, `stdio/`. `moui_cli/`: root common,
`cli/` dispatch, `scaffold_plan/`, `project/`, `build/`, `run/`, `agent/`,
`capture/`, `design/`. Dependencies flow dispatch/features -> common ->
scaffold_plan/design; the last two stay pure and support wasm-gc.
## Delivery
- [x] Move `moui_agent_mcp` router/stdio into `moui_agent`; delete the module.
- [x] Split command code into project/build/run/agent/capture; `cli/` dispatch.
- [x] Move form model/parser/renderer/span patch to `moui_cli/design`.
- [x] Update catalogs, profiles, docs, and consumers; no command changes.
## Acceptance

- `moon test moui_agent{,/mcp,/stdio}` native/wasm-gc and
  `moon test examples/agent_counter --target native` pass.
- `moon build moui_cli/cmd/moui --target native` and all CLI package tests pass.
- `moui agent capabilities/inspect/describe/screenshot` output is unchanged.
- Release, portfolio, API, maintenance, and doc/reference guards pass.

## Decisions

- 2026-12-02: delete `moui_agent_mcp` without a compatibility shim.
- 2026-12-02: keep `moui_cli` one module; split packages internally.
- 2026-12-02: put retired Studio form logic in `moui_cli/design`.
