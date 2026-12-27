///|
struct FileBudget {
  path : String
  max_lines : Int32
}

// MoonBit 0.10.20 moves `#derive` above the type declaration, adding one
// physical line per derived declaration. The affected ratchets absorb that
// formatting-only growth; behavior and source structure do not change.

///|
fn file_budgets() -> Array[FileBudget] {
  [
    {
      path: "examples/showcase/app/showcase_route_app_test.mbt",
      max_lines: 80,
    },
    {
      path: "examples/showcase/app/showcase_composition_app_test.mbt",
      max_lines: 80,
    },
    {
      path: "examples/showcase/app/showcase_lifecycle_app_test.mbt",
      max_lines: 80,
    },
    {
      path: "examples/showcase/app/components/components_app_test.mbt",
      max_lines: 720,
    },
    { path: "examples/showcase/app/platform/app.mbt", max_lines: 720, },
    // 720 -> 725 (2026-11-07, §7): the Showcase gesture-evidence state folds
    // five message kinds into per-kind totals (record_trackpad_gesture).
    { path: "examples/showcase/app/diagnostics/app.mbt", max_lines: 725, },
    {
      path: "examples/showcase/app/diagnostics/components.mbt",
      max_lines: 960,
    },
    { path: "moui/backend/host_test.mbt", max_lines: 50, },
    { path: "moui/backend/host_services_test.mbt", max_lines: 261, },
    { path: "moui/backend/host_driver_context_menu_test.mbt", max_lines: 290, },
    { path: "moui/backend/host_subscription_sources_test.mbt", max_lines: 275, },
    {
      path: "moui/backend/host_route_timer_subscription_sources_test.mbt",
      max_lines: 220,
    },
    {
      path: "moui/backend/common/services/app_services_adapter_test.mbt",
      max_lines: 260,
    },
    {
      path: "moui/backend/common/services/service_async_queue_test.mbt",
      max_lines: 250,
    },
    {
      path: "moui/backend/common/input/text_input_session_test.mbt",
      max_lines: 330,
    },
    {
      path: "moui/backend/common/input/text_input_context_menu_test.mbt",
      max_lines: 242,
    },
    {
      path: "moui/backend/common/input/text_input_composition_test.mbt",
      max_lines: 102,
    },
    {
      path: "moui/backend/common/input/text_input_ime_test.mbt",
      max_lines: 268,
    },
    {
      // 304 -> 412 (2026-10-23, pointer-input-parity §4): finger identity and
      // force decode evidence for every source kind.
      // 412 -> 497 (2026-11-07, §7): OS-recognized gesture decode evidence
      // for pinch/rotation/pan/double-tap/pressure with phase and unit
      // conversion.
      // 497 -> 513 (2026-11-13, visual-quality V3 accent): window
      // AccentColorChanged maps to the host accent event and stays out of
      // core app messages.
      // 513 -> 544 (2026-11-17): KeyboardEvent.code physical key decode
      // (window PhysicalKey -> DOM-style code).
      path: "moui/backend/common/input/window_event_decode_test.mbt",
      max_lines: 544,
    },
    {
      path: "moui/backend/common/lifecycle/window_registry_test.mbt",
      max_lines: 320,
    },
    {
      path: "moui/backend/common/lifecycle/window_runtime_slots_test.mbt",
      max_lines: 195,
    },
    {
      path: "moui/backend/common/lifecycle/window_commands_test.mbt",
      max_lines: 140,
    },
    {
      path: "moui/backend/common/lifecycle/window_requests_test.mbt",
      max_lines: 385,
    },
    // Issue #24: observed maximized/fullscreen record state and four window
    // chrome request variants.
    { path: "moui/backend/window_lifecycle.mbt", max_lines: 205, },
    {
      path: "moui/backend/common/lifecycle/window_registry.mbt",
      // Issue #24: maximize/restore/fullscreen request application plus the
      // observed-state setters and their restore helper.
      // +1 line: apply_host_event lands MaximizedChanged on the record, so
      // compositor-side maximize/restore flips keep the registry authoritative
      // (window PR #3).
      max_lines: 396,
    },
    {
      path: "moui/backend/common/lifecycle/window_scene_resolution.mbt",
      max_lines: 140,
    },
    {
      path: "moui/backend/common/lifecycle/window_runtime_slots.mbt",
      max_lines: 247,
    },
    {
      path: "moui/backend/common/lifecycle/window_request_queue.mbt",
      // Issue #24: maximize/restore/fullscreen/decorations queue helpers.
      // +19: effective_window_requests resolves an unwired composition-root
      // port (WindowRequests::is_unavailable) against a backend-owned queue,
      // so app-driven window requests cannot vanish silently.
      max_lines: 262,
    },
    {
      path: "moui/backend/common/lifecycle/window_platform_map.mbt",
      max_lines: 109,
    },
    // Issue #24: window-control options plus the three chrome projections.
    { path: "moui/backend/web/host_runtime.mbt", max_lines: 522, },
    { path: "moui/backend/web/web_async_services.mbt", max_lines: 620, },
    { path: "moui/backend/web/web_events.mbt", max_lines: 240, },
    { path: "moui/backend/web/web_host.mbt", max_lines: 500, },
    { path: "moui/backend/web/web_window_requests.mbt", max_lines: 200, },
    { path: "moui/backend/web/web_window_slots.mbt", max_lines: 85, },
    { path: "moui/core/view_tree.mbt", max_lines: 813, },
    { path: "moui/core/view_style.mbt", max_lines: 274, },
    { path: "moui/core/custom_layout.mbt", max_lines: 141, },
    { path: "moui/core/date_value.mbt", max_lines: 135, },
    { path: "moui/core/program_subscription.mbt", max_lines: 360, },
    { path: "tools/moui/validate_guidance_consistency/cli.mbt", max_lines: 60, },
    {
      path: "tools/moui/validate_guidance_consistency/filesystem_guidance.mbt",
      max_lines: 98,
    },
    {
      path: "tools/moui/validate_guidance_consistency/forbidden_guidance.mbt",
      max_lines: 170,
    },
    {
      path: "tools/moui/validate_guidance_consistency/guidance_common.mbt",
      max_lines: 116,
    },
    {
      path: "tools/moui/validate_guidance_consistency/main.mbt",
      max_lines: 108,
    },
    {
      path: "tools/moui/validate_guidance_consistency/quality_gate_guidance.mbt",
      max_lines: 114,
    },
    {
      path: "tools/moui/validate_guidance_consistency/window_dependency_guidance.mbt",
      max_lines: 110,
    },
    {
      path: "tools/moui/validate_guidance_consistency/workspace_guidance.mbt",
      max_lines: 123,
    },
    {
      path: "tools/moui/validate_maintenance_baseline/main.mbt",
      max_lines: 97,
    },
    {
      path: "tools/moui/validate_maintenance_baseline/count_budget_catalog.mbt",
      // 110 -> 113 (titlebar polish follow-up): the backend pub(all) bump
      // note for LinuxTitlebarPolicy/ButtonState/Palette.
      // 113 -> 115 (0.9.0 tree navigation): the TreeNavigationTarget note.
      max_lines: 116, // 115 -> 116: ButtonSize pub(all) note.
    },
    {
      path: "tools/moui/validate_maintenance_baseline/count_budget_checks.mbt",
      max_lines: 95,
    },
    {
      path: "tools/moui/validate_maintenance_baseline/line_budget_catalog.mbt",
      // 429 -> 436 (0.9.0): the three ratchet registrations above.
      // 436 -> 448 (0.10.0): the runtime.mbt (text/overlay API) and
      // menu_commands.mbt (`on_select_command?`) registrations above.
      // 448 -> 452 (Phase 2C): the image lifecycle reset note above.
      // 452 -> 465 (2026-12-02, agent describe): the runtime DTO field and
      // accessor ratchet notes above, including this note.
      // 465 -> 472 (2026-12-10): the gallery Modern preview entry above.
      // 472 -> 474 (2026-12-11): the BadgeStyle.padding_x note above.
      // 474 -> 481 (2026-12-11): the raised-card and toggle-delegation ratchet
      // notes above, including this one.
      max_lines: 481,
    },
    {
      path: "tools/moui/validate_maintenance_baseline/line_budget_checks.mbt",
      max_lines: 96,
    },
    {
      path: "tools/moui/validate_maintenance_baseline/moonbit_tool_wrapper_budget.mbt",
      // The wrapper catalog itself carries a ratchet; doc-budget and tool-test
      // coverage wrappers are registered here like every other MoonBit tool.
      max_lines: 162,
    },
    {
      path: "tools/moui/validate_maintenance_baseline/repo_scan_helpers.mbt",
      max_lines: 115,
    },
    { path: "examples/pdf_workbench/app/app.mbt", max_lines: 397, },
    { path: "examples/pdf_workbench/app/host_services.mbt", max_lines: 530, },
    { path: "examples/pdf_workbench/app/navigation.mbt", max_lines: 230, },
    { path: "examples/pdf_workbench/app/edit_commands.mbt", max_lines: 220, },
    { path: "examples/pdf_workbench/app/view_layout.mbt", max_lines: 190, },
    { path: "examples/pdf_workbench/app/view_chrome.mbt", max_lines: 215, },
    { path: "examples/pdf_workbench/app/view_page.mbt", max_lines: 245, },
    { path: "examples/pdf_workbench/app/view_preview.mbt", max_lines: 315, },
    { path: "examples/pdf_workbench/app/view_sidebar.mbt", max_lines: 285, },
    { path: "examples/pdf_workbench/app/view_inspector.mbt", max_lines: 470, },
    // The opt-in Modern preview keeps one deliberately explicit catalog
    // module: every specimen, caption, and token reference is visible in
    // source so the Astryx visual comparison stays auditable.
    { path: "examples/gallery/app/modern_preview.mbt", max_lines: 2250, },
    { path: "moui_skia_renderer/skia_renderer_wbtest.mbt", max_lines: 75, },
    // 205 -> 260: the shared PlanScopeKind scope vocabulary moved here from the
    // deleted draw_plan.mbt lowering, so this file stays the single home of
    // scope-balance validation (E2 plan slice, 2026-10-31).
    { path: "moui/render/common/capabilities_fallbacks.mbt", max_lines: 260, },
    { path: "moui/render/capabilities_feature_model.mbt", max_lines: 338, },
    { path: "moui/render/common/capabilities_report.mbt", max_lines: 47, },
    { path: "moui/render/common/image_lifecycle_state.mbt", max_lines: 60, },
    // 76 -> 89: ImageResourceLifecycle::reset clears records and bumps the
    // generation after a dev-hot swap so stale completions cannot refill the
    // cleared image cache (Phase 2C, ADR 0077).
    { path: "moui/render/common/image_lifecycle_updates.mbt", max_lines: 89, },
    {
      path: "moui/render/common/image_lifecycle_completions.mbt",
      max_lines: 30,
    },
    { path: "moui/render/common/provider_selection.mbt", max_lines: 105, },
    { path: "moui/render/image_resource_completions.mbt", max_lines: 101, },
    { path: "moui/render/image_resource_records.mbt", max_lines: 70, },
    { path: "moui/render/image_resource_types.mbt", max_lines: 75, },
    // The 500 + 300 budgets for the old `native_text_model.mbt` and
    // `native_text_provider_engine.mbt` moved with the code to
    // `moui/render/native_text`; the renderer keeps only the atlas/vertex model.
    { path: "moui/render/native_text/layout_validation.mbt", max_lines: 75, },
    { path: "moui/render/native_text/text_model.mbt", max_lines: 280, },
    { path: "moui/render/native_text/text_cache.mbt", max_lines: 260, },
    // 641 -> 644 (2026-12-11): `BadgeStyle.padding_x` carries the hugging
    // label inset so the pill does not sit flush against its text.
    // 644 -> 646 (2026-12-11): `SurfaceStyle::raised` binds the preset's
    // `raised_shadow` and swaps the card edge to `outline_variant`, so a card
    // lifts off the page instead of drawing the control hairline.
    { path: "moui/views/style/control_style.mbt", max_lines: 646, },
    { path: "moui/views/style/control_style_text.mbt", max_lines: 40, },
    { path: "moui/views/style/control_style_surface.mbt", max_lines: 105, },
    { path: "moui/views/style/control_style_button.mbt", max_lines: 70, },
    { path: "moui/views/style/control_style_text_field.mbt", max_lines: 105, },
    { path: "moui/views/style/control_style_choice.mbt", max_lines: 100, },
    { path: "moui/views/style/control_style_progress.mbt", max_lines: 55, },
    { path: "moui/views/style/control_style_slider.mbt", max_lines: 105, },
    { path: "moui/views/style/control_style_picker.mbt", max_lines: 90, },
    { path: "moui/views/style/control_style_tone.mbt", max_lines: 55, },
    { path: "moui/views/style/control_style_feedback.mbt", max_lines: 120, },
    { path: "moui/views/style/control_style_badge.mbt", max_lines: 120, },
    { path: "moui/views/style/control_style_form.mbt", max_lines: 90, },
    { path: "moui/views/common/control_helpers.mbt", max_lines: 15, },
    // 440 -> 450 (2026-11-07, §7 后续切片): facade 透出自动路由转场参数
    // (type RouteTransition/RouteTransitionKind + 四个构造函数)。
    // 450 -> 460 (2026-11-07, colorpicker): facade 透出 color_picker 与默认色板 ramp。
    // 460 -> 461 (2026-12-13, virtualization): facade re-exports the additive
    // `tree_view_virtualized` and `table_virtualized` entrypoints; the old
    // `tree_view` and `table` signatures stay unchanged.
    { path: "moui/views/views.mbt", max_lines: 461, },
    { path: "moui/views/controls/choice_state.mbt", max_lines: 25, },
    { path: "moui/views/controls/choice_groups.mbt", max_lines: 70, },
    { path: "moui/views/controls/choice_segmented.mbt", max_lines: 60, },
    { path: "moui/views/controls/choice_chips.mbt", max_lines: 160, },
    // 100 -> 138: the tooltip stopped using a fixed 180x24 text box inside a
    // `Raised` container (that variant pads 16pt on every side, rendering a
    // three-character hint as a 212x56 block) and now sizes itself to its
    // content with a 6/3 inset and the theme's Overlay surface. The added lines
    // are the content-width estimate plus the rationale for it.
    // 138 -> 153 (0.9.0 focus visibility): `focus_ring` gains `focus_visible~`
    // and splits the drawn ring into lit / focused-but-hidden / unfocused.
    { path: "moui/views/controls/control_focus_overlay.mbt", max_lines: 153, },
    { path: "moui/views/controls/input_group_shell.mbt", max_lines: 45, },
    { path: "moui/views/controls/input_number.mbt", max_lines: 105, },
    { path: "moui/views/controls/disclosure.mbt", max_lines: 210, },
    { path: "moui/views/controls/dialog_alert.mbt", max_lines: 87, }, // 85 -> 87: pass the panel radius to `.shadow`.
    // Dialog semantics now carry modal dismissal/focus behavior in the shared
    // shell; keep this focused control file's ratchet explicit.
    { path: "moui/views/controls/dialog_shell.mbt", max_lines: 205, },
    { path: "moui/views/controls/toolbar.mbt", max_lines: 130, },
    { path: "moui/views/layout/layout_state.mbt", max_lines: 40, },
    { path: "moui/views/layout/grid_list.mbt", max_lines: 25, },
    // 45 -> 46 (2026-12-11): `toggle` forwards `check_color?` to the switch's
    // optional `track_color`, so the published signature survives the switch.
    { path: "moui/views/checkbox/choice.mbt", max_lines: 46, },
    { path: "moui/views/progress/progress.mbt", max_lines: 158, },
    // Slider exposes localized labels, range metadata, and typed numeric
    // actions as part of the neutral accessibility contract.
    { path: "moui/views/slider/slider.mbt", max_lines: 397, },
    { path: "moui/views/form/form_state.mbt", max_lines: 95, },
    { path: "moui/views/form/form_layout.mbt", max_lines: 80, },
    { path: "moui/views/form/form_field.mbt", max_lines: 95, },
    { path: "moui/views/form/form_field_state.mbt", max_lines: 45, },
    { path: "moui/views/form/form_field_support.mbt", max_lines: 160, },
    { path: "moui/views/form/form_validation.mbt", max_lines: 230, },
    { path: "moui/views/form/form_workflow.mbt", max_lines: 220, },
    { path: "moui/views/form/form_support_text.mbt", max_lines: 55, },
    // Text controls now publish selection/caret actions for native and Web
    // accessibility clients.
    { path: "moui/views/text/text_input_controls.mbt", max_lines: 245, },
    // 250 -> 317 (2026-10-23, pointer-input-parity): the pointer path now
    // resolves click counts, a caret-drag anchor, and reveal requests.
    // 317 -> 320 (2026-11-07, RTL step 2): pointer hit-test calls forward the
    // environment base direction.
    { path: "moui/views/text/text_input_event_handlers.mbt", max_lines: 320, },
    { path: "moui/views/text/text_input_apply.mbt", max_lines: 400, },
    // 500 -> 307 (2026-10-23): the duplicated caret engine was deleted in
    // favour of the core editing primitives, so the ratchet takes it back.
    // 307 -> 315 (2026-11-07, RTL step 2): the single-line helpers carry the
    // base-direction parameter into their measurements.
    { path: "moui/views/text/text_input_editing.mbt", max_lines: 315, },
    { path: "moui/views/text/text_input_paint.mbt", max_lines: 510, },
    // 525 -> 640 (2026-09-05): richtext perf commits; see followups plan.
    // 640 -> 672 (2026-10-23): the field publishes its caret as a reveal
    // request so an ancestor scroll view can bring it back into view.
    // 672 -> 686 (2026-11-07, RTL step 2): the area paragraph calls forward
    // the environment base direction.
    { path: "moui/views/text/text_area_control.mbt", max_lines: 686, },
    { path: "moui/views/feedback/feedback_state.mbt", max_lines: 110, },
    { path: "moui/views/feedback/feedback_guidance.mbt", max_lines: 55, },
    { path: "moui/views/feedback/feedback_panel.mbt", max_lines: 105, },
    { path: "moui/views/feedback/feedback_transient.mbt", max_lines: 135, },
    { path: "moui/views/feedback/feedback_status.mbt", max_lines: 210, },
    { path: "moui/views/feedback/feedback_progress.mbt", max_lines: 165, },
    { path: "moui/views/feedback/feedback_badge.mbt", max_lines: 160, },
    { path: "moui/views/form/file_import_state.mbt", max_lines: 55, },
    { path: "moui/views/layout/layout_metrics.mbt", max_lines: 90, },
    { path: "moui/views/layout/layout_flow.mbt", max_lines: 155, },
    { path: "moui/views/navigation/navigation_state.mbt", max_lines: 110, },
    { path: "moui/views/navigation/command_palette.mbt", max_lines: 141, },
    // 220 -> 249 (0.9.0 menu keyboard layer): `command_menu` gains
    // `active`/`on_hover` and the hover-aware row; the two pure key-resolution
    // functions live in the sibling `menu_commands_nav.mbt`.
    // 249 -> 265 (0.10.0 view-level context menu): `command_menu` accepts
    // `on_select_command?` and hands the row's whole `ActionCommand` to the
    // caller, because one intent can back several rows and the host must
    // reproduce the exact command it dispatched.
    { path: "moui/views/navigation/menu_commands.mbt", max_lines: 267, }, // 265 -> 267: radius on both overlay shadows.
    { path: "moui/views/controls/input_text_wrappers.mbt", max_lines: 95, },
    { path: "moui/views/controls/layout_helpers.mbt", max_lines: 180, },
    { path: "moui/views/controls/layout_responsive_grid.mbt", max_lines: 160, },
    { path: "moui/views/controls/lazy_grid.mbt", max_lines: 95, },
    { path: "moui/views/controls/sectioned_list.mbt", max_lines: 185, },
    { path: "moui/views/controls/virtual_list.mbt", max_lines: 185, },
    { path: "moui/views/controls/stack.mbt", max_lines: 50, },
    { path: "moui/views/form/layout_baseline_form.mbt", max_lines: 165, },
    { path: "moui/views/common/paint_context.mbt", max_lines: 175, },
    { path: "moui/views/popover/popover_overlay.mbt", max_lines: 56, }, // 55 -> 56: radius on the overlay shadow.
    { path: "moui/views/popover/popover_selectors.mbt", max_lines: 120, },
    { path: "moui/views/popover/popover_menu.mbt", max_lines: 60, },
    { path: "moui/views/navigation/navigation_breadcrumb.mbt", max_lines: 60, },
    {
      path: "moui/views/navigation/navigation_route_header.mbt",
      max_lines: 110,
    },
    {
      path: "moui/views/navigation/navigation_section_nav.mbt",
      max_lines: 150,
    },
    { path: "moui/views/navigation/navigation_sidebar.mbt", max_lines: 65, },
    { path: "moui/views/navigation/navigation_split.mbt", max_lines: 115, },
    {
      path: "moui/views/navigation/navigation_presentation.mbt",
      max_lines: 120,
    },
    { path: "moui/views/data/data_display_state.mbt", max_lines: 15, },
    { path: "moui/views/data/data_filter_state.mbt", max_lines: 25, },
    { path: "moui/views/data/data_sort_pagination.mbt", max_lines: 115, },
    { path: "moui/views/data/data_table_state.mbt", max_lines: 30, },
    { path: "moui/views/data/data_table_visibility_state.mbt", max_lines: 65, },
    { path: "moui/views/data/data_table_width_state.mbt", max_lines: 70, },
    { path: "moui/views/data/data_table_order_state.mbt", max_lines: 70, },
    { path: "moui/views/data/data_selection_state.mbt", max_lines: 105, },
    { path: "moui/views/data/data_tree_state.mbt", max_lines: 20, },
    { path: "moui/views/data/data_display.mbt", max_lines: 150, },
    { path: "moui/views/data/data_pagination.mbt", max_lines: 75, },
    { path: "moui/views/data/data_selectable_list.mbt", max_lines: 195, },
    { path: "moui/views/data/data_selection_toolbar.mbt", max_lines: 120, },
    { path: "moui/views/data/data_avatar.mbt", max_lines: 95, },
    { path: "moui/views/data/data_tree.mbt", max_lines: 174, },
    { path: "moui/views/data/data_filter_bar.mbt", max_lines: 170, },
    {
      path: "moui/views/data/data_filter_column_visibility.mbt",
      max_lines: 175,
    },
    { path: "moui/views/data/data_table.mbt", max_lines: 70, },
    { path: "moui/views/data/data_table_header.mbt", max_lines: 40, },
    { path: "moui/views/data/data_table_rendering.mbt", max_lines: 154, },
    { path: "moui/views/data/data_grid_state.mbt", max_lines: 233, },
    { path: "moui/views/data/data_grid_viewport_state.mbt", max_lines: 136, },
    { path: "moui/views/data/data_grid_edit_state.mbt", max_lines: 102, },
    { path: "moui/views/data/data_incremental_state.mbt", max_lines: 71, },
    { path: "moui/views/data/data_grid_semantics.mbt", max_lines: 57, },
    { path: "moui/views/data/data_variable_list_metrics.mbt", max_lines: 489, },
    { path: "moui/views/data/data_variable_virtual_list.mbt", max_lines: 91, },
    { path: "moui/views/complex_data_test.mbt", max_lines: 198, },
    { path: "moui/runtime/complex_data_semantics_test.mbt", max_lines: 102, },
    {
      path: "examples/pdf_workbench/app/pdf_workbench_app_wbtest.mbt",
      max_lines: 25,
    },
    { path: "moui_skia_renderer/renderer_text.mbt", max_lines: 57, }, // stroke pass under fill
    { path: "moui_tests/skia_renderer_smoke/native/main.mbt", max_lines: 1887, },
    // 470 -> 479 (2026-10-14, TUI output path decision B): the opt-in
    // `set_semantics_frames_enabled` sits beside the `draw_frame` it steers.
    // 479 -> 485 (2026-11-10, ADR 0068): `new_program` accepts the optional
    // dev-only transient transport, restores it once after mount, and
    // `advance_time` flushes the debounced snapshot. Production behavior is
    // unchanged when no transport is supplied.
    // 485 -> 486 (2026-11-10, DevTools v1): `advance_time` also samples the
    // dev-only DevTools observer at the same frame boundary.
    // 486 -> 552 (0.10.0 host-facing text + overlay API): the three
    // `select_focused_text_all` / `place_focused_text_caret` /
    // `set_focused_text_selection` entry points sit beside the focused-text
    // dispatch they wrap; `pointer_position` and `set_host_overlay` are the two
    // facts the view-level context-menu fallback reads back from the runtime,
    // so they stay in the same host-facing cluster.
    // 552 -> 575 (2026-12-12, idle frames): `AppRuntime::needs_presentation`
    // is the shared dirty-since-present predicate the window-hosted and
    // embedded pumps consult before building a frame; it stays beside the
    // phase predicates it composes.
    // 575 -> 586 (2026-12-12, render error boundary):
    // `AppRuntime::draw_frame_checked` is the typed frame entry for CLI and
    // host sessions, and it stays beside the unchecked degradation entry it
    // mirrors.
    // 586 -> 612 (2026-12-13, animation timeline): the caller-owned driver
    // install/clear pair and its tri-state frame-budget contract live beside
    // the redraw callback and advance_time hooks they cooperate with.
    // 612 -> 644 (2026-12-25, ADR 0086): bind/unbind_animation_element sit
    // beside the timeline driver hooks they localize.
    { path: "moui/runtime/runtime.mbt", max_lines: 644, },
    { path: "moui/runtime/diagnostics.mbt", max_lines: 587, },
    {
      // 316 -> 318 (2026-12-02, agent describe): the inspector DTO carries the
      // app-authored semantic id and description already present on the
      // committed node, so the offline report can address targets without a
      // second tree.
      // 318 -> 322 (2026-12-25, ADR 0085): RuntimeDirtyStateSummary gains
      // `damage_area`, the summed rect area of the last damage region.
      path: "moui/runtime/diagnostics_inspector_types.mbt",
      max_lines: 322,
    },
    {
      // 1113 -> 1116 (2026-10-23, §4): `last_event_hit_path` documents that the
      // readout is not keyed by pointer id.
      // 1116 -> 1130 (2026-12-02, agent describe): the two new DTO fields get
      // the same public accessors every other SemanticsInspectorEntry field
      // already has; the offline report stays a projection of the committed
      // snapshot.
      // 1130 -> 1137 (2026-12-25, ADR 0085): the `damage_area` accessor
      // joins the other damage accessors on the same DTO.
      path: "moui/runtime/diagnostics_inspector_accessors.mbt",
      max_lines: 1137,
    },
    { path: "moui/runtime/program_runtime_diagnostics.mbt", max_lines: 292, },
    { path: "moui/runtime/program_runtime_effect_tasks.mbt", max_lines: 130, },
    { path: "moui/runtime/program_runtime_subscriptions.mbt", max_lines: 185, },
  ]
}
