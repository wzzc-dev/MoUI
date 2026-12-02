# Plan: Agent CLI 与 `moui-dev` Skill Pack

- **Status**: active
- **Goal**: 外部 Agent 宿主只通过 `moui` CLI 与随版本发布的 `moui-dev` Skill pack
  就能检查、验证、截图和初始化 MoUI 项目。源码是唯一权威；inspect 报告是
  一次性派生数据，不持久化 IR。
- **Non-goals**: 不新增 Toolkit 页面、第二套工具注册表、MoUI 专用 RPC 或数据库表；
  MoNexus Core 不 import `moui`；不做远程/SSH 编排、自动下载/安装 `moui`、
  多项目工作区选择；不引入嵌入式编辑器/可视化 UI；不把 screenshot/init
  伪装成只读 Skill 命令；不改现有 `moui inspect` 的 DevTools 文档语义。

## Context

MoNexus 侧要求 Agent 只使用既有 `skill.import/allow/enable/list/doctor` 与
`skill.invoke`，MoUI 侧因此只需要一个稳定 CLI 契约和一个可校验的 skill bundle。
现状底座已经足够：

- `moui_cli` 已有 `new/doctor/test/build/run/dev/inspect/screenshot` 与 `--json`；
  `moui screenshot` 已能用临时包 + 离屏 Skia/Sun 渲染一帧 PNG。
- `AppRuntime::inspector_snapshot()`（`moui/runtime/runtime.mbt:426`）返回
  `InspectorSnapshot`，包含 `runtime/view_tree/layout/render/semantics`，且
  `ToJson` 已可用；`AppRuntime::diagnostics_sink()` + `DiagnosticSink::snapshot()`
  可导出有界诊断事件。
- 现有 `moui_agent`/`moui_agent_mcp` 只覆盖运行中会话的
  `read_semantics`/`perform_action`；CLI inspect 是同一语义快照的离线一次性版本，
  不是第二套 action 协议。
- `skills/` 只有 `SKILL.md` + `agents/openai.yaml`，没有 manifest、bundle 或
  完整性校验机制。

## Frozen v1 interfaces

### Envelope

所有 `moui agent ... --json` 在 stdout 输出一个对象；失败时 stderr 输出一个对象。
字段沿用现有 CLI 的 camelCase 约定：

```json
{
  "schemaVersion": 1,
  "ok": true,
  "tool": "agent.inspect",
  "toolVersion": "0.10.6",
  "project": { "root": "...", "module": "...", "app": "app" },
  "report": {},
  "diagnostics": [],
  "error": { "code": "invalid_arguments", "message": "...", "hint": "..." }
}
```

`validate` 用 `checks[]` 代替 `report`；`screenshot` 用 `artifact{}`；`init` 用
`files[]`。成功 exit 0；参数/项目错误 exit 2；执行失败 exit 1。

### Error codes

| code | exit | 场景 |
|---|---|---|
| `invalid_arguments` | 2 | 未知选项、重复 `--project`、缺 `--here` |
| `project_not_found` | 2 | 项目目录不存在 |
| `project_exists` | 2 | `init` 目录非空或已有 `moon.mod` |
| `moon_mod_missing` | 2 | 找不到/读不到 `moon.mod` 或模块名 |
| `app_package_missing` | 2 | 找不到 app 包 |
| `program_missing` | 2 | app 没有 `pub fn program()` |
| `renderer_dependency_missing` | 2 | 模块未依赖所选 renderer |
| `toolchain_missing` | 1 | `moon` 不可执行 |
| `build_failed` | 1 | `moon check` 失败 |
| `test_failed` | 1 | 项目测试失败 |
| `inspect_failed` | 1 | 离屏 inspect probe 失败 |
| `screenshot_failed` | 1 | 截图失败 |
| `internal_error` | 1 | 读/写/解析等内部错误 |

### `moui agent inspect`

```sh
moui agent inspect --project . --json
```

- 复用 `screenshot_resolve_target`、`screenshot_app_exposes_program`、
  `screenshot_has_dependency`、`screenshot_write_package` 与 C 写文件 stub。
- 生成的 `moui_screenshot_tmp` 支持 `--mode inspect`：渲染一帧后把
  `frame_result.diagnostics` 推入 runtime sink，然后写
  `inspect.json = { report: inspector_snapshot().to_json(), diagnostics: [...] }`。
- CLI 包装成 agent envelope 后删除临时包/临时目录（`--keep-temp` 保留包）。
  不写项目源文件，不持久化 IR。

### `moui agent validate`

```sh
moui agent validate --project . --json
```

只读聚合（`moon check`/`moon test` 只产生编译输出目录）：

- `doctor/<id>`：复用 `run_doctor` 的 toolchain、project entrypoint、evidence 检查。
- `build`：module root 上运行 `moon check --target native`。
- `test`：有 app 包时 `moon test <app> --target native`，否则 module root 全包测试。
- `verify`：读取 doctor 已发现的 `artifacts/<platform>/<app>/verify-manifest.json`；
  无证据为 `skipped`，不触发设备 probe、不需要 display。

`checks[]` 状态为 `pass|warn|fail|skipped`；`ok = 无 required fail`。

### `moui agent screenshot` / `moui agent init`

- `screenshot`：`moui screenshot` 的薄适配器；`--project` 转为位置参数，成功时把
  现有 JSON 包成 `artifact{path,width,height,renderer,scheme}`。`--out` 由调用方
  显式给出，MoUI 不硬编码任何宿主目录。
- `init --here`：只允许空目录（`.git`/`.DS_Store` 除外）；在兄弟 staging 目录跑
  现有 `generate_project` 事务，再把生成文件复制到当前目录，失败清理已复制文件。
  这是写操作，必须走宿主普通审批。

### `moui-dev` Skill pack

源文件：

- `skills/moui-dev/SKILL.md`
- `skills/moui-dev/agents/openai.yaml`
- `skills/moui-dev/skill.json`
- `skills/moui-dev/README.md`

只读固定 argv：

| name | argv |
|---|---|
| `moui.version` | `moui --version --json` |
| `moui.inspect` | `moui agent inspect --project . --json` |
| `moui.doctor` | `moui doctor --json` |
| `moui.validate` | `moui agent validate --project . --json` |

`screenshot` 与 `init` 只出现在 `writes[]`，不进入只读 `skill.invoke` 条目。
`scripts/package-agent-skill.mjs` 从 `moui_cli/moon.mod` 取版本，生成逐文件
`SHA256SUMS` 与 `provenance.json`（sourceCommit/releaseTag/files）；V1 不引入密钥，
消费方逐文件校验并在不匹配时 fail closed。`--check` 用于发布前复核。

## Reuse map

- `moui_cli/cli.mbt`：`run_cli` 分发、`CliOutcome`、`json_requested`、
  `option_parts`/`option_value`。
- `moui_cli/screenshot.mbt`：项目解析、临时包、离屏渲染、C 写文件 stub；本轮把
  `main.mbt` 模板扩展为 `--mode shot|inspect`。
- `moui_cli/doctor.mbt`：`run_doctor`/`DoctorReport`/`DoctorCheck`/`EvidenceStatus`。
- `moui_cli/test.mbt`：默认 app 包约定；`moui_cli/verify.mbt`：证据 manifest 位置。
- `moui_cli/scaffold_plan` + `generate.mbt` + `project_validation.mbt`：初始化事务。
- `moui/runtime/runtime.mbt:426`、`moui/runtime/diagnostics_sink.mbt`、
  `moui/core/diagnostics/diagnostic_event.mbt`：报告与诊断来源。
- `skills/moui-app-development/agents/openai.yaml`：skill descriptor 格式参考。

## Delivery

| Phase | Content | Gate | Status |
|---|---|---|---|
| P0 | `moui_cli/agent.mbt` 契约、错误码、`run_agent_command` 与 root usage | `moon test moui_cli --target native` | landed |
| P1 | `agent inspect` + `screenshot` probe `--mode inspect` + diagnostics | inspect on `examples/counter` | landed |
| P2 | `agent validate`（doctor/build/test/evidence） | validate checks on `examples/counter` | landed |
| P3 | `agent screenshot` / `init --here` 适配器 | screenshot/init smoke | landed |
| P4 | `skills/moui-dev` + `scripts/package-agent-skill.mjs` + docs | `--check` + guidance/doc-budget | landed |
| P5 | 发布产物挂载与宿主端联调 | 外部宿主 smoke | pending |

## Acceptance

- [x] `moui agent` 四个子命令可发现，`--help` 与 `--json` envelope 稳定。
- [x] `inspect` 在 `examples/counter` 返回 `report` 五段与 `diagnostics`，且不修改源码。
- [x] `validate` 返回 `doctor/*`、`build`、`test`、`verify` checks；缺失证据为 `skipped`。
- [x] `screenshot` 写出 PNG 并返回 `artifact.path`；`init --here` 在空目录生成可编译项目。
- [x] 缺项目、非空目录、缺 `--here` 返回稳定错误码。
- [x] Skill pack 生成 `SHA256SUMS` + `provenance.json`，`--check` 通过。
- [x] 不新增 MoonBit 模块、不修改 `checks/release-modules.json`、不改 MCP 默认工具集。
- [ ] 在外部 Agent 宿主完成 import → allow → enable → invoke 联调。

## Decision log

| Date | Decision |
|---|---|
| 2026-12-02 | 从 MoNexus 接入计划抽取 MoUI 侧，单独成文；宿主页面/RPC 工作不进入本仓。 |
| 2026-12-02 | 只复用 `moui_cli`、`InspectorSnapshot`、`DiagnosticSink` 与现有离屏渲染；不新增模块或 IR。 |
| 2026-12-02 | Agent envelope 沿用现有 CLI camelCase 字段，错误码集中冻结。 |
| 2026-12-02 | Skill pack V1 用 SHA256SUMS + provenance 做完整性，不引入签名密钥。 |
| 2026-12-02 | screenshot/init 是写操作，固定 argv 只覆盖只读命令。 |

## Progress

| Date | Note |
|---|---|
| 2026-12-02 | Plan extracted; P0–P4 landed with CLI, probe, skill pack, and docs. |
| 2026-12-02 | `moui agent inspect` verified on `examples/counter`: view_nodes=12, layout_nodes=12, commands=11, semantics_nodes=6. |
| 2026-12-02 | `moui agent init --here` verified in an empty directory; generated project files copied from staging. |
| 2026-12-02 | `moui agent validate` verifies `examples/counter` with exit 0: 11 checks, `verify` skipped, doctor/build/test pass. |
| 2026-12-02 | Doctor Skia probe now accepts `build.mbtx` (legacy `build.js` still allowed); validate timeouts report a failed check instead of `toolchain_missing` (a generated project hit the 600s test budget on its first Skia build). |
