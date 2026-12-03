<div align="center">
  <img src="resource/branding/moonbud-mascot.svg" width="100" alt="MoUI Logo" />
  <h1>MoUI</h1>
  <p>多平台 MoonBit 声明式 GUI 框架 — 使用共享的平台无关应用逻辑构建声明式 UI 应用</p>
  <p>
    简体中文 | <a href="./README.md">English</a>
  </p>
  <p>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-blue.svg" alt="license: Apache-2.0" /></a>
    <a href="https://github.com/wzzc-dev/MoUI"><img src="https://img.shields.io/github/stars/wzzc-dev/MoUI?style=social" alt="GitHub Stars" /></a>
  </p>
  <p>
    <a href="https://gitcode.com/wzzc/MoUI/star/new_badge.svg"><img src="https://gitcode.com/wzzc/MoUI/star/new_badge.svg" alt="G-Star Selected by AtomGit" height="32" /></a>
  </p>
  <p>
    <a href="#快速开始">快速开始</a> ·
    <a href="#agent-cli-与-moui-dev-skill-pack">Agent CLI</a> ·
    <a href="#当前版本-0107">0.10.7 发布</a> ·
    <a href="#平台支持">平台</a> ·
    <a href="#示例">示例</a> ·
    <a href="#文档">文档</a> ·
    <a href="#贡献">贡献</a>
  </p>
</div>

---

MoUI 是一个多平台 MoonBit GUI 框架，用于构建声明式 UI 应用，共享平台无关的应用逻辑。原生宿主核心拥有窗口、事件、服务和生命周期，再通过平台渲染器提供方包（renderer provider packages）接入具体的渲染器。

产品主线为原生 Skia 光栅化 + Web `wasm-gc + window/web + 浏览器 WebGPU host imports` 路径。原生 WGPU 仍是实验性诊断路线，等待 MoonBit WGPU 生态进一步成熟。

**当前版本：[0.10.7](docs/releases/0.10.7.md)** — `0.10.x` 线上的同步补丁。它带来 `moui agent` CLI 与 `moui-dev` skill pack，修复脚手架依赖版本钉，并以 `moui_agent/mcp` 取代 `wzzc-dev/moui_agent_mcp`。迁移说明见[当前版本](#当前版本-0107)。

## MoUI 能给你什么

- **一套应用，共享逻辑。** 同一份 `Model` / `Msg` / `update` / `view` 可构建到桌面、移动与 Web 宿主；平台入口保持轻薄。
- **类型化 TEA 表面。** `Program`、类型化消息、`Effect` 与 `Subscription` 让行为显式；没有隐藏的组件状态。
- **agent 可读取、可驱动的运行时。** committed semantics 暴露稳定身份与类型化动作，`moui agent` 无需屏幕坐标或第二套 IR 即可 inspect、validate 与重放用户路径。

```text
View[Msg] -> ElementTree -> LayoutTree -> RenderTree -> DrawCommand -> renderer
```

## 选择你的路径

| 目标 | 从这里开始 |
|---|---|
| 构建新应用 | [快速开始](#快速开始) |
| 升级现有项目 | [当前版本 0.10.7](#当前版本-0107) |
| 接入 agent host | [Agent CLI 与 skill pack](#agent-cli-与-moui-dev-skill-pack) |
| 参与 MoUI 本身开发 | [框架贡献者](#框架贡献者) |

## 快速开始

### 安装 CLI

需要 MoonBit 工具链。安装独立 CLI，然后校验版本与本机宿主工具链：

```sh
moon install wzzc-dev/moui_cli/cmd/moui
moui --version --json
moui doctor
```

`moui --version --json` 应报告 `0.10.7`。`moui doctor` 检查所选平台的工具链。在 Windows 上，`moui build|run|package windows` 会自动配置 MSVC；只有直接执行 `moon run ... --target native` 前，才需要先运行 `scripts/windows/msvc_env.ps1`。

### 创建并运行应用

```sh
moui new my_app
cd my_app
moon update
moui run macos .       # 或：moui run windows . / moui run linux . / moui run web .
```

`moui new` 会写入共享应用逻辑以及 Web 与当前桌面端入口。生成的 `moon.mod` 将 `moui`、`moui_web_renderer` 与 `moui_skia_renderer` 钉在当前发布线；脚手架与 `moui agent init --here` 共用。

使用 `--template hello` 可获得更小的骨架。移动端目标需要显式开启：

```sh
moui new my_app --platform android --bundle-id dev.example.myapp
```

### 开发与打包

```sh
moui dev .             # 重新构建/重启；Web 服务在 http://127.0.0.1:3000/
moui test              # 运行项目测试
moui package macos .   # dist/macos/<Name>.app；windows/linux/web 同样支持
```

移动端项目使用 `moui build <platform>` 与 `moui verify`；平台安装、签名与打包细节见[快速上手](docs/getting-started.md)与 [MoUI CLI 指南](moui_cli/README.md)。

| 生成路径 | 作用 |
|---|---|
| `app/` | 共享 TEA model、update 与 view |
| `web_wasm/` | 轻量浏览器入口 |
| `macos_skia/`、`windows_skia/`、`linux_skia/` | 轻量原生入口 |

## Agent CLI 与 `moui-dev` skill pack

`moui agent` 是面向外部 agent host 的稳定、固定 argv JSON 界面。host 通过 CLI 集成；它不 import MoUI 包、不自造项目 IR，也不传任意 shell 参数。

### CLI 命令

| 命令 | 用途 |
|---|---|
| `moui agent capabilities --json` | 读取命令、特性、schema 与错误码目录 |
| `moui agent inspect --project . --json` | 离屏渲染一帧，返回 runtime、view、layout、render 与 semantics |
| `moui agent describe --project . --json` | 精简 semantics 目录，含可 drive 的目标 |
| `moui agent validate --project . --json` | 合并 doctor、build、test 与既有证据检查为一份报告 |
| `moui agent test --project . --json` | 运行项目测试并返回结构化失败 |
| `moui agent drive --project . --script <path> --json` | 重放语义动作并断言（写操作） |
| `moui agent screenshot --project . --out <path> --json` | 渲染 PNG，可选 baseline diff（写操作） |
| `moui agent init --here --json` | 在当前空目录创建项目（写操作） |

空目录中的最小 host 流程：

```sh
moui agent init --here --json
moui agent inspect --project . --json
moui agent validate --project . --json
```

`inspect`、`describe`、`validate` 与 `test` 是只读操作。`init`、`screenshot` 与 `drive` 会写文件，应经过 host 正常的审批路径。

### Skill pack

`moui-dev` skill pack 只声明固定 argv 命令，版本范围为 `>=0.10.7 <0.11.0`。通过 host 现有的 import → allow → enable 流程导入；启用前校验 `SHA256SUMS`，再调用固定命令，例如 `skill.invoke("moui.validate")`。缺少二进制、版本越界、哈希不匹配或 allowlist 缺失都必须 fail closed。
包布局见 [skills/moui-dev](skills/moui-dev/README.md)，完整性校验使用 `node scripts/package-agent-skill.mjs --version 0.10.7 --check`。

### 应用内 MCP router

对于自带 MCP endpoint 的应用，`wzzc-dev/moui_agent/mcp` 默认暴露 `read_semantics` 与 `perform_action`。诊断能力是显式 opt-in profile。`wzzc-dev/moui_agent/stdio` 提供原生 NDJSON transport；router 核心与 transport 解耦，并可用于 wasm-gc。committed semantics 与寻址模型见 [Agent semantics](docs/agent-semantics.md)。

## 当前版本 0.10.7

`0.10.7` 是同步 `0.10.x` 线上的补丁：

- 全部 25 个公开模块同步到 `0.10.7`。
- `moui new` 与 `moui agent init --here` 将三个脚手架依赖钉在当前发布线，而非 `0.4.0`；发布期 validator 与 Linux/macOS/Windows 生成项目 smoke 守护这些版本钉。
- `moui agent` CLI 与 `moui-dev` skill pack 随本版本落地；同一发布线修复 Windows 子工具经 `PATH` 的解析。
- `wzzc-dev/moui_agent_mcp` 合并进 `wzzc-dev/moui_agent`，不保留 shim。

### 从 0.10.6 升级

重新生成发布前创建的项目，或更新它的三个 MoUI 依赖。被移除的 agent 模块按下表替换：

```text
moon.mod:  "wzzc-dev/moui_agent_mcp@0.10.6"  ->  "wzzc-dev/moui_agent@0.10.7"
moon.pkg:  "wzzc-dev/moui_agent_mcp"         ->  "wzzc-dev/moui_agent/mcp"
moon.pkg:  "wzzc-dev/moui_agent_mcp/stdio"   ->  "wzzc-dev/moui_agent/stdio"
```

router API 与 `serve` / `serve_with_diagnostics` 入口保持不变。详见 [0.10.7 发布说明](docs/releases/0.10.7.md)、[迁移章节](docs/agent-semantics.md)与[兼容策略](docs/compatibility-policy.md)。

## 平台支持

| 平台 | 产品形态 | 路线 |
|---|---|---|
| macOS | **committed** | 原生 Skia 光栅化主线 |
| Web | **committed** | `wasm-gc` + 浏览器 WebGPU host imports（Canvas2D 回退） |
| Windows | **committed** | 原生 Skia 光栅化主线 |
| Linux | **committed** | 原生 Skia 光栅化主线（Wayland） |
| Android | **committed** | window-hosted Skia（匹配模拟器） |
| iOS | **committed** | window-hosted Skia（匹配模拟器） |
| HarmonyOS | **committed** | window-hosted Skia（匹配真机） |
| 微信小程序 | **experimental** | Skyline Canvas 2D；无产品承诺 |

原生 WGPU、Sun 与终端输出路线属于诊断/实验表面，不是产品默认。Tier、L0–L3 证据与 `product_class` 是相互独立的维度；权威定义与证据见[平台就绪声明](docs/platform-readiness-declaration.md)与[平台说明](docs/platform-notes.md)。

## 示例

<div align="center">
  <img src="resource/screenshots/gallery-light.png" width="48%" alt="Gallery — Desktop preset，亮色"/>
  <img src="resource/screenshots/showcase.png" width="48%" alt="Showcase"/>
  <br/><br/>
  <img src="resource/screenshots/mo_workbench.png" width="48%" alt="Mo Workbench"/>
  <img src="resource/screenshots/ios-componentgallery.png" width="25%" alt="iOS Component Gallery"/>
</div>

Gallery 由 `examples/gallery` 以 stock 控件离屏渲染。重新生成使用 `node scripts/generate-gallery-screenshots.mjs`（加 `--website` 同时刷新首页 WebP 副本）。

- **Showcase** 是横跨桌面、移动与 Web 的首要扫描与交互示例。源码位于 `examples/showcase/app`，平台入口保持轻薄。

```sh
# Web (wasm-gc)
moon build examples/showcase/web_wasm --target wasm-gc

# macOS Skia
moon run examples/showcase/macos_skia --target native

# Windows Skia（先在 PowerShell 中运行 msvc_env.ps1）
.\scripts\windows\msvc_env.ps1
moon run examples/showcase/windows_skia --target native

# Linux Skia
moon run examples/showcase/linux_skia --target native
```

- **Mo Workbench** 是原生 Skia 优先的桌面 agent 内部产品；`macos_skia` 是已接通的入口。见 [Mo Workbench](docs/mo-workbench.md)。
- **Excel Viewer** 使用数据表组件渲染 MoonBit Excel 工作簿。

全部示例命令、包形态与平台覆盖见[示例](docs/examples.md)与[Showcases](docs/showcases.md)。

**使用 MoUI 构建：** [MoMark](https://github.com/wzzc-dev/MoMark)，类 Typora 的所见即所得 Markdown 编辑器；以及 [MoUI Studio](https://github.com/wzzc-dev/moui_studio)，外部可视化工具仓库。两者都是外部仓库，不是 submodule 或 workspace 成员。

## 架构速览

- `moui/core`、`moui/views` 与 `moui/runtime` 拥有平台无关契约、公共构造器、render tree、事件分发与 TEA 生命周期。
- `moui/backend` 归一化宿主事件；应用在组合根选择具体渲染器提供方，如 `moui_skia_renderer` 或 `moui_web_renderer`。
- `moui_cli` 与 `moui_agent` 提供独立 CLI、agent JSON 界面、MCP router 与 NDJSON transport；`moui_theme` 等附加包保持模块化。
- `examples/*/app` 保存共享应用逻辑，平台子包与 `website/` 是轻薄入口与演示表面。

包分层图见[架构地图](docs/architecture-map.md)，完整叙述见[架构](docs/architecture.md)。

## 框架贡献者

仅在修改 MoUI 本身或运行完整 monorepo 示例时使用此路径：

```sh
git clone --recurse-submodules https://github.com/wzzc-dev/MoUI.git
cd MoUI
sh scripts/ci-moon-update.sh
sh scripts/check.sh --profile pr
moon test examples/showcase/app --target native
```

国内镜像：`git clone https://gitcode.com/wzzc/MoUI.git`。
环境搭建细节、可选 submodule、`window/` 工作流与完整门禁目录见[开发](docs/development.md)与[测试](docs/testing.md)。包边界与 PR 要求见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 文档

完整目录见 [docs/INDEX.md](docs/INDEX.md)。

**从这里开始**

- [快速上手](docs/getting-started.md)
- [MoUI CLI](moui_cli/README.md)
- [应用模板](docs/app-templates.md)
- [Agent semantics](docs/agent-semantics.md)
- [`moui-dev` skill pack](skills/moui-dev/README.md)

**平台与发布**

- [平台就绪声明](docs/platform-readiness-declaration.md)
- [兼容策略](docs/compatibility-policy.md)
- [0.10.7 发布说明](docs/releases/0.10.7.md)
- [测试](docs/testing.md)

**框架内部**

- [架构地图](docs/architecture-map.md)
- [API surface](docs/api-surface.md)
- [View catalog](docs/view-catalog.md)

## 贡献

MoUI 由单一维护者借助 AI 协助维护，对外部贡献持开放态度。Pull Request 是变更的主要入口。

- [贡献指南](CONTRIBUTING.md) — 环境搭建、包边界、PR 要求、DCO
- [治理](GOVERNANCE.md) — 决策机制、RFC 流程、维护者角色、项目交接
- [安全策略](SECURITY.md) — 漏洞上报与支持范围
- [行为准则](CODE_OF_CONDUCT.md)

## 许可证

Apache-2.0。详见 [LICENSE](LICENSE)。

第三方依赖与归属说明汇总于 [THIRD_PARTY.md](THIRD_PARTY.md)。
