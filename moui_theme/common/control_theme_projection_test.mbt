///|
/// Branded control tokens are a projection, not ambient environment state.
/// `to_theme()` returns only `@core.Theme`: controls resolve the neutral
/// minimal control set unless the caller projects a branded set through
/// `core_themes()` and passes the result as `style=`. This pins the contract
/// documented in `docs/visual-theme-system.md`; adding ambient installation
/// must change this test and those docs together.
test "branded control tokens stay opt-in" {
  let tokens = @common.DesignPreset::Fluent.tokens(scheme=Light)
  let branded = tokens.components.core_themes(tokens.scheme)
  let theme = tokens.to_theme()
  let neutral = @views.minimal_control_theme_set(theme)
  assert_true(
    branded.text_field.appearance == @views.TextFieldAppearance::Underline,
  )
  assert_true(
    neutral.text_field.appearance == @views.TextFieldAppearance::Outline,
  )
  assert_true(branded.text_field.appearance != neutral.text_field.appearance)
}
