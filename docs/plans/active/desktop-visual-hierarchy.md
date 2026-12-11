# Plan: Desktop Visual Hierarchy

- **Status**: active
- **Last reviewed**: 2026-12-11 — created this session from the UI visual
  audit; A1 (`letter_spacing`) had already landed under
  [text-tracking-wiring](text-tracking-wiring.md).
- **Goal**: close the "declared but not connected" gaps the audit named:
  flat light surfaces, semantic colors used as large fills, a weight ladder
  that collapses onto one instance, badges that ignore their text, a selected
  segment that competes with the primary action, and an oversized header
  control.
- **Non-goals**: stacked shadows (paint model change), Sun/Web parity for
  OpenType features, per-preset tracking values, extending `ColorPalette` with
  `success/warning/info` container roles.

## Findings that shaped the slice

1. **A2 (`setHeight`) must not be added.** `text_apply_line_height`
   (`moui/views/text/text.mbt:202`) already re-flows each line box onto
   `FontSpec.line_height`, so the declared 1.45× body leading is live.
   `TextStyle::setHeight` in the Skia stub would double it. A2 is satisfied by
   the views layer; the audit's premise is corrected rather than implemented.
2. **B1 must cover all three Desktop palette branches.** `resolve_preset_theme`
   (`moui/core/theme_resolver.mbt:96`) reaches `ColorPalette::desktop` only
   when the app pins no seed *and* the host reports no accent; the seed and
   host-accent branches call `from_seed` directly. Overriding only
   `ColorPalette::desktop` would drop layering on macOS, which does report an
   accent. The Desktop neutrals therefore live in one helper that all three
   branches call; Minimal keeps `from_seed`'s defaults untouched.
3. **B2 cannot use `*_container` roles.** `ColorPalette` derives containers for
   primary/secondary/tertiary/error only — there is no `success_container`,
   `warning_container` or `info_container`. Badge tones mirror the derivation
   rule locally (`lerp(surface, 0.84)` fill plus a `darken`/`lighten` on-color)
   and record that mirror, instead of growing the core palette.
4. **C1 repeats the change `button` already had.** `docs/design-metrics.md`
   states "Buttons hug their content horizontally; the old fixed 100×40 default
   is gone". `badge`'s `width~ : Double = 72.0` is the same leftover; making it
   `width? : Double` keeps every `width=` call site compiling.
5. **C2 has the token already.** `ButtonVariant::Tonal`
   (`ButtonStyle::tonal`, `moui/views/style/control_style.mbt:371`) is exactly
   the surface-tinted fill plus primary text pair; the active segment only needs
   to use it instead of `Primary`.
6. **`window` needs no change.** `window/**/*.mbt` contains no
   `TypographyScale`, `ControlThemeSet`, `BadgeTheme`, `ColorPalette`,
   `palette.surface`, `typography`, `badge` or `letter_spacing` reference, and
   every touch point here is `moui/core`, `moui/views`, `moui_skia*` or
   `examples/gallery`. No submodule bump, no `window` release, and no
   "re-verify against a new window version" step.

## Work

1. **B1 — light surface layering (Desktop only).** One `desktop_palette`
   helper feeds `ColorPalette::desktop` and the resolver's seed/accent
   branches. Light neutrals move one step deeper than Minimal's: page `1.00`,
   surface `0.969`, surface variant `0.945`, outline `0.878`, so a raised
   container reads as a solid panel instead of a hairline box. Dark is
   unchanged (it already separates at 8.6%).
2. **B3 — four-step weight ladder.** Desktop type weights become
   `700 / 600 / 600 / 500 / 400 / 500 / 400 / 600`
   (display → headline → title → subtitle → body → label → caption →
   overline). 550 and 650 are gone: real text faces expose 400/500/600/700, so
   the odd values snapped onto a neighbour and flattened the hierarchy.
3. **B2 — badge tone pairs.** `ControlThemeSet.badge.{accent,success,warning,
   danger}` switch from a saturated fill with white text to a container tint
   with an on-container foreground and a hairline border. The raw hue survives
   in the text, which is what the audit asked for ("原色只留给小圆点和文字").
4. **C1 — badges hug their text.** `badge` / `status_badge` take
   `width? : Double`; the default `72.0` goes away, the label is measured by
   the layout, and horizontal padding becomes its own token (`BadgeTheme.
   padding_x`, 8) so a hugging label does not sit flush against the edge. The
   pill radius stays, matching `tag`/`chip`.
5. **C2 — tonal selected segment.** `segmented_control` paints the active
   segment with `Tonal` instead of `Primary`, so it no longer competes with the
   filled primary button next to it.
6. **D1 — header weight back to the title.** The gallery header uses
   `SegmentedControlSize::Compact` (32 px) at a narrow width instead of the
   320×40 block.
7. **A3 — `tnum` (deferred, not attempted).** `FontSpec.features` already reaches the text
   system (`moui/views/text/text_font_features_wbtest.mbt`); what is missing is
   renderer consumption. `TextStyle::addFontFeature` exists in the packaged
   header, and `SkShaper::shape` has a `Feature*` overload over the trivial run
   iterators, so the plumbing is feasible — but it stays inert under the
   prebuilt stub archive in the same way the paragraph tracking fix does.
   Verified feasible, then deferred: unlike A1's `setLetterSpacing` (which
   lives inside the stub TU), features have to arrive through the extern, and a
   new extern cannot link against the pinned prebuilt archive. Recorded in
   `design-metrics.md` Known gaps until `moui-skia-stub-release.yml`
   republishes the asset.

## Acceptance
- [x] Desktop light palette separates page/surface/variant/outline in every
      branch (no seed, app seed, host accent), and Minimal is untouched.
- [x] Desktop weights are drawn from `{400, 500, 600, 700}` only, and
      `docs/design-metrics.md` plus `theme_desktop_test.mbt` match.
- [x] Badge tones are tinted, not saturated, with AA contrast on the tint.
- [x] `badge` hugs its label; no default width remains; call sites keep
      compiling without edits.
- [x] The active segment is tonal; the primary button stays the only filled
      block in the header.
- [x] `moon test moui/core --target native`, `moon test moui/views --target
      native`, `moon test examples/gallery/app --target native` and
      `sh scripts/check.sh --profile pr` pass.
- [x] Static guards pass: `validate-api-surface`, `validate-visual-tokens`
      (ratchet lowered, not raised), `validate-doc-budget`,
      `validate-guidance-consistency`.

## Decision log
| Date | Decision |
|------|----------|
| 2026-12-11 | A2 dropped as already satisfied; not adding `TextStyle::setHeight`. |
| 2026-12-11 | B2 derives container tints locally instead of extending `ColorPalette`. |
| 2026-12-11 | `window` untouched: no reference to these tokens or controls exists there. |
| 2026-12-11 | C1 keeps the pill radius (`min(height / 2, radius.pill)`) and adds `BadgeTheme.padding_x` / `DesignBadgeTokens.padding_x` instead of a magic inset. |
| 2026-12-11 | A3 deferred rather than half-landed: a feature must reach the shaper before glyph positions exist, so it needs a new extern parameter, which cannot link against the pinned prebuilt stub archive. Recorded in `design-metrics.md` Known gaps. |

## Progress
| Date | Note |
|------|------|
| 2026-12-11 | Plan created from the audit; code not started. |
| 2026-12-11 | B1/B3 landed in `moui/core` (+ resolver, Desktop tests) and docs. |
| 2026-12-11 | B2 landed as container tints in `control_theme_set.mbt`; `BadgeTheme.padding_x` and `DesignBadgeTokens.padding_x` added, addon + sickle literals updated. |
| 2026-12-11 | C1/C2 landed in `feedback_badge.mbt` and `choice_segmented.mbt`; D1 moved the gallery header to `Compact` × 180 and fixed the stale 650 weights in the type specimen. |
| 2026-12-11 | `pr` profile green (`MoUI pr checks passed.`); committed visual evidence regenerated (`gallery-{light,dark}.png`, website WebP, `text_field`/`slider` control previews) and both `--check` freshness gates pass. `moon test moui_tests/golden` and `scripts/visual-control-matrix.mjs` also pass. |
