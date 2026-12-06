# 桌面系统服务能力（P0）
P0 只建立显式能力面、稳定身份和可复现探针，不实现原生桌面后端；证据为 L1/L2，不代表 L3 真机或打包验证。

## 状态与探针

`DesktopCapabilityStatus` 取 `available` / `degraded` / `unsupported` / `planned`，非 `available` 必须带原因。`PlatformServices::desktop_capabilities()` 返回 `DesktopCapabilityMatrix`；`DesktopCapabilityDiagnostics` 在不改冻结 `HostCapabilitySummary` 的前提下附加矩阵和可选身份。
`checks/desktop-capabilities.json` 为每个能力 × 平台记录状态、阶段和证据/限制。`node scripts/desktop-capabilities-check.mjs` 校验 schema、固定集合、重复/缺失行和非空说明，坏矩阵直接失败；只验证元数据，不产生 L3 证据。

## 能力矩阵

| 能力 | macOS | Windows | Linux | 目标阶段 |
|---|---|---|---|---|
| `tray` | planned | planned | planned | P1 |
| `notifications` | degraded | planned | planned | P1 |
| `global_shortcuts` | planned | planned | planned | P1 |
| `autostart` | planned | planned | planned | P1 |
| `file_associations` | planned | planned | planned | P2 |
| `protocol_handler` | planned | planned | planned | P2 |
| `share` | planned | planned | planned | P2 |
| `print` | planned | planned | planned | P2 |
| `window_state` | planned | planned | planned | P2 |
| `system_info` | planned | planned | planned | P3 |
| `window_management` | planned | planned | planned | P3 |

macOS `notifications` 仅降级：已有 `UNUserNotificationCenter` 的 `PlatformChannel` 发送/取消，但异步授权、完成回执和能力诊断未闭合。Windows/Linux 尚未接 `PlatformChannel`；`window_management` 只有 app-facing `WindowControlSource` 意图契约，没有桌面后端。

## AppIdentity

`AppIdentity` 平台中立：必填 `logical_id`，可选 macOS bundle id、Windows AUMID 和 Linux desktop-file id；`stable_id(platform)` 缺省回退逻辑 id。后续由 macOS/Windows/Linux 打包层提供平台 id，组合根经 `app_environment(identity=...)` 注入，再由适配器进入 `PlatformServices::identity()` 供 P1/P2 使用。

## 阶段

P1 通知、托盘、全局快捷键、自启动；P2 文件关联、协议、单实例、分享、打印、窗口状态；P3 系统查询与窗口管理；P4 Wayland/打包加固。

公共 API 为增量新增：`DesktopCapabilityKind`、`DesktopCapabilityStatus`、`DesktopCapability`、`DesktopCapabilityMatrix`、`AppIdentity`、`DesktopHostPlatform`、`DesktopCapabilityDiagnostics`，以及 `PlatformServices` 的 `desktop_capabilities` / `identity` 访问器和同名可选构造参数。
