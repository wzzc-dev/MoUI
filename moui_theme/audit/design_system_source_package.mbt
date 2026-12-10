///|
#derive(Eq, Debug, ToJson)
pub(all) struct DesignSourcePackageRecord {
  preset : @common.DesignPreset
  package_name : String
  source_label : String
  source_url : String
  source_ref : String
  token_path : String
  snapshot_url : String
  package_path : String
  category : DesignTokenCategory
  layer : DesignTokenLayer
  tracked_path_count : Int32
  mapped_token_count : Int32
  imported_token_count : Int32
  status : DesignTokenStatus
  pending_gap : String
  note : String
}

///|
pub extend DesignSourcePackageRecord with Debug::{to_repr}

///|
pub extend DesignSourcePackageRecord with Eq::{not_equal, equal}

///|
pub extend DesignSourcePackageRecord with ToJson::{to_json}

///|
pub fn source_package_inventory(
  preset : @common.DesignPreset,
) -> Array[DesignSourcePackageRecord] {
  match preset {
    Material => material_source_package_inventory()
    Fluent => fluent_source_package_inventory()
  }
}

///|
pub fn source_package_inventory_count(preset : @common.DesignPreset) -> Int32 {
  source_package_inventory(preset).length()
}

///|
pub fn source_package_snapshot_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for item in source_package_inventory(preset) {
    if item.snapshot_url != "" {
      count = count + 1
    }
  }
  count
}

///|
pub fn source_package_snapshot_gap_count(
  preset : @common.DesignPreset,
) -> Int32 {
  let mut count = 0
  for item in source_package_inventory(preset) {
    if item.snapshot_url == "" {
      count = count + 1
    }
  }
  count
}

///|
pub fn source_package_imported_token_count(
  preset : @common.DesignPreset,
) -> Int32 {
  let mut count = 0
  for item in source_package_inventory(preset) {
    count = count + item.imported_token_count
  }
  count
}

///|
pub fn source_package_mapped_token_count(
  preset : @common.DesignPreset,
) -> Int32 {
  let mut count = 0
  for item in source_package_inventory(preset) {
    count = count + item.mapped_token_count
  }
  count
}

///|
pub fn source_package_import_gap_count(preset : @common.DesignPreset) -> Int32 {
  let mut count = 0
  for item in source_package_inventory(preset) {
    if item.imported_token_count == 0 ||
      item.status == NotMapped ||
      item.status == SourceMapped ||
      item.status == PreviewMapped {
      count = count + 1
    }
  }
  count
}

///|
fn material_source_package_inventory() -> Array[DesignSourcePackageRecord] {
  [
    source_package(
      Material,
      "Material system token SCSS",
      "tokens/_md-sys-*.scss",
      Color,
      SystemToken,
      tracked_path_count=6,
      mapped_token_count=13,
      imported_token_count=source_imported_token_count_for_package(
        Material,
        "tokens/_md-sys-*.scss",
      ),
      status=PreviewMapped,
      pending_gap="Generate full md.sys color, typescale, shape, elevation matrix, motion, and state token import.",
      note="Pinned package contains _md-sys-color, _md-sys-typescale, _md-sys-shape, _md-sys-elevation, _md-sys-motion, and _md-sys-state files.",
    ),
    source_package(
      Material,
      "Material reference palette SCSS",
      "tokens/versions/v0_192/_md-ref-palette.scss",
      Color,
      ReferenceToken,
      tracked_path_count=1,
      mapped_token_count=9,
      imported_token_count=source_imported_token_count_for_package(
        Material,
        "tokens/versions/v0_192/_md-ref-palette.scss",
      ),
      status=PreviewMapped,
      pending_gap="Generate the full md.ref palette import instead of the current semantic subset.",
      note="Pinned reference palette resolves Material light semantic color values used by the system color adapter.",
    ),
    source_package(
      Material,
      "Material component token SCSS",
      "tokens/_md-comp-*.scss",
      ComponentStyle,
      ComponentToken,
      tracked_path_count=35,
      mapped_token_count=5,
      imported_token_count=source_imported_token_count_for_package(
        Material,
        "tokens/_md-comp-*.scss",
      ),
      status=PreviewMapped,
      pending_gap="Generate full md.comp component token matrix from pinned SCSS sources.",
      note="Pinned package includes filled button, text field, linear progress, slider, menu, badge, and other component token files.",
    ),
  ]
}

///|
fn fluent_source_package_inventory() -> Array[DesignSourcePackageRecord] {
  [
    source_package(
      Fluent,
      "Fluent global tokens",
      "packages/tokens/src/global/*.ts",
      Color,
      ReferenceToken,
      tracked_path_count=11,
      mapped_token_count=90,
      imported_token_count=source_imported_token_count_for_package(
        Fluent,
        "packages/tokens/src/global/*.ts",
      ),
      status=PreviewMapped,
      pending_gap="Generate remaining Fluent global color palette imports, add neutral line-height/font-family/stroke-width scale parity, and close spacing/radius/motion/color adaptation differences.",
      note="Pinned package imports full global font, stroke-width, horizontal and vertical spacing, radius, duration, curve, and expanded status reference color tokens used by neutral or preview slots.",
    ),
    source_package(
      Fluent,
      "Fluent alias tokens",
      "packages/tokens/src/alias/*.ts",
      Color,
      AliasToken,
      tracked_path_count=8,
      mapped_token_count=12,
      imported_token_count=source_imported_token_count_for_package(
        Fluent,
        "packages/tokens/src/alias/*.ts",
      ),
      status=PreviewMapped,
      pending_gap="Generate Fluent light, dark, high-contrast, and brand alias token imports.",
      note="Pinned package contains light, dark, high-contrast, Teams color, focus stroke, overlay, and font-family alias sources.",
    ),
    source_package(
      Fluent,
      "Fluent theme token sets",
      "packages/tokens/src/themes/**",
      SchemeVariant,
      SystemToken,
      tracked_path_count=3,
      mapped_token_count=1,
      imported_token_count=source_imported_token_count_for_package(
        Fluent,
        "packages/tokens/src/themes/**",
      ),
      status=PreviewMapped,
      pending_gap="Generate exact Fluent web and Teams theme token set imports.",
      note="Pinned package exposes theme token sets under web and Teams theme directories.",
    ),
    source_package(
      Fluent,
      "Fluent web component progress styles",
      "packages/web-components/src/progress-bar/*.ts",
      ComponentStyle,
      ComponentToken,
      tracked_path_count=11,
      mapped_token_count=1,
      imported_token_count=source_imported_token_count_for_package(
        Fluent,
        "packages/web-components/src/progress-bar/*.ts",
      ),
      status=PreviewMapped,
      pending_gap="Generate Fluent web component style imports across component packages.",
      note="Pinned package contains the progress-bar indicator background rule used by the neutral progress foreground token.",
    ),
  ]
}

///|
fn source_package(
  preset : @common.DesignPreset,
  package_name : String,
  package_path : String,
  category : DesignTokenCategory,
  layer : DesignTokenLayer,
  tracked_path_count~ : Int32,
  mapped_token_count~ : Int32,
  imported_token_count~ : Int32,
  status~ : DesignTokenStatus,
  pending_gap~ : String,
  note~ : String,
) -> DesignSourcePackageRecord {
  let source = source_package_lock_for(preset, package_path)
  {
    preset,
    package_name,
    source_label: source.source_label,
    source_url: source.source_url,
    source_ref: source.source_ref,
    token_path: source.token_path,
    snapshot_url: source.snapshot_url,
    package_path,
    category,
    layer,
    tracked_path_count,
    mapped_token_count,
    imported_token_count,
    status,
    pending_gap,
    note,
  }
}

///|
fn source_package_lock_for(
  preset : @common.DesignPreset,
  package_path : String,
) -> DesignSourceLockRecord {
  for item in source_lock_report(preset) {
    if item.token_path != "" && package_path.contains(item.token_path) {
      return item
    }
  }
  for item in source_lock_report(preset) {
    if item.source_kind == "official-source" {
      return item
    }
  }
  {
    preset,
    source_label: "",
    source_url: "",
    source_kind: "",
    source_ref: "",
    token_path: "",
    snapshot_url: "",
    ref_kind: MissingRef,
    declared_lock: false,
    stable_lock: false,
    status: NotMapped,
    note: "No package source lock is available.",
  }
}
