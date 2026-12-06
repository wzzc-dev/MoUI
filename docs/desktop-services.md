# 桌面系统服务能力（P1a 通知）
P0 建立显式能力面、稳定身份和可复现探针；P1a 只落地通知。证据仍为 L1/L2，`degraded` 表示原生路径已接线但缺少匹配真机 L3，不代表完整可用。

## 状态与探针

`DesktopCapabilityStatus` 取 `available` / `degraded` / `unsupported` / `planned`，非 `available` 必须带原因。`PlatformServices::desktop_capabilities()` 返回 `DesktopCapabilityMatrix`；`DesktopCapabilityDiagnostics` 在不改冻结 `HostCapabilitySummary` 的前提下附加矩阵和可选身份。
`checks/desktop-capabilities.json` 为每个能力 × 平台记录状态、阶段和证据/限制。`node scripts/desktop-capabilities-check.mjs` 校验 schema、固定集合、重复/缺失行和非空说明，坏矩阵直接失败；只验证元数据，不产生 L3 证据。

## 能力矩阵

| 能力 | macOS | Windows | Linux | 目标阶段 |
|---|---|---|---|---|
| `tray` | planned | planned | planned | P1 |
| `notifications` | degraded | degraded | degraded | P1 |
| `global_shortcuts` | planned | planned | planned | P1 |
| `autostart` | planned | planned | planned | P1 |
| `file_associations` | planned | planned | planned | P2 |
| `protocol_handler` | planned | planned | planned | P2 |
| `share` | planned | planned | planned | P2 |
| `print` | planned | planned | planned | P2 |
| `window_state` | planned | planned | planned | P2 |
| `system_info` | planned | planned | planned | P3 |
| `window_management` | planned | planned | planned | P3 |

`notifications` 分平台如实降级：macOS 经 `UNUserNotificationCenter` 支持发送/取消、默认点击、动作按钮和 dismiss 事件，匹配主机点击/动作 L3 待补；Windows 经 WinRT `ToastNotificationManager` 支持发送/取消，AUMID 缺失或不合法显式失败，点击/动作激活未声明支持；Linux 经 `org.freedesktop.Notifications` GDBus 支持发送/取消及 `ActionInvoked`/`NotificationClosed`，匹配主机 L3 待补。`window_management` 仍只有 app-facing `WindowControlSource` 意图契约，没有桌面后端。

## 通知事件

`NotificationEvent` 为平台中立 DTO：`id`、`kind`（`opened`/`action`/`dismissed`）和可选 `action_id`。`NotificationEventSource::subscription` 按 `AppLifecycleSource` 的 host 事件模式映射为 TEA 消息；无效、迟到或未知事件在 `publish` 内变为惰性 no-op。`NotificationRequest.actions` 携带动作按钮 id/label；macOS 注册 `UNNotificationCategory` 并在 delegate 响应中区分默认点击、动作和 dismiss，Linux 订阅 GDBus 信号并转为同一事件；Windows 的 toast 点击/动作激活尚未验证，因此只保证发送/取消。

## AppIdentity

`AppIdentity` 平台中立：必填 `logical_id`，可选 macOS bundle id、Windows AUMID 和 Linux desktop-file id；`stable_id(platform)` 缺省回退逻辑 id。组合根经 `app_environment(identity=...)` 注入，平台通知优先使用对应 AUMID/desktop id；Windows 没有 AUMID 时返回 `Unavailable`，不回退伪造。

## 阶段

P1 通知、托盘、全局快捷键、自启动；P2 文件关联、协议、单实例、分享、打印、窗口状态；P3 系统查询与窗口管理；P4 Wayland/打包加固。

公共 API 为增量新增：P0 的 `DesktopCapability*`、`AppIdentity`、`DesktopHostPlatform`、`DesktopCapabilityDiagnostics`，以及 `PlatformServices` 的 `desktop_capabilities` / `identity` 访问器；P1a 新增 `NotificationEventKind`、`NotificationEvent`、`NotificationEventSource`、`NotificationAction`、`NotificationRequest.actions` 和 `PlatformServices::notification_events()`。
