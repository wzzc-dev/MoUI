# Plan: Agent CLI 与 `moui-dev` Skill Pack

- **Status**: active
- **Last reviewed**: 2026-12-02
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
  `moui screenshot` 已能用临时包 + 离屏 Skia（以及外部 Sun lab provider）渲染一帧 PNG。
- `AppRuntime::inspector_snapshot()`（`moui/runtime/runtime.mbt:426`）返回
  `InspectorSnapshot`，包含 `runtime/view_tree/layout/render/semantics`，且
  `ToJson` 已可用；`AppRuntime::diagnostics_sink()` + `DiagnosticSink::snapshot()`
  可导出有界诊断事件。
- 现有 `moui_agent`（含 `mcp`/`stdio` 包）只覆盖运行中会话的
  `read_semantics`/`perform_action`；CLI inspect 是同一语义快照的离线一次性版本，
  不是第二套 action 协议。
- `skills/` 只有 `SKILL.md` + `agents/openai.yaml`，没有 manifest、bundle 或
  完整性校验机制。

## Frozen v1 interfaces

所有 `moui agent ... --json` 成功在 stdout、失败在 stderr 输出一个对象：
`{schemaVersion,ok,tool,toolVersion,project,report|checks|artifact|files|nodes,
diagnostics,error{code,message,hint,docs}}`。`validate` 用 `checks[]`，
`screenshot` 用 `artifact{}` 与可选 `diff{}`，`init` 用 `files[]`。成功 exit 0；
参数/项目错误 exit 2；执行失败 exit 1。

Error codes（exit 2）：`invalid_arguments`/`project_not_found`/`project_exists`/
`moon_mod_missing`/`app_package_missing`/`program_missing`/
`renderer_dependency_missing`；exit 1：`toolchain_missing`/`build_failed`/
`test_failed`/`inspect_failed`/`screenshot_failed`/`baseline_mismatch`/
`drive_failed`/`internal_error`。

### Commands

- `inspect --project . --json`：复用 screenshot_* 目标解析/包写入与 C stub，生成包
  以 `--mode inspect` 渲染一帧后写 `inspect.json`；CLI 包装 envelope 后清理临时包
  （`--keep-temp` 保留），不写源码、不持久化 IR。
- `describe --project . --json`：只复用 `inspect --only semantics` 快照，投影
  `nodes[]`/`targets[]`（优先 `semanticId`，其次唯一 `label`，最后 `nodeId`）；
  `--limit` 限流。
- `validate --project . --json`：`doctor/*` 复用 `run_doctor`；`build` 跑
  `moon check`；`test` 跑 app 或全模块测试；`verify` 只读现有
  `verify-manifest.json`，无证据为 `skipped`。`checks[]` 为
  `pass|warn|fail|skipped`，`ok = 无 required fail`。
- `screenshot`：`artifact{path,width,height,renderer,scheme}`；`--baseline PATH`
  解码双方 PNG、逐像素比较并写 `<out>.diff.png`，超过 `--max-diff-pixels` 返回
  `baseline_mismatch`（exit 1）和
  `diff{changedPixels,totalPixels,changedRatio,diffPath}`。
- `init --here`：仅空目录（`.git`/`.DS_Store` 除外），staging 生成并在失败时清理。
  screenshot/init 都是写操作，走宿主普通审批。

### `moui-dev` Skill pack

源文件为 `SKILL.md`、`agents/openai.yaml`、`skill.json`、`README.md`；只读固定 argv：
`moui.version`、`moui.capabilities`、`moui.inspect`、`moui.describe`、`moui.doctor`、
`moui.validate`、`moui.test` 分别对应
`moui --version --json`、`moui agent capabilities --json`、
`moui agent inspect --project . --json`、`moui agent describe --project . --json`、
`moui doctor --json`、`moui agent validate --project . --json`、
`moui agent test --project . --json`。`drive`/`screenshot`/`init` 只在 `writes[]`。

`scripts/package-agent-skill.mjs` 从 `moui_cli/moon.mod` 取版本，生成
`SHA256SUMS`、`provenance.json` 与由 `skill.json` 派生的
`reference/catalog.{md,json}`；catalog 纳入逐文件哈希，manifest 仍是唯一注册源。
V1 不引入密钥，消费方逐文件校验并在不匹配时 fail closed；`--check` 用于发布前复核。

### Agent 能力增补

- `capabilities` 输出 commands/features/errorCodes；`error.docs[]` 映射稳定错误码。
- `inspect --only/--compact/--node` 裁剪 section/node 数组/语义子树。
- `describe` 生成 `nodes[]`/`targets[]`，`--limit` 限流；不新增树。
- `validate --checks` 选子集；不选 `doctor` 时不跑 doctor。
- `test --json` 返回 `summary{total,passed,failed}` 与
  `failures[]{package,file,line,name,detail}`；`--filter` 只收窄报告。
- `drive --script` 步骤为 `action|wait|assert|screenshot`，target 用
  `semanticId|nodeId|label`；脚本校验后嵌入探针包，动作走
  `perform_semantics_action`，断言读 `SemanticsSnapshot`，截图由 CLI 编码 PNG；
  失败返回 `drive_failed`（exit 1）并保留已完成步骤。不新增模块/IR/action 协议。
- `screenshot --baseline` 用内置 PNG 解码器（RGBA8、标准滤镜）比较两帧；差异图
  是派生 artifact。
- skill pack 增加生成的 `reference/catalog.{md,json}`，纳入
  `SHA256SUMS`/`provenance.json`。

## Reuse map

- `moui_cli/{cli,screenshot,doctor,test,verify,generate}.mbt` + `scaffold_plan`：
  分发、临时包/离屏渲染/C stub、doctor、app 测试约定、证据位置、初始化事务。
- `moui/runtime/{runtime,diagnostics_sink,semantics_snapshot}.mbt` 的
  `read_semantics`/`perform_semantics_action`/`SemanticsSnapshot` 与
  `moui/core/diagnostics/diagnostic_event.mbt`：报告、动作派发与诊断来源。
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
| P6 | `capabilities` / `test` / inspect 过滤 / `validate --checks` / `error.docs[]` | `moon test moui_cli` + 四命令 smoke | landed |
| P7 | `agent drive` MVP（语义动作脚本 + 断言 + 截图） | `examples/counter` drive smoke | landed |
| P8 | `agent describe`（语义节点目录 + drive targets） | `examples/agent_counter` describe smoke | landed |
| P9 | screenshot baseline diff（PNG 解码/像素比较/差异图） | 同/异帧与尺寸变化 smoke | landed |
| P10 | 生成式 skill `reference/catalog` + 完整性校验 | `--check` + catalog freshness | landed |

## Acceptance

- [x] `moui agent` 八个子命令可发现，`--help` 与 `--json` envelope 稳定。
- [x] `capabilities` 返回 8 个 commands、`drive=true` 与 15 个稳定错误码；失败 envelope 带 `error.docs[]`。
- [x] `inspect` 在 `examples/counter` 返回 `report` 五段与 `diagnostics`，且不修改源码；过滤/子树模式可用。
- [x] `validate` 返回 `doctor/*`、`build`、`test`、`verify` checks；缺失证据为 `skipped`，`--checks` 可选子集。
- [x] `test --json` 返回结构化失败；坏测试 fixture 报 `test_failed`（exit 1）与 file/line/name/detail。
- [x] `drive` 在 `examples/counter` 通过 label 激活 `+`，断言 `Count: 1` 并写出 PNG；断言失败返回 `drive_failed` 与已完成步骤。
- [x] `screenshot` 写出 PNG 并返回 `artifact.path`；`init --here` 在空目录生成可编译项目。
- [x] `describe` 在 `examples/agent_counter` 返回 6 个节点与 3 个 `semanticId` targets。
- [x] `screenshot --baseline` 同帧 exit 0；异帧/尺寸变化 exit 1、`baseline_mismatch`、差异图或 null。
- [x] skill pack 生成 `reference/catalog.{md,json}`，`--check` 校验 manifest 派生内容。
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
| 2026-12-02 | 增补 capabilities/test/inspect 过滤/validate 子集，均为同一 envelope，不引入新模块。 |
| 2026-12-02 | drive 复用 `perform_semantics_action` 与 `SemanticsSnapshot`；脚本经 CLI 校验后嵌入生成的探针包，探针与宿主共享同一 action 协议。 |
| 2026-12-02 | describe 复用 inspect 语义快照；screenshot baseline 在 CLI 内解码 PNG 并比较，错误码 `baseline_mismatch`。 |
| 2026-12-02 | skill catalog 是 `skill.json` 的生成视图，不新增命令注册源；纳入 pack 完整性校验。 |

## Progress

| Date | Note |
|---|---|
| 2026-12-02 | Plan extracted; P0–P4 landed with CLI, probe, skill pack, and docs. |
| 2026-12-02 | `moui agent inspect` verified on `examples/counter`: view_nodes=12, layout_nodes=12, commands=11, semantics_nodes=6. |
| 2026-12-02 | `moui agent init --here` verified in an empty directory; generated project files copied from staging. |
| 2026-12-02 | `moui agent validate` verifies `examples/counter` with exit 0: 11 checks, `verify` skipped, doctor/build/test pass. |
| 2026-12-02 | Doctor Skia probe now accepts `build.mbtx` (legacy `build.js` still allowed); validate timeouts report a failed check instead of `toolchain_missing` (a generated project hit the 600s test budget on its first Skia build). |
| 2026-12-02 | P6 landed: `capabilities`, `test --json`, inspect filters, `validate --checks`, `error.docs[]`; 251 CLI tests pass. |
| 2026-12-02 | P7 landed: drive smoke on `examples/counter` activated `+` by label and by nodeId, asserted `Count: 1`, present/absent, wrote `after-increment.png` (2160x1440); failing assertion returned `drive_failed` with completed steps. |
| 2026-12-02 | P8–P10 landed: describe smoke on `examples/agent_counter` returned 3 `semanticId` targets; baseline same-frame exit 0, dark/size mismatch exit 1 with `diff`; skill pack 6 files incl. generated catalog. |
