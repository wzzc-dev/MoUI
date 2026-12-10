///|
#derive(Eq, Debug, ToJson)
pub(all) struct DesignTokenMapping {
  preset : @common.DesignPreset
  category : DesignTokenCategory
  layer : DesignTokenLayer
  official_token : String
  official_source : String
  moui_token : String
  status : DesignTokenStatus
  note : String
}

///|
pub extend DesignTokenMapping with Debug::{to_repr}

///|
pub extend DesignTokenMapping with Eq::{not_equal, equal}

///|
pub extend DesignTokenMapping with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct DesignSourceUsage {
  preset : @common.DesignPreset
  source_label : String
  source_url : String
  source_kind : String
  source_ref : String
  token_path : String
  golden_mapping_count : Int32
  source_status : DesignTokenStatus
  status : DesignTokenStatus
  note : String
}

///|
pub extend DesignSourceUsage with Debug::{to_repr}

///|
pub extend DesignSourceUsage with Eq::{not_equal, equal}

///|
pub extend DesignSourceUsage with ToJson::{to_json}

///|
pub fn golden_mappings(
  preset : @common.DesignPreset,
) -> Array[DesignTokenMapping] {
  match preset {
    Material => material_golden_mappings()
    Fluent => fluent_golden_mappings()
  }
}

///|
pub fn source_usage(preset : @common.DesignPreset) -> Array[DesignSourceUsage] {
  let usages : Array[DesignSourceUsage] = []
  let mappings = golden_mappings(preset)
  for source in sources(preset) {
    let mut count = 0
    for mapping in mappings {
      if mapping.official_source == source.url {
        count = count + 1
      }
    }
    usages.push(source_usage_entry(preset, source, count))
  }
  usages
}

///|
pub fn undeclared_golden_source_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  let sources = sources(preset)
  for mapping in golden_mappings(preset) {
    if !source_url_declared(mapping.official_source, sources) {
      count = count + 1
    }
  }
  count
}

///|
pub fn unused_official_source_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for usage in source_usage(preset) {
    if usage.golden_mapping_count == 0 &&
      (
        usage.source_kind == "official-source" ||
        usage.source_kind == "official-docs"
      ) {
      count = count + 1
    }
  }
  count
}

///|
pub fn has_golden_mapping(
  preset : @common.DesignPreset,
  official_token : String,
) -> Bool {
  golden_mappings(preset).any(item => item.official_token == official_token)
}

///|
pub fn golden_mapped_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for item in golden_mappings(preset) {
    if item.status == ThemeMapped ||
      item.status == ComponentMapped ||
      item.status == OfficialComplete {
      count = count + 1
    }
  }
  count
}

///|
pub fn golden_gap_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for item in golden_mappings(preset) {
    if item.status == NotMapped ||
      item.status == SourceMapped ||
      item.status == PreviewMapped {
      count = count + 1
    }
  }
  count
}

///|
pub fn golden_mapping_for(
  preset : @common.DesignPreset,
  official_token : String,
) -> DesignTokenMapping? {
  for item in golden_mappings(preset) {
    if item.official_token == official_token {
      return Some(item)
    }
  }
  None
}

///|
fn material_golden_mappings() -> Array[DesignTokenMapping] {
  let source = "https://material-web.dev/theming/material-theming/"
  [
    mapping(
      Material,
      Surface,
      SystemToken,
      "--md-sys-color-background",
      source,
      "DesignSemanticPalette.background",
      ThemeMapped,
      "Mapped to MoUI background semantic color.",
    ),
    mapping(
      Material,
      Color,
      SystemToken,
      "--md-sys-color-on-surface",
      source,
      "DesignSemanticPalette.foreground",
      ThemeMapped,
      "Mapped to MoUI foreground semantic color.",
    ),
    mapping(
      Material,
      Surface,
      SystemToken,
      "--md-sys-color-surface",
      source,
      "DesignSemanticPalette.surface",
      ThemeMapped,
      "Mapped to MoUI surface semantic color.",
    ),
    mapping(
      Material,
      Surface,
      SystemToken,
      "--md-sys-color-surface-variant",
      source,
      "DesignSemanticPalette.surface_variant",
      ThemeMapped,
      "Mapped to MoUI surface-variant semantic color.",
    ),
    mapping(
      Material,
      Color,
      SystemToken,
      "--md-sys-color-outline",
      source,
      "DesignSemanticPalette.outline",
      ThemeMapped,
      "Mapped to MoUI outline semantic color.",
    ),
    mapping(
      Material,
      Color,
      SystemToken,
      "--md-sys-color-on-surface-variant",
      source,
      "DesignSemanticPalette.muted",
      ThemeMapped,
      "Mapped to MoUI muted/on-surface-variant semantic color.",
    ),
    mapping(
      Material,
      Color,
      SystemToken,
      "--md-sys-color-primary",
      source,
      "DesignSemanticPalette.primary",
      ThemeMapped,
      "Mapped to MoUI primary semantic color.",
    ),
    mapping(
      Material,
      Color,
      SystemToken,
      "--md-sys-color-on-primary",
      source,
      "DesignSemanticPalette.primary_foreground",
      ThemeMapped,
      "Mapped to text/icon color used on primary surfaces.",
    ),
    mapping(
      Material,
      Color,
      SystemToken,
      "--md-sys-color-error",
      source,
      "DesignSemanticPalette.danger",
      ThemeMapped,
      "Mapped to MoUI danger semantic color; validation and feedback tokens derive from the semantic palette.",
    ),
    mapping(
      Material,
      Color,
      SystemToken,
      "--md-sys-color-scrim",
      source,
      "DesignSemanticPalette.scrim",
      ThemeMapped,
      "Mapped to MoUI scrim semantic color.",
    ),
    mapping(
      Material,
      Typography,
      SystemToken,
      "--md-sys-typescale-body-medium-size",
      source,
      "DesignTypographyTokens.body.size",
      ThemeMapped,
      "Mapped into MoUI body typography slot.",
    ),
    mapping(
      Material,
      Typography,
      SystemToken,
      "--md-sys-typescale-headline-small-size",
      source,
      "DesignTypographyTokens.title.size",
      ThemeMapped,
      "Mapped into MoUI title typography slot.",
    ),
    mapping(
      Material,
      Typography,
      SystemToken,
      "--md-sys-typescale-body-small-size",
      source,
      "DesignTypographyTokens.caption.size",
      ThemeMapped,
      "Mapped into MoUI caption typography slot.",
    ),
    mapping(
      Material,
      Typography,
      SystemToken,
      "--md-sys-typescale-label-large-size",
      source,
      "DesignTypographyTokens.control.size",
      ThemeMapped,
      "Mapped into MoUI control typography slot.",
    ),
    mapping(
      Material,
      Shape,
      SystemToken,
      "--md-sys-shape-corner-medium",
      source,
      "DesignRadiusTokens.md",
      ThemeMapped,
      "Mapped into MoUI medium radius slot.",
    ),
    mapping(
      Material,
      Elevation,
      SystemToken,
      "--md-sys-elevation-level1",
      source,
      "DesignElevationTokens.sm.offset.y",
      ThemeMapped,
      "Mapped into the neutral small elevation offset.",
    ),
    mapping(
      Material,
      Elevation,
      SystemToken,
      "--md-sys-elevation-level3",
      source,
      "DesignElevationTokens.md.offset.y",
      ThemeMapped,
      "Mapped into the representative neutral medium elevation offset; unrepresented Material elevation levels and tonal overlays remain adaptation gaps.",
    ),
    mapping(
      Material,
      Elevation,
      SystemToken,
      "--md-sys-elevation-level5",
      source,
      "DesignElevationTokens.lg.offset.y",
      ThemeMapped,
      "Mapped into the representative neutral large elevation offset; unrepresented Material elevation levels and tonal overlays remain adaptation gaps.",
    ),
    mapping(
      Material,
      Motion,
      SystemToken,
      "--md-sys-motion-duration-short4",
      source,
      "DesignMotionTokens.fast_ms",
      ThemeMapped,
      "Mapped to the neutral fast duration; other Material duration and easing tokens remain preview-family gaps.",
    ),
    mapping(
      Material,
      Motion,
      SystemToken,
      "--md-sys-motion-duration-medium2",
      source,
      "DesignMotionTokens.normal_ms",
      ThemeMapped,
      "Mapped to the neutral normal duration; other Material duration and easing tokens remain preview-family gaps.",
    ),
    mapping(
      Material,
      Motion,
      SystemToken,
      "--md-sys-motion-duration-medium4",
      source,
      "DesignMotionTokens.slow_ms",
      ThemeMapped,
      "Mapped to the neutral slow duration; other Material duration and easing tokens remain preview-family gaps.",
    ),
    mapping(
      Material,
      Motion,
      SystemToken,
      "--md-sys-motion-easing-standard",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; exact Material cubic-bezier parity remains an adaptation gap.",
    ),
    mapping(
      Material,
      Motion,
      SystemToken,
      "--md-sys-motion-*",
      source,
      "DesignMotionTokens.normal_ms",
      PreviewMapped,
      "Representative Material motion duration maps to MoUI normal duration; full motion-family coverage remains preview.",
    ),
    mapping(
      Material,
      ComponentStyle,
      ComponentToken,
      "--md-filled-button-container-color",
      source,
      "DesignComponentTokens.button.primary.background",
      ComponentMapped,
      "Mapped to primary button container token.",
    ),
    mapping(
      Material,
      ComponentStyle,
      ComponentToken,
      "--md-filled-button-label-text-color",
      source,
      "DesignComponentTokens.button.primary.foreground",
      ComponentMapped,
      "Mapped to primary button label token.",
    ),
    mapping(
      Material,
      StateLayer,
      ComponentToken,
      "--md-filled-button-pressed-state-layer-opacity",
      source,
      "DesignStateLayerTokens.pressed_alpha",
      ComponentMapped,
      "Mapped to shared state-layer pressed opacity.",
    ),
    mapping(
      Material,
      ComponentStyle,
      ComponentToken,
      "--md-linear-progress-active-indicator-color",
      source,
      "DesignComponentTokens.progress.foreground",
      ComponentMapped,
      "Mapped to the neutral progress active-indicator token.",
    ),
    mapping(
      Material,
      ComponentStyle,
      ComponentToken,
      "--md-menu-container-color",
      source,
      "DesignComponentTokens.picker.background",
      ComponentMapped,
      "Mapped to the neutral picker/date-picker container token.",
    ),
  ]
}

///|
fn fluent_golden_mappings() -> Array[DesignTokenMapping] {
  let source = "https://fluent2.microsoft.design/design-tokens"
  let component_source = "https://github.com/microsoft/fluentui/tree/master/packages/web-components"
  [
    mapping(
      Fluent,
      Color,
      AliasToken,
      "colorNeutralForeground1",
      source,
      "DesignSemanticPalette.foreground",
      ThemeMapped,
      "Mapped to foreground semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      AliasToken,
      "colorNeutralForeground3",
      source,
      "DesignSemanticPalette.muted",
      ThemeMapped,
      "Mapped to muted secondary foreground semantic color.",
    ),
    mapping(
      Fluent,
      Surface,
      AliasToken,
      "colorNeutralBackground1",
      source,
      "DesignSemanticPalette.background",
      ThemeMapped,
      "Mapped to app background.",
    ),
    mapping(
      Fluent,
      Surface,
      AliasToken,
      "colorNeutralBackground2",
      source,
      "DesignSemanticPalette.surface",
      ThemeMapped,
      "Mapped to the neutral surface semantic color.",
    ),
    mapping(
      Fluent,
      Surface,
      AliasToken,
      "colorNeutralBackground3",
      source,
      "DesignSemanticPalette.surface_variant",
      ThemeMapped,
      "Mapped to the neutral surface-variant semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      AliasToken,
      "colorNeutralStroke1",
      source,
      "DesignSemanticPalette.outline",
      ThemeMapped,
      "Mapped to outline semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      AliasToken,
      "colorBrandBackground",
      source,
      "DesignSemanticPalette.primary",
      ThemeMapped,
      "Mapped to primary semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      AliasToken,
      "colorNeutralForegroundOnBrand",
      source,
      "DesignSemanticPalette.primary_foreground",
      ThemeMapped,
      "Mapped to foreground color used on brand/primary backgrounds.",
    ),
    mapping(
      Fluent,
      Color,
      AliasToken,
      "colorBackgroundOverlay",
      source,
      "DesignSemanticPalette.scrim",
      ThemeMapped,
      "Mapped to scrim/overlay semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      AliasToken,
      "colorStrokeFocus2",
      source,
      "DesignSemanticPalette.focus",
      ThemeMapped,
      "Mapped to focus semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "red.primary",
      source,
      "DesignSemanticPalette.danger",
      ThemeMapped,
      "Mapped to danger semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "green.primary",
      source,
      "DesignSemanticPalette.success",
      ThemeMapped,
      "Mapped to success semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "lightGreen.primary",
      source,
      "DesignSemanticPalette.success",
      PreviewMapped,
      "Mapped to success semantic color; Fluent light-green primary differs from MoUI's current neutral success color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "cranberry.primary",
      source,
      "DesignSemanticPalette.danger",
      PreviewMapped,
      "Mapped to danger semantic color; Fluent cranberry primary differs from MoUI's current neutral danger color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "darkOrange.primary",
      source,
      "DesignSemanticPalette.warning",
      ThemeMapped,
      "Mapped to warning semantic color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "orange.primary",
      source,
      "DesignSemanticPalette.warning",
      PreviewMapped,
      "Mapped to warning semantic color; Fluent orange primary differs from MoUI's current neutral warning color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "yellow.primary",
      source,
      "DesignSemanticPalette.warning",
      PreviewMapped,
      "Mapped to warning semantic color; Fluent yellow primary differs from MoUI's current neutral warning color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "marigold.primary",
      source,
      "DesignSemanticPalette.warning",
      PreviewMapped,
      "Mapped to warning semantic color; Fluent marigold primary differs from MoUI's current neutral warning color.",
    ),
    mapping(
      Fluent,
      Color,
      ReferenceToken,
      "blue.primary",
      source,
      "DesignSemanticPalette.info",
      ThemeMapped,
      "Mapped to info semantic color.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeBase100",
      source,
      "DesignTypographyTokens.caption.size",
      PreviewMapped,
      "Collapsed into caption typography slot; Fluent 10px differs from MoUI's current 12px caption size.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeBase200",
      source,
      "DesignTypographyTokens.caption.size",
      ThemeMapped,
      "Mapped to caption typography slot.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeBase300",
      source,
      "DesignTypographyTokens.body.size",
      ThemeMapped,
      "Mapped to body typography slot.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeBase400",
      source,
      "DesignTypographyTokens.control.size",
      PreviewMapped,
      "Collapsed into control typography slot; Fluent 16px differs from MoUI's current 14px control size.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeBase500",
      source,
      "DesignTypographyTokens.title.size",
      PreviewMapped,
      "Mapped to title typography slot; Fluent 20px differs from MoUI's current 22px title size.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeBase600",
      source,
      "DesignTypographyTokens.title.size",
      PreviewMapped,
      "Collapsed into title typography slot; Fluent 24px differs from MoUI's current 22px title size.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeHero700",
      source,
      "DesignTypographyTokens.title.size",
      PreviewMapped,
      "Collapsed into title typography slot; Fluent hero sizes need a richer neutral type ramp.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeHero800",
      source,
      "DesignTypographyTokens.title.size",
      PreviewMapped,
      "Collapsed into title typography slot; Fluent hero sizes need a richer neutral type ramp.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeHero900",
      source,
      "DesignTypographyTokens.title.size",
      PreviewMapped,
      "Collapsed into title typography slot; Fluent hero sizes need a richer neutral type ramp.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontSizeHero1000",
      source,
      "DesignTypographyTokens.title.size",
      PreviewMapped,
      "Collapsed into title typography slot; Fluent hero sizes need a richer neutral type ramp.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightBase100",
      source,
      "DesignTypographyTokens.caption.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightBase200",
      source,
      "DesignTypographyTokens.caption.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightBase300",
      source,
      "DesignTypographyTokens.body.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightBase400",
      source,
      "DesignTypographyTokens.control.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightBase500",
      source,
      "DesignTypographyTokens.title.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightBase600",
      source,
      "DesignTypographyTokens.title.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightHero700",
      source,
      "DesignTypographyTokens.title.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightHero800",
      source,
      "DesignTypographyTokens.title.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightHero900",
      source,
      "DesignTypographyTokens.title.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "lineHeightHero1000",
      source,
      "DesignTypographyTokens.title.line_height",
      PreviewMapped,
      "Recorded as a preview line-height destination; neutral typography does not expose line-height yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontWeightRegular",
      source,
      "DesignTypographyTokens.body.weight",
      ThemeMapped,
      "Mapped to body typography weight.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontWeightMedium",
      source,
      "DesignTypographyTokens.control.weight",
      PreviewMapped,
      "Collapsed into control typography weight; Fluent 500 differs from MoUI's current 600 control weight.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontWeightSemibold",
      source,
      "DesignTypographyTokens.control.weight",
      ThemeMapped,
      "Mapped to control typography weight.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontWeightBold",
      source,
      "DesignTypographyTokens.title.weight",
      ThemeMapped,
      "Mapped to title typography weight.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontFamilyBase",
      source,
      "DesignTypographyTokens.body.families",
      PreviewMapped,
      "Recorded as a preview font-family destination; neutral Fluent tokens still default to system-ui.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontFamilyMonospace",
      source,
      "DesignTypographyTokens.control.families",
      PreviewMapped,
      "Collapsed into control font families; MoUI has no dedicated monospace typography slot yet.",
    ),
    mapping(
      Fluent,
      Typography,
      AliasToken,
      "fontFamilyNumeric",
      source,
      "DesignTypographyTokens.body.families",
      PreviewMapped,
      "Collapsed into body font families; MoUI has no dedicated numeric typography slot yet.",
    ),
    mapping(
      Fluent,
      ComponentStyle,
      AliasToken,
      "strokeWidthThin",
      source,
      "DesignComponentTokens.text_field.normal.border_width",
      ComponentMapped,
      "Mapped to neutral one-pixel text-field border width.",
    ),
    mapping(
      Fluent,
      ComponentStyle,
      AliasToken,
      "strokeWidthThick",
      source,
      "DesignComponentTokens.text_field.focused.border_width",
      ComponentMapped,
      "Mapped to neutral two-pixel focused text-field border width.",
    ),
    mapping(
      Fluent,
      ComponentStyle,
      AliasToken,
      "strokeWidthThicker",
      source,
      "DesignComponentTokens.text_field.focused.border_width",
      PreviewMapped,
      "Collapsed into focused text-field border width; Fluent 3px differs from MoUI's current 2px focused border.",
    ),
    mapping(
      Fluent,
      ComponentStyle,
      AliasToken,
      "strokeWidthThickest",
      source,
      "DesignComponentTokens.text_field.focused.border_width",
      PreviewMapped,
      "Collapsed into focused text-field border width; Fluent 4px differs from MoUI's current 2px focused border.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadiusNone",
      source,
      "DesignRadiusTokens.sm",
      PreviewMapped,
      "Mapped to the smallest neutral radius slot; Fluent none is 0px while MoUI currently uses 2px.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadiusMedium",
      source,
      "DesignRadiusTokens.md",
      ThemeMapped,
      "Mapped to medium radius slot.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadiusSmall",
      source,
      "DesignRadiusTokens.sm",
      ThemeMapped,
      "Mapped to small radius slot.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadiusLarge",
      source,
      "DesignRadiusTokens.lg",
      PreviewMapped,
      "Mapped to the neutral large radius slot; Fluent large is 6px while MoUI currently uses 8px.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadiusXLarge",
      source,
      "DesignRadiusTokens.lg",
      ThemeMapped,
      "Mapped to large radius slot.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadius2XLarge",
      source,
      "DesignRadiusTokens.lg",
      PreviewMapped,
      "Mapped to the neutral large radius slot; Fluent 2XL is 12px while MoUI currently uses 8px.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadius3XLarge",
      source,
      "DesignRadiusTokens.lg",
      PreviewMapped,
      "Mapped to the neutral large radius slot; Fluent 3XL is 16px while MoUI currently uses 8px.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadius4XLarge",
      source,
      "DesignRadiusTokens.pill",
      PreviewMapped,
      "Mapped to the neutral pill radius slot; Fluent 4XL is 24px while MoUI currently uses 999px.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadius5XLarge",
      source,
      "DesignRadiusTokens.pill",
      PreviewMapped,
      "Mapped to the neutral pill radius slot; Fluent 5XL is 32px while MoUI currently uses 999px.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadius6XLarge",
      source,
      "DesignRadiusTokens.pill",
      PreviewMapped,
      "Mapped to the neutral pill radius slot; Fluent 6XL is 40px while MoUI currently uses 999px.",
    ),
    mapping(
      Fluent,
      Shape,
      AliasToken,
      "borderRadiusCircular",
      source,
      "DesignRadiusTokens.pill",
      PreviewMapped,
      "Mapped to the neutral pill sentinel; Fluent circular radius is 10000px while MoUI currently uses 999px.",
    ),
    mapping(
      Fluent,
      ComponentStyle,
      ComponentToken,
      "colorCompoundBrandBackground",
      source,
      "DesignComponentTokens.button.primary.background",
      ComponentMapped,
      "Mapped to primary action background.",
    ),
    mapping(
      Fluent,
      StateLayer,
      AliasToken,
      "colorNeutralBackground1Hover",
      source,
      "DesignStateLayerTokens.hover_alpha",
      ComponentMapped,
      "Mapped as shared hover-state opacity.",
    ),
    mapping(
      Fluent,
      ComponentStyle,
      ComponentToken,
      "ProgressBar.indicator.backgroundColor",
      component_source,
      "DesignComponentTokens.progress.foreground",
      ComponentMapped,
      "Mapped from the Fluent progress-bar indicator background rule.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationUltraFast",
      source,
      "DesignMotionTokens.fast_ms",
      PreviewMapped,
      "Mapped to the neutral fast duration; Fluent ultra-fast is 50ms while MoUI currently uses 100ms.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationFaster",
      source,
      "DesignMotionTokens.fast_ms",
      ThemeMapped,
      "Mapped to the neutral fast duration.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationFast",
      source,
      "DesignMotionTokens.fast_ms",
      PreviewMapped,
      "Mapped to the neutral fast duration; Fluent fast is 150ms while MoUI currently uses 100ms.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationNormal",
      source,
      "DesignMotionTokens.normal_ms",
      ThemeMapped,
      "Mapped to the neutral normal duration; full Fluent duration and curve coverage remains a preview gap.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationGentle",
      source,
      "DesignMotionTokens.normal_ms",
      PreviewMapped,
      "Mapped to the neutral normal duration; Fluent gentle is 250ms while MoUI currently uses 200ms.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationSlow",
      source,
      "DesignMotionTokens.slow_ms",
      ThemeMapped,
      "Mapped to the neutral slow duration.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationSlower",
      source,
      "DesignMotionTokens.slow_ms",
      PreviewMapped,
      "Mapped to the neutral slow duration; Fluent slower is 400ms while MoUI currently uses 300ms.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "durationUltraSlow",
      source,
      "DesignMotionTokens.slow_ms",
      PreviewMapped,
      "Mapped to the neutral slow duration; Fluent ultra-slow is 500ms while MoUI currently uses 300ms.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalNone",
      source,
      "DesignSpacingTokens.xs",
      PreviewMapped,
      "Mapped to the smallest neutral spacing slot; Fluent none is 0px while MoUI currently uses 4px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalXXS",
      source,
      "DesignSpacingTokens.xs",
      PreviewMapped,
      "Mapped to the nearest neutral extra-small spacing slot; Fluent XXS is 2px while MoUI currently uses 4px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalM",
      source,
      "DesignSpacingTokens.md",
      ThemeMapped,
      "Mapped to the neutral medium spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalXS",
      source,
      "DesignSpacingTokens.xs",
      ThemeMapped,
      "Mapped to the neutral extra-small spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalSNudge",
      source,
      "DesignSpacingTokens.sm",
      PreviewMapped,
      "Mapped to the nearest neutral small spacing slot; Fluent small nudge is 6px while MoUI currently uses 8px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalS",
      source,
      "DesignSpacingTokens.sm",
      ThemeMapped,
      "Mapped to the neutral small spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalMNudge",
      source,
      "DesignSpacingTokens.md",
      PreviewMapped,
      "Mapped to the nearest neutral medium spacing slot; Fluent medium nudge is 10px while MoUI currently uses 12px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalL",
      source,
      "DesignSpacingTokens.lg",
      PreviewMapped,
      "Mapped to the neutral large spacing slot; Fluent large is 16px while MoUI currently uses 20px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalXL",
      source,
      "DesignSpacingTokens.lg",
      ThemeMapped,
      "Mapped to the neutral large spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalXXL",
      source,
      "DesignSpacingTokens.xl",
      PreviewMapped,
      "Mapped to the neutral extra-large spacing slot; Fluent XXL is 24px while MoUI currently uses 32px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingHorizontalXXXL",
      source,
      "DesignSpacingTokens.xl",
      ThemeMapped,
      "Mapped to the neutral extra-large spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalNone",
      source,
      "DesignSpacingTokens.xs",
      PreviewMapped,
      "Mapped to the smallest neutral spacing slot; Fluent vertical none is 0px while MoUI currently uses 4px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalXXS",
      source,
      "DesignSpacingTokens.xs",
      PreviewMapped,
      "Mapped to the nearest neutral extra-small spacing slot; Fluent vertical XXS is 2px while MoUI currently uses 4px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalXS",
      source,
      "DesignSpacingTokens.xs",
      ThemeMapped,
      "Mapped to the neutral extra-small spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalSNudge",
      source,
      "DesignSpacingTokens.sm",
      PreviewMapped,
      "Mapped to the nearest neutral small spacing slot; Fluent vertical small nudge is 6px while MoUI currently uses 8px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalS",
      source,
      "DesignSpacingTokens.sm",
      ThemeMapped,
      "Mapped to the neutral small spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalMNudge",
      source,
      "DesignSpacingTokens.md",
      PreviewMapped,
      "Mapped to the nearest neutral medium spacing slot; Fluent vertical medium nudge is 10px while MoUI currently uses 12px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalM",
      source,
      "DesignSpacingTokens.md",
      ThemeMapped,
      "Mapped to the neutral medium spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalL",
      source,
      "DesignSpacingTokens.lg",
      PreviewMapped,
      "Mapped to the neutral large spacing slot; Fluent vertical large is 16px while MoUI currently uses 20px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalXL",
      source,
      "DesignSpacingTokens.lg",
      ThemeMapped,
      "Mapped to the neutral large spacing slot.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalXXL",
      source,
      "DesignSpacingTokens.xl",
      PreviewMapped,
      "Mapped to the neutral extra-large spacing slot; Fluent vertical XXL is 24px while MoUI currently uses 32px.",
    ),
    mapping(
      Fluent,
      Spacing,
      AliasToken,
      "spacingVerticalXXXL",
      source,
      "DesignSpacingTokens.xl",
      ThemeMapped,
      "Mapped to the neutral extra-large spacing slot.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveAccelerateMax",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent maximum acceleration curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveAccelerateMid",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent medium acceleration curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveAccelerateMin",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent minimum acceleration curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveDecelerateMax",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent maximum deceleration curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveDecelerateMid",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent medium deceleration curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveDecelerateMin",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent minimum deceleration curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveEasyEaseMax",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent maximum easy-ease curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveEasyEase",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent cubic-bezier curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      Motion,
      AliasToken,
      "curveLinear",
      source,
      "DesignMotionTokens.easing",
      PreviewMapped,
      "Mapped to the neutral easing slot; the exact Fluent linear curve remains a preview adaptation.",
    ),
    mapping(
      Fluent,
      ComponentStyle,
      AliasToken,
      "colorNeutralBackground1",
      source,
      "DesignComponentTokens.picker.background",
      ComponentMapped,
      "Mapped to the neutral picker/date-picker background token.",
    ),
  ]
}

///|
fn mapping(
  preset : @common.DesignPreset,
  category : DesignTokenCategory,
  layer : DesignTokenLayer,
  official_token : String,
  official_source : String,
  moui_token : String,
  status : DesignTokenStatus,
  note : String,
) -> DesignTokenMapping {
  {
    preset,
    category,
    layer,
    official_token,
    official_source,
    moui_token,
    status,
    note,
  }
}

///|
fn source_usage_entry(
  preset : @common.DesignPreset,
  source : DesignSystemSource,
  count : Int32,
) -> DesignSourceUsage {
  let status = if count > 0 {
    if source.source_kind == "internal-token-contract" ||
      source.source_kind == "internal-component-adapter" {
      DesignTokenStatus::ThemeMapped
    } else {
      SourceMapped
    }
  } else {
    NotMapped
  }
  {
    preset,
    source_label: source.label,
    source_url: source.url,
    source_kind: source.source_kind,
    source_ref: source.source_ref,
    token_path: source.token_path,
    golden_mapping_count: count,
    source_status: source.status,
    status,
    note: if count > 0 {
      count.to_string() + " golden mappings cite this source."
    } else {
      "No golden mappings cite this source yet."
    },
  }
}

///|
fn source_url_declared(
  url : String,
  sources : Array[DesignSystemSource],
) -> Bool {
  sources.any(source => source.url == url)
}
