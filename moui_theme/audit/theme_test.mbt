///|
test "design presets preserve scheme and expose distinct tokens" {
  let material = @common.preset(Material)
  let fluent = @common.preset(Fluent)
  assert_true(material.scheme == Light)
  assert_true(fluent.scheme == Light)
  assert_true(material.palette.primary != fluent.palette.primary)
  assert_true(material.radius_scale.md != fluent.radius_scale.md)
}

///|
test "design presets support dark variants" {
  let light = @common.DesignPreset::Material.theme()
  let dark = @common.DesignPreset::Material.theme(scheme=Dark)
  assert_true(light.scheme == Light)
  assert_true(dark.scheme == Dark)
  assert_true(light.palette.background != dark.palette.background)
  assert_true(light.palette.primary != dark.palette.primary)
}

///|
test "custom theme can override selected token groups" {
  let accent = @core.Color::rgba(r=0.86, g=0.18, b=0.42)
  let base = @common.DesignPreset::Material.theme()
  let palette = {
    ..base.palette,
    primary: accent,
    danger: @core.Color::rgba(r=0.92, g=0.18, b=0.28),
  }
  let spacing_scale = { ..base.spacing_scale, sm: 14.0, }
  let radius_scale = { ..base.radius_scale, md: 10.0, }
  let customized = @common.custom(
    base~,
    palette~,
    radius_scale~,
    spacing_scale~,
  )
  assert_true(customized.palette.primary == accent)
  inspect(customized.radius_scale.md, content="10")
  inspect(customized.spacing_scale.sm, content="14")
  assert_true(customized.palette.background == base.palette.background)
  assert_true(
    customized.palette.danger == @core.Color::rgba(r=0.92, g=0.18, b=0.28),
  )
}

///|
test "official design presets expose source mapped manifests" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let manifest = @audit.manifest(preset)
    assert_true(manifest.sources.length() >= 3)
    assert_false(manifest.is_official_complete())
    assert_true(manifest.official_source_count() >= 1)
    assert_true(
      manifest.source_lock_count() == manifest.official_source_count(),
    )
    assert_true(manifest.has_official_source_locks())
    assert_true(
      @audit.source_lock_report(preset).length() == manifest.sources.length(),
    )
    assert_true(@audit.source_lock_quality_gap_count(preset) > 0)
    assert_true(@audit.stable_source_lock_count(preset) >= 1)
    assert_true(@audit.moving_source_ref_count(preset) > 0)
    assert_false(@audit.has_stable_source_locks(preset))
    assert_true(manifest.has_token_category(Color))
    assert_true(manifest.has_token_category(Typography))
    assert_true(manifest.has_token_category(ComponentStyle))
    assert_true(manifest.has_variant(SchemeLight))
    assert_true(manifest.has_variant(SchemeDark))
    assert_true(manifest.has_variant(SchemeHighContrast))
    assert_true(manifest.has_component("Button"))
    assert_true(manifest.has_component("TextField"))
    assert_true(manifest.has_component("Feedback"))
    assert_true(manifest.has_component("Badge"))
    assert_true(manifest.has_component("FormValidation"))
  }
}

///|
test "source lock reports distinguish declared locks from stable snapshots" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let records = @audit.source_lock_report(preset)
    let stable = @audit.stable_source_lock_count(preset)
    assert_true(records.length() == @audit.sources(preset).length())
    assert_true(
      @audit.source_lock_quality_gap_count(preset) == records.length() - stable,
    )
    assert_true(stable >= 1)
    assert_true(@audit.source_snapshot_url_count(preset) == stable)
    assert_true(@audit.source_snapshot_url_gap_count(preset) == 0)
    assert_true(
      @audit.moving_source_ref_count(preset) == records.length() - stable,
    )
    assert_false(@audit.has_stable_source_locks(preset))
    assert_true(
      records.any(item => {
        item.ref_kind == StableSnapshotRef &&
        item.stable_lock &&
        item.token_path != "" &&
        item.snapshot_url.contains(item.source_ref) &&
        item.snapshot_url.contains(item.token_path)
      }),
    )
    assert_true(records.any(item => item.ref_kind == LiveDocumentationRef))
    assert_false(records.any(item => item.ref_kind == MovingBranchRef))
    for item in records {
      assert_true(item.declared_lock)
      assert_true(item.status == SourceMapped)
      if item.ref_kind == StableSnapshotRef {
        assert_true(item.stable_lock)
        assert_true(item.snapshot_url != "")
        assert_true(item.note.contains("stable lock"))
      } else {
        assert_false(item.stable_lock)
        assert_true(item.snapshot_url == "")
        assert_true(
          item.note.contains("moving branch") ||
          item.note.contains("live documentation"),
        )
      }
    }
  }
}

///|
test "source package inventories expose pinned package import gaps" {
  for preset in [@common.DesignPreset::Material, Fluent] {
    let rows = @audit.source_package_inventory(preset)
    assert_true(rows.length() >= 2)
    assert_true(@audit.source_package_inventory_count(preset) == rows.length())
    assert_true(@audit.source_package_snapshot_count(preset) == rows.length())
    assert_true(@audit.source_package_snapshot_gap_count(preset) == 0)
    assert_true(@audit.source_package_mapped_token_count(preset) > 0)
    assert_true(@audit.source_package_imported_token_count(preset) > 0)
    assert_true(
      @audit.source_package_imported_token_count(preset) ==
      @audit.source_imported_token_count(preset),
    )
    assert_true(@audit.source_package_import_gap_count(preset) == rows.length())
    assert_true(rows.any(item => item.imported_token_count > 0))
    for item in rows {
      assert_true(item.source_ref != "")
      assert_true(item.snapshot_url.contains(item.source_ref))
      assert_true(item.snapshot_url.contains(item.token_path))
      assert_true(item.package_path != "")
      assert_true(item.tracked_path_count > 0)
      assert_true(item.pending_gap != "none")
      assert_true(item.status == PreviewMapped)
    }
  }
  let material_system = @audit.source_package_inventory(Material)[0]
  assert_true(material_system.package_path.contains("_md-sys"))
  assert_true(material_system.mapped_token_count == 13)
  assert_true(
    @audit.source_package_inventory(Material).any(item => {
      item.package_path == "tokens/versions/v0_192/_md-ref-palette.scss" &&
      item.imported_token_count == 9
    }),
  )
  assert_true(
    @audit.source_package_inventory(Material).any(item => {
      item.package_path == "tokens/_md-comp-*.scss" &&
      item.mapped_token_count == 5 &&
      item.imported_token_count == 5
    }),
  )
  let fluent_global = @audit.source_package_inventory(Fluent)[0]
  assert_true(fluent_global.package_path.contains("src/global"))
  assert_true(fluent_global.mapped_token_count == 90)
  assert_true(fluent_global.imported_token_count == 90)
  assert_true(
    @audit.source_package_inventory(Fluent).any(item => {
      item.package_path == "packages/tokens/src/alias/*.ts" &&
      item.mapped_token_count == 12 &&
      item.imported_token_count == 15
    }),
  )
  assert_true(
    @audit.source_package_inventory(Fluent).any(item => {
      item.package_path == "packages/tokens/src/themes/**" &&
      item.mapped_token_count == 1 &&
      item.imported_token_count == 0
    }),
  )
  assert_true(
    @audit.source_package_inventory(Fluent).any(item => {
      item.package_path == "packages/web-components/src/progress-bar/*.ts" &&
      item.mapped_token_count == 1 &&
      item.imported_token_count == 1
    }),
  )
}

///|
