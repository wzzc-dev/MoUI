# 桌面系统服务能力（P2d 原生打印）
P0 建立显式能力面、稳定身份和可复现探针；P1a 落地通知，P1b 落地托盘，P1c 落地全局快捷键，P1d 落地登录开机自启，P2a 落地文件关联与 URL 协议，P2b 落地单实例与原生启动参数/深链路由接入，P2c 落地原生分享，P2d 落地原生打印。证据以 L1/L2 为基线，macOS tray/global shortcut/autostart/file associations/protocol handler/single-instance/分享/打印另有匹配主机 L3；`degraded` 仍表示原生路径已接线但缺少匹配真机 L3，不代表完整可用。

## 状态与探针
`DesktopCapabilityStatus` 取 `available` / `degraded` / `unsupported` / `planned`，非 `available` 必须带原因。`PlatformServices::desktop_capabilities()` 返回 `DesktopCapabilityMatrix`；`DesktopCapabilityDiagnostics` 在不改冻结 `HostCapabilitySummary` 的前提下附加矩阵和可选身份。`checks/desktop-capabilities.json` 为每个能力 × 平台记录状态、阶段和证据/限制，当前仍为 33 行；`node scripts/desktop-capabilities-check.mjs` 校验 schema、固定集合、重复/缺失行和非空说明，坏矩阵直接失败；只验证元数据，不产生 L3 证据。

## 能力矩阵
| 能力 | macOS | Windows | Linux | 目标阶段 |
|---|---|---|---|---|
| `tray` | available | degraded | degraded | P1 |
| `notifications` | degraded | degraded | degraded | P1 |
| `global_shortcuts` | available | degraded | degraded | P1 |
| `autostart` | available | degraded | degraded | P1 |
| `file_associations` | available | degraded | degraded | P2 |
| `protocol_handler` | available | degraded | degraded | P2 |
| `share` | available | degraded | unsupported | P2 |
| `print` | available | degraded | degraded | P2 |
| `window_state` | planned | planned | planned | P2 |
| `system_info` | planned | planned | planned | P3 |
| `window_management` | planned | planned | planned | P3 |

`notifications` 分平台如实降级：macOS 经 `UNUserNotificationCenter` 支持发送/取消、默认点击、动作按钮和 dismiss 事件，匹配主机点击/动作 L3 待补；Windows 经 WinRT `ToastNotificationManager` 支持发送/取消，AUMID 缺失或不合法显式失败，点击/动作激活未声明支持；Linux 经 `org.freedesktop.Notifications` GDBus 支持发送/取消及 `ActionInvoked`/`NotificationClosed`，匹配主机 L3 待补。`window_management` 仍只有 app-facing `WindowControlSource` 意图契约，没有桌面后端。

`tray`：macOS 使用 `NSStatusItem`/`NSMenu`，已在 macOS 26.3 (25D125) arm64 的 commit `b86ef9424` 通过匹配主机 L3（System Events 点击 status item、打开菜单并选择 Open，收到 `Activated`/`MenuOpened`/`Action(open)`），故为 `available`；`SecondaryActivated` 按平台事实不提供。Windows 使用 `Shell_NotifyIconW`/隐藏窗口/`TrackPopupMenuEx`，Linux 使用 GDBus `org.kde.StatusNotifierItem`；二者实现已接线但 L3 待补，保持 `degraded`。Linux 本批未实现 `com.canonical.dbusmenu`，带 actions 的 `tray.set` 显式返回 `Unavailable`。

**分享**：`ShareServices::share(ShareRequest)` 保持 `title`/`text`/可选 `url` 与 JSON 形状不变；共享 `decode_share_request_payload` 对 `share.open` 失败关闭，要求对象、title/text 字符串、url 为缺省/null/非空字符串且三字段不能全空。macOS 用 `NSSharingServicePicker`，按 title、text、URL 的固定顺序放非空项，要求 AppKit 主线程与可见 key/main 窗口；Windows 用 `DataTransferManager`/`IDataTransferManagerInterop::ShowShareUIForWindow` 填充 Title/Text/WebLink，且只在宿主消息泵线程调用；Linux 无标准 `org.freedesktop.portal.Share`，显式 `Unavailable`，不伪装分享面板，也不以 OpenURI/Email/mailto:/剪贴板替代。macOS L3 已于 2026-12-07 在 26.3 (25D125) arm64 的 commit `e0e733d1d` 通过（真实 picker 出现，Escape 关闭后进程存活）；Windows L3 待补，Linux 不适用。
**打印**：`PrintServices::print(PrintRequest)` 保持 `title`/`text`/`mime_type`（默认 `text/plain`）与 JSON 形状不变；共享 `decode_print_request_payload` 对 `print.document` 失败关闭，要求对象、字符串 title（可为空）、至少含一个非空白字符的非空 text、mime_type 为 `text/plain` 或空，拒绝畸形 JSON、错误类型和其他 MIME。macOS 用 AppKit `NSTextView` + `NSPrintOperation` 的 `showsPrintPanel`/`showsProgressPanel`，在 AppKit 主线程以 key/main 窗口 sheet 展示真实打印面板，无窗口返回 `Unavailable`；Windows 用 `PrintDlgExW` + GDI 文本分页并要求宿主消息泵线程；Linux 用 GLib/GDBus `org.freedesktop.portal.Print`，自生成 PDF fd，仅接受可忠实渲染的 WinAnsi 文本，否则显式失败。`ServiceTask` 的 Success 只表示打印操作已展示/接受或 portal 请求已接受，不代表物理打印完成；取消、无打印机、无 DC、portal 缺失或权限锁定必须显式返回，禁止 no-op、写文件、`xdg-open` 或伪造回调。macOS L3 已于 2026-12-07 在 26.3 (25D125) arm64 的 commit `d12790f5f`（pre-rebase 观测 `c205da1d2`，打印文件逐字节一致）通过（真实 sheet 含 Page 1/2，Escape 后进程存活，虚拟打印机 PDF 已确认）；Windows/Linux L3 待补，矩阵保持 `degraded`。
## 全局快捷键
`GlobalShortcut` 复用 `@core.KeyboardShortcut`，要求非空 id/key 且至少一个 modifier；`GlobalShortcutServices` 注册/注销并返回 `Registered`/`Conflict`/`Rejected(reason)`。相同 id 更新先释放旧绑定；新绑定失败时该 id 无活动绑定且旧绑定不恢复。`GlobalShortcutEventSource` 以稳定 id 投递 `GlobalShortcutEvent`，`subscription` 的 `kind` 为 `global-shortcut-event`，无效事件 `publish` 返回 0。macOS 用 Carbon `RegisterEventHotKey`/`UnregisterEventHotKey` + `kEventHotKeyPressed`；Windows 在宿主消息泵线程用隐藏窗口承接 `RegisterHotKey`/`WM_HOTKEY` 并统一加 `MOD_NOREPEAT`；Linux 走 `org.freedesktop.portal.GlobalShortcuts` 的 `CreateSession`/`BindShortcuts`/`Activated`。macOS 已在 26.3 (25D125) arm64 的 commit `e1c213b57` 通过匹配主机 L3：临时探针注册 `Cmd+Shift+9`，同快捷键的第二个 id 返回 `Conflict`，System Events 实际按键产生 `GlobalShortcutEvent id=toggle`。Windows/Linux L3 待补，矩阵保持 `degraded`；Linux portal 可能弹出授权/选择对话框，当前同步等待 `Request.Response`（12s 超时），后续可用 `ServiceAsyncQueue` 改为异步，portal 缺失显式 `Unavailable`。

## 通知事件
`NotificationEvent` 为平台中立 DTO：`id`、`kind`（`opened`/`action`/`dismissed`）和可选 `action_id`。`NotificationEventSource::subscription` 按 `AppLifecycleSource` 的 host 事件模式映射为 TEA 消息；无效、迟到或未知事件在 `publish` 内变为惰性 no-op。`NotificationRequest.actions` 携带动作按钮 id/label；macOS 注册 `UNNotificationCategory` 并在 delegate 响应中区分默认点击、动作和 dismiss，Linux 订阅 GDBus 信号并转为同一事件；Windows 的 toast 点击/动作激活尚未验证，因此只保证发送/取消。

## 托盘事件
`TrayEvent` 统一 `Activated`/`SecondaryActivated`/`MenuOpened`/`Action`，`Action` 必须携带原始 action id；无效事件由 `publish` 返回 0 且不触达 handler。`TrayEventSource` 经 `PlatformServices::tray_events()` 暴露，组合根安装原生桥后注入；`TrayItem.actions` 与可选 `icon` 扩展现有 `tray.set`，`icon` 是平台标识（macOS/Windows 绝对路径，Linux freedesktop `IconName`）。平台通道返回 `1` 成功、`0` 一般错误、`-1` 主机不可用、`-2` 请求能力不支持；事件编码固定为 `0/1/2/3`。

## 开机自启
`AutostartServices` 查询 `Enabled`/`Disabled`/`RequiresApproval` 并用 `set(enabled)` 启用或停用登录启动；`set(false)` 对不存在或已停用的登录项幂等成功，失败保持 `ServiceTask` 的 `Failure`/`Unavailable`，不能伪装成 `Disabled`。macOS 使用 `SMAppService.mainAppService`（macOS 13+、`.app`、主线程），Windows 写当前用户 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 的带引号 `REG_SZ` 可执行文件路径，Linux 写 `$XDG_CONFIG_HOME/autostart/<stable-id>.desktop` 并用 `Hidden`/`X-GNOME-Autostart-enabled` 查询。macOS 已在 macOS 26.3 (25D125) arm64 的 commit `224a402a6` 通过匹配主机 L3：`moui run macos` 的 ad-hoc 签名开发 `.app` 实测 `disabled -> enabled -> disabled`；系统也可能返回 `RequiresApproval`，此时保持如实状态。Windows/Linux 后端已接线但匹配主机 L3 待补，矩阵为 `degraded`。

## 文件关联与 URL 协议
`AssociationServices` 用 `ProtocolRegistration`/`FileAssociation` 注册文件关联与 URL scheme；`is_valid` 校验 scheme、extension、MIME 和 handler，非法声明在回调前返回 `association-request-rejected`，后端还要求 handler 等于当前 `AppIdentity` 的平台 id 或逻辑 id（不匹配为 `-2`）。`unregister("file:<ext>")`/`unregister("scheme:<scheme>")` 保留兼容前缀，无前缀返回 `Error`；`unregister_file`/`unregister_protocol` 显式注销且对不存在绑定幂等成功；`AssociationServices::new` 新增可选的 `unregister_protocol~`/`unregister_file~`，默认 `unavailable_task`。macOS 用 LaunchServices 写入并回读默认 handler，要求主线程、当前 `.app` 且 `Info.plist` 已声明 `CFBundleDocumentTypes`/`CFBundleURLTypes`，未声明时返回 `Unavailable`；`moui run macos`/`moui package macos` 从清单写入 plist，开发 bundle 用 `<bundleId>.dev` 身份。注销只移除 MoUI 默认，不恢复旧默认。macOS 已在 26.3 (25D125) arm64 的 commit `bb22c43d9` 通过匹配主机 L3（关联实现与关联代码 commit `708262f3` 相同；该 commit 仅拆分服务源文件）：`moui run macos` 生成的开发 `.app` 声明 `moui-p2a -> text/plain` 与 scheme `moui-p2a`，注册后 `LSCopyDefaultRoleHandlerForContentType`/`LSCopyDefaultHandlerForURLScheme` 均返回 `dev.example.moui-p2a.dev`，显式注销后 LaunchServices 记录 `none`；基线为 `nil`，临时 `lsregister -u` 后查询回到 `nil`，无需恢复旧默认。证据在 gitignored `artifacts/platform-evidence/macos/p2a-l3/l3-evidence.txt`。Windows 只写 `HKCU\Software\Classes` 的 ProgID/scheme 和命令，不写 `UserChoice`、不强制默认；Linux 生成/合并 XDG desktop 文件并用 GIO 设置 MIME/`x-scheme-handler/<scheme>` 默认，注销同步清理 `mimeapps.list`，无桌面会话返回 `Unavailable`。Windows/Linux 原生路径已接线但匹配主机 L3 待补，矩阵保持 `degraded`。`AppIdentity` 平台中立：必填 `logical_id`，可选 macOS bundle id、Windows AUMID 和 Linux desktop-file id；`stable_id(platform)` 缺省回退逻辑 id。组合根经 `app_environment(identity=...)` 注入，平台通知优先使用对应 AUMID/desktop id；Windows 没有 AUMID 时返回 `Unavailable`，不回退伪造。

## 单实例与深链
`SingleInstanceOptions { enabled, key }` 为可选策略；`key` 为空时由平台派生稳定默认。三个桌面后端的 `app_environment(routes=...)` 与 `MacosHostAppOptions`/`WindowsHostAppOptions`/`LinuxHostAppOptions` 的 `routes~`/`single_instance~` 必须传入同一个 `RouteSource`；未启用时保留现有多实例行为和 API 行为。首个窗口就绪后，`DesktopRouteIntake` 按 FIFO 一次性发布启动参数与后续原生激活，标签固定为 `desktop-initial`、`desktop-open-url`、`desktop-open-file`，secondary 转发保留同一标签。argv 忽略空参数和框架式 `-` 前缀并保持顺序；URL 形态用 `RouteEvent::from_route`，其余参数用 `RouteEvent::from_path` 保留原文。空、非法 UTF-8 或超过 8192 字节的 payload 拒绝并返回诊断，不发布、不崩溃；dispose 幂等，迟到回调不能再次发布。macOS 用 `flock` + Unix-domain socket 并在主线程发布，匹配主机 L3 已通过（初始 argv、URL、file、forced secondary、reopen、畸形 payload）；Windows 用命名 mutex + message-only window + `WM_COPYDATA`，Linux 用 session GDBus 名称 + `Activate((ay))`，二者原生路径已接线但匹配主机 L3 待补。残余风险：macOS 直接以文件 argv 启动时 AppKit 可能追加一次真实的 `desktop-open-file` echo；强制退出后可能残留空 `.sock` 文件，但锁已释放且下次主进程会重建。

## 阶段

P1 通知、托盘、全局快捷键、自启动；P2a 文件关联与 URL 协议，P2b 单实例与深链，P2c 原生分享，P2d 原生打印，P2 窗口状态；P3 系统查询与窗口管理；P4 Wayland/打包加固。

公共 API 为增量新增：P0 的 `DesktopCapability*`、`AppIdentity`、`DesktopHostPlatform`、`DesktopCapabilityDiagnostics`，以及 `PlatformServices` 的 `desktop_capabilities` / `identity` 访问器；P1a 新增 `NotificationEventKind`、`NotificationEvent`、`NotificationEventSource`、`NotificationAction`、`NotificationRequest.actions` 和 `PlatformServices::notification_events()`；P1b 新增 `TrayAction`、扩展 `TrayItem`、`TrayEventKind`、`TrayEvent`、`TrayEventSource` 和 `PlatformServices::tray_events()`，保持 `TrayItem::new` 默认参数兼容；P1c 新增 `GlobalShortcut`、`GlobalShortcutRegistrationOutcome`、`GlobalShortcutServices`、`GlobalShortcutEvent`、`GlobalShortcutEventSource` 和 `PlatformServices` 的 `global_shortcuts()`/`global_shortcut_events()`；P1d 新增 `AutostartStatus`、`AutostartServices`、`PlatformServices::autostart()` 和 `autostart~`；P2a 新增 `ProtocolRegistration::is_valid`、`FileAssociation::is_valid`、`AssociationServices::unregister_protocol`/`unregister_file` 及对应可选构造参数，保持 `PlatformServices::associations()` 不变；P2b 新增 `SingleInstanceOptions`、`DesktopRouteIntake` 和 `desktop_route_*` 源标签，macOS/Windows/Linux 的 `app_environment` 与 host options 新增可选 `routes~`/`single_instance~`，未启用时行为不变；P2d 新增共享 `decode_print_request_payload`，`PrintRequest`/`PrintServices` 与 `PlatformServices::printing()` 保持既有入口不变。
