///|
#derive(Eq, Debug, ToJson)
pub(all) enum DesignAdaptationKind {
  DirectRoleMapping
  CollapsedRoleMatrix
  Approximation
  PendingOfficialImport
  UnsupportedOfficialFeature
  CustomizableOverride
}

///|
pub extend DesignAdaptationKind with Debug::{to_repr}

///|
pub extend DesignAdaptationKind with Eq::{not_equal, equal}

///|
pub extend DesignAdaptationKind with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct DesignAdaptationRecord {
  preset : @common.DesignPreset
  kind : DesignAdaptationKind
  category : DesignTokenCategory
  official_scope : String
  official_source : String
  source_declared : Bool
  source_label : String
  source_kind : String
  source_ref : String
  token_path : String
  source_locked : Bool
  moui_surface : String
  status : DesignTokenStatus
  difference : String
  remaining_gap : String
}

///|
pub extend DesignAdaptationRecord with Debug::{to_repr}

///|
pub extend DesignAdaptationRecord with Eq::{not_equal, equal}

///|
pub extend DesignAdaptationRecord with ToJson::{to_json}

///|
pub fn DesignAdaptationKind::label(preset : DesignAdaptationKind) -> String {
  match preset {
    DirectRoleMapping => "direct role mapping"
    CollapsedRoleMatrix => "collapsed role matrix"
    Approximation => "approximation"
    PendingOfficialImport => "pending official import"
    UnsupportedOfficialFeature => "unsupported official feature"
    CustomizableOverride => "customizable override"
  }
}

///|
pub fn adaptation_report(
  preset : @common.DesignPreset,
) -> Array[DesignAdaptationRecord] {
  match preset {
    Material => material_adaptation_report()
    Fluent => fluent_adaptation_report()
  }
}

///|
pub fn adaptation_report_for(
  preset : @common.DesignPreset,
  official_scope : String,
) -> DesignAdaptationRecord? {
  for item in adaptation_report(preset) {
    if item.official_scope == official_scope {
      return Some(item)
    }
  }
  None
}

///|
pub fn adaptation_record_count(preset : @common.DesignPreset) -> Int32 {
  adaptation_report(preset).length()
}

///|
pub fn aligned_adaptation_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for item in adaptation_report(preset) {
    if item.status == ThemeMapped ||
      item.status == ComponentMapped ||
      item.status == OfficialComplete {
      count = count + 1
    }
  }
  count
}

///|
pub fn adaptation_gap_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for item in adaptation_report(preset) {
    if item.status == NotMapped ||
      item.status == SourceMapped ||
      item.status == PreviewMapped {
      count = count + 1
    }
  }
  count
}

///|
pub fn adaptation_source_lock_gap_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for item in adaptation_report(preset) {
    if !item.source_declared || !item.source_locked {
      count = count + 1
    }
  }
  count
}

///|
pub fn undeclared_adaptation_source_count(
  preset : @common.DesignPreset,
) -> Int32 {
  let mut count = 0
  for item in adaptation_report(preset) {
    if !item.source_declared {
      count = count + 1
    }
  }
  count
}

///|
fn material_adaptation_report() -> Array[DesignAdaptationRecord] {
  let source = "https://material-web.dev/theming/material-theming/"
  [
    adaptation(
      Material,
      CollapsedRoleMatrix,
      Color,
      "Material sys color roles",
      source,
      "DesignSemanticPalette + @core.ColorPalette",
      PreviewMapped,
      "Primary, on-primary, and error roles map into MoUI semantic slots; the full secondary, tertiary, inverse, and surface-container matrix is collapsed.",
      "Generated Material scheme import and full role matrix are pending.",
    ),
    adaptation(
      Material,
      PendingOfficialImport,
      Color,
      "Material dynamic color generation",
      source,
      "DesignPreset::tokens",
      SourceMapped,
      "MoUI exposes static Material preview tokens rather than generating a full scheme from a seed color.",
      "Seed-color generation and source-locked generated token import are pending.",
    ),
    adaptation(
      Material,
      CollapsedRoleMatrix,
      Typography,
      "Material type scale",
      source,
      "DesignTypographyTokens",
      PreviewMapped,
      "MoUI collapses the Material type scale into body, title, caption, and control slots.",
      "Complete display/headline/title/body/label token import is pending.",
    ),
    adaptation(
      Material,
      Approximation,
      Elevation,
      "Material tonal elevation",
      source,
      "DesignElevationTokens",
      PreviewMapped,
      "MoUI approximates elevation with shadows and surface colors.",
      "Tonal elevation overlays and level-specific Material roles are pending.",
    ),
    adaptation(
      Material,
      DirectRoleMapping,
      StateLayer,
      "Material state-layer opacity",
      source,
      "DesignStateLayerTokens",
      ComponentMapped,
      "Shared hover, focus, pressed, dragged, selected, and disabled opacity slots exist.",
      "Component-specific state-layer matrices are pending.",
    ),
    adaptation(
      Material,
      CollapsedRoleMatrix,
      ComponentStyle,
      "Material component tokens",
      source,
      "DesignComponentTokens",
      ComponentMapped,
      "Representative button, input, progress, picker, feedback, badge, and validation tokens map to neutral component styles.",
      "The full Material component token matrix is pending.",
    ),
    adaptation(
      Material,
      CustomizableOverride,
      Customization,
      "Material theme customization",
      source,
      "@common.custom_tokens",
      ThemeMapped,
      "Users can inherit Material preview tokens and override token groups.",
      "Material-specific builders for generated schemes are pending.",
    ),
  ]
}

///|
fn fluent_adaptation_report() -> Array[DesignAdaptationRecord] {
  let source = "https://fluent2.microsoft.design/design-tokens"
  [
    adaptation(
      Fluent,
      CollapsedRoleMatrix,
      Color,
      "Fluent global and alias color tokens",
      source,
      "DesignSemanticPalette + @core.ColorPalette",
      PreviewMapped,
      "MoUI maps core foreground, background, brand, and status aliases into semantic slots.",
      "Complete global/alias color role import is pending.",
    ),
    adaptation(
      Fluent,
      DirectRoleMapping,
      SchemeVariant,
      "Fluent light/dark/high contrast themes",
      source,
      "DesignSchemeVariant",
      ThemeMapped,
      "Light, dark, high-contrast, and system-aware variants are represented.",
      "Exact Fluent generated theme token sets are pending.",
    ),
    adaptation(
      Fluent,
      CollapsedRoleMatrix,
      Typography,
      "Fluent type ramp",
      source,
      "DesignTypographyTokens",
      PreviewMapped,
      "MoUI source-imports the full Fluent global font file, but collapses the type ramp into body, title, caption, and control slots.",
      "Dedicated neutral line-height, font-family, and expanded type-ramp slots are pending.",
    ),
    adaptation(
      Fluent,
      CollapsedRoleMatrix,
      Spacing,
      "Fluent spacing scales",
      source,
      "DesignSpacingTokens",
      PreviewMapped,
      "MoUI imports the full Fluent horizontal and vertical spacing aliases, but collapses axis, none, nudge, and extended values into five neutral spacing slots.",
      "Exact axis-specific, nudge, and extended neutral spacing slots are pending.",
    ),
    adaptation(
      Fluent,
      CollapsedRoleMatrix,
      Shape,
      "Fluent border radius scale",
      source,
      "DesignRadiusTokens",
      PreviewMapped,
      "MoUI imports the full Fluent global border-radius scale, but collapses none, large, 2XL-6XL, and circular values into four neutral radius slots.",
      "Exact zero, extended radius, and circular sentinel parity are pending.",
    ),
    adaptation(
      Fluent,
      Approximation,
      Elevation,
      "Fluent shadow and stroke depth",
      source,
      "DesignElevationTokens",
      PreviewMapped,
      "MoUI imports Fluent global stroke widths into neutral component border-width slots and still approximates depth through neutral shadow slots and outline colors.",
      "Complete Fluent shadow/depth import and richer neutral stroke-width scale parity are pending.",
    ),
    adaptation(
      Fluent,
      Approximation,
      Motion,
      "Fluent duration and curve tokens",
      source,
      "DesignMotionTokens",
      PreviewMapped,
      "Fluent duration and curve rows are source-imported, but MoUI collapses them into three duration slots and one neutral easing slot.",
      "A richer neutral motion curve model is pending.",
    ),
    adaptation(
      Fluent,
      CollapsedRoleMatrix,
      ComponentStyle,
      "Fluent component tokens",
      source,
      "DesignComponentTokens",
      ComponentMapped,
      "Compound brand, progress, picker, feedback, badge, and validation mappings target neutral component styles.",
      "The complete Fluent component token matrix is pending.",
    ),
    adaptation(
      Fluent,
      CustomizableOverride,
      Customization,
      "Fluent brand customization",
      source,
      "@common.custom_tokens",
      ThemeMapped,
      "Users can inherit Fluent preview tokens and override semantic, component, and motion token groups.",
      "Fluent-specific brand-ramp generation is pending.",
    ),
  ]
}

///|
fn adaptation(
  preset : @common.DesignPreset,
  kind : DesignAdaptationKind,
  category : DesignTokenCategory,
  official_scope : String,
  official_source : String,
  moui_surface : String,
  status : DesignTokenStatus,
  difference : String,
  remaining_gap : String,
) -> DesignAdaptationRecord {
  let source = adaptation_source_for_url(preset, official_source)
  let (
    source_declared,
    source_label,
    source_kind,
    source_ref,
    token_path,
    source_locked,
  ) = match source {
    Some(source) =>
      (
        true,
        source.label,
        source.source_kind,
        source.source_ref,
        source.token_path,
        adaptation_source_locked(source),
      )
    None => (false, "", "", "", "", false)
  }
  {
    preset,
    kind,
    category,
    official_scope,
    official_source,
    source_declared,
    source_label,
    source_kind,
    source_ref,
    token_path,
    source_locked,
    moui_surface,
    status,
    difference,
    remaining_gap,
  }
}

///|
fn adaptation_source_for_url(
  preset : @common.DesignPreset,
  url : String,
) -> DesignSystemSource? {
  for source in sources(preset) {
    if source.url == url {
      return Some(source)
    }
  }
  None
}

///|
fn adaptation_source_locked(source : DesignSystemSource) -> Bool {
  if source.status == NotMapped || source.source_ref == "" {
    false
  } else if source.source_kind == "official-source" ||
    source.source_kind == "internal-token-contract" ||
    source.source_kind == "internal-component-adapter" {
    source.token_path != ""
  } else {
    true
  }
}
