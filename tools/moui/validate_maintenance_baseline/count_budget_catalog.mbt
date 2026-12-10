///|
struct CountBudget {
  kind : String
  label : String
  path : String
  max_count : Int32
}

///|
fn pub_all_budgets() -> Array[CountBudget] {
  [
    // SurfaceMetrics is the single backend/render-neutral surface DTO.
    // Neutral accessibility DTO expansion (roles, relations, ranges, text,
    // live announcements, and typed actions) is intentionally public because
    // it is the cross-runtime wire contract. Keep the new ratchet explicit.
    // 191 = 190 + 1 SemanticsPathSegment (semantic-id-ergonomics-and-path-targeting).
    { kind: "pub(all)", label: "moui/core", path: "moui/core", max_count: 191, },
    // 57 = 39 (ADR 0017 control theme tokens) + 17 control-theme/style
    // records + 1 externally constructed incremental-data change enum.
    // 66 = 65 + 1 FieldAction keyed-form enum (feature-scope-composition).
    {
      kind: "pub(all)",
      label: "moui/views",
      path: "moui/views",
      // 坐标舞台(M4):Placed 结构 +1(stage/place 布局原语)。
      // 68 = 67 + 1 SliderRange (range_slider 的双端取值结构,与 slider 的
      // TEA 受控值同风格,经 facade 以 pub using 透出)。
      // 69 = 68 + 1 RouteTransitionKind (路由转场风格枚举,随
      // router_stack/navigation_stack 的 transition~ 参数透出)。
      // 70 = 69 + 1 TreeNavigationTarget (0.9.0 树导航:键盘导航目标记录
      // id + effect,由 tree_navigation_target 以 pub(all) 结构返回)。
      // 71 = 70 + 1 ButtonSize (button 尺寸档,经 facade 以 pub using 透出)。
      max_count: 71,
    },
    {
      kind: "pub(all)",
      label: "moui/runtime",
      path: "moui/runtime",
      // 31 = 34 (ADR 0018 host split); the window scene resolution family
      // moved to backend/common/lifecycle (window-scene-family-relocation).
      max_count: 31,
    },
    {
      kind: "pub(all)",
      label: "moui/backend",
      path: "moui/backend",
      // AccessKit's backend-owned adapter plus application-menu placement add
      // two package-level protocol records while common owners replace the
      // former coordinator; +4 for the relocated window scene resolution
      // family now owned by backend/common/lifecycle; +2 for the shared
      // desktop host-core records (DesktopSurfaceBinding /
      // DesktopNativeHostBackendCore, hot-path-invalidation I1) whose mut
      // fields the three desktop backends drive. +2 for the Linux CSD titlebar
      // hit-test types (issue #24) — the painted chrome and its clickable
      // regions must share one public geometry contract.
      // +3 (titlebar polish follow-up): LinuxTitlebarPolicy (paint and
      // hit-testing derive from one policy), LinuxTitlebarButtonState
      // (hover/pressed feedback), and LinuxTitlebarPalette (scheme-driven
      // colors) — all pure data for the same shared-contract goal.
      max_count: 115,
    },
    {
      kind: "pub(all)",
      label: "moui/render",
      path: "moui/render",
      // Root render carries renderer-neutral DTOs plus the two-layer
      // RendererProvider/RendererSession and opaque HostSurface contract.
      // Concrete routes and platform handle meaning stay renderer-local.
      max_count: 62,
    },
    {
      kind: "pub(all)",
      label: "examples/showcase/app",
      path: "examples/showcase/app",
      // Root shell + catalog metadata + four workspace packages.
      max_count: 32,
    },
    {
      kind: "pub(all)",
      label: "examples/pdf_workbench/app",
      path: "examples/pdf_workbench/app",
      max_count: 12,
    },
    {
      kind: "pub(all)",
      label: "examples/mo_workbench/app",
      path: "examples/mo_workbench/app",
      // Multi-workspace shell (Code/Write/Settings implemented + 3 reserved)
      // exposes Workspace/AppearanceMode/ApprovalPolicy/SandboxMode/
      // ChatMessage/WorkbenchMsg/CodeMsg/SettingsMsg/WriteMsg +
      // AgentBackendRuntime/AgentBackendFixture/AgentCommand/AgentEvent/
      // ModelChoice/ThinkingChoice/TurnStatus/SessionSummary. Budget leaves
      // one-slot headroom for the next reserved workspace type.
      max_count: 18,
    },
    {
      kind: "pub(all)",
      label: "website/app",
      path: "website/app",
      // Generated catalog model types are internal to the Website package but
      // need package-wide visibility across its generated and adapter sources.
      max_count: 2,
    },
  ]
}

///|
fn root_facade_forward_budget() -> CountBudget {
  {
    kind: "root facade forwards",
    label: "moui/moui.mbt",
    path: "moui/moui.mbt",
    // Domain facades absorbed root `pub type` forwards; keep a tiny buffer only.
    max_count: 5,
  }
}
