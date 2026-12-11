# Plan: Desktop Layout and Contrast

- **Status**: active
- **Last reviewed**: 2026-12-11 — created from the second visual audit, which
  sampled the committed gallery screenshots and the runtime's placed frames
  instead of eyeballing declarations.
- **Goal**: fix the things that make the default Desktop surface read as flat
  and uneven at once — a light neutral ramp whose card is darker than its page
  (so a raised container reads as a grey hole), controls and cards that pin
  boxes wider than their content (so a pill or a form floats inside its box),
  and a screenshot pipeline whose frames came from a text estimator (so the
  committed images showed an indent the host never painted).
- **Non-goals**: stacked shadows (one shadow per layer stays), new palette
  roles (`success_container`, `warning_container`, `info_container`), WCAG AA
  text-contrast retuning (body text already passes; the audit is about
  hairlines and surfaces), and external Sun lab/Web parity.

## Findings that shaped the slice

1. **The ragged column was a headless-pipeline defect, not an alignment
   default.** `moui_tests/gallery_screenshots` ran the program on the runtime's
   `TextSystem::fallback()`, an estimator, while `moui_skia_renderer` painted
   the real shaped run: every typography frame started at `x = 32` yet the ink
   started at 34 / 87 / 55 / 60 / 97.5 / 63.5 CSS px, because `TextCenter`
   centers Skia's run inside the estimator's box. Pointing the tool at
   `skia_text_system()` — the renderer's own system, the same source behind
   `renderer.text_system()` — makes frame and ink agree, and the re-render shows
   all six rows flush at the content origin. So the committed screenshots were
   reporting a defect the real host never had, and `text`'s `TextCenter` default
   stays: `Text::layout` is content-sized, so it only bites when a caller pins a
   wider box on purpose.
2. **The divider is not merely painted thin — it is placed 1×1.**
   `Divider::layout` (`moui/views/divider/divider.mbt:29`) fills
   `constraints.max.width`, and scroll content is measured unbounded, so the
   node reports `1 × 1` and a `CrossStart` parent places it at that size. The
   paint code cannot recover a width it never got. The page column therefore
   switches to `CrossAlign::Stretch`, which hands children the column width;
   `divider` keeps working unchanged everywhere a parent already stretches.
3. **Fixed boxes are why tags look wrong.** `chip`/`tag` hard-code
   112 / 96 × 32 / 28 with a `width - 18` label box, so a four-character tag
   paints a mostly empty pill. They also squared their border: `.border()` reads
   only the ambient `corner_radius` style (`moui/core/modifier_paint.mbt:190`),
   so a stroke on a `container(corner_radius=…)` painted square corners over a
   rounded fill. `chip`/`tag` now paint fill and stroke from one `container_box`
   rect, and `View::border` takes an optional `radius` (mirroring
   `View::shadow`) so the `.border()` sites that sit on rounded panels — dialog,
   toast, banner, progress, file import, validation summary, nav chip — follow
   their surface instead of squaring it.
4. **The light ramp is inverted.** `desktop_palette` sets page `1.000` and card
   `0.969`, i.e. the raised surface is darker than its background; dark mode
   already separates the right way (23 vs 37). `SurfaceStyle::raised`
   (`moui/views/style/control_style.mbt:275`) additionally hard-codes
   `shadow: None` while `ControlThemeSet.surface.raised_shadow` exists, so the
   declared elevation never reaches a card border.
5. **`outline` at `0.878` is below any usable hairline contrast.** WCAG's 3:1
   non-text target needs a channel value of about `0.58` against a white
   surface (`L = 0.296`, `(1.05 / 0.346) = 3.03`). The ramp therefore splits
   the tiers instead of raising one number: `outline = 0.58` for control and
   input borders, and the derived `outline_variant` (`outline.lerp(surface,
   0.55)`, `moui/core/theme.mbt:337`) lands at `0.81` for separators and card
   edges.
6. **Disabled and Tonal are the same swatch.** Sampled from the screenshot,
   the disabled fill `(218, 231, 250)` and the tonal fill `(221, 231, 245)`
   differ by 1–6 per channel while both carry primary-hued text, so "off"
   reads as "on". Disabled moves to a neutral `surface_variant` fill with
   `muted` text and a hairline border; Tonal keeps its tint and darkens its
   foreground for real separation. `ghost` and `subtle` are byte-identical
   token sets today, which makes two declared variants look like one.

## Work

1. **A1 — the screenshot tool measures what it paints.** `gallery_screenshots`
   runs every shot on `skia_text_system()`, so the committed images match the
   frames the runtime places. The `text` align default is left alone; call sites
   that center inside a pinned box keep doing so explicitly.
2. **A2 — chips and tags hug, and a border follows its fill's radius.**
   `chip`, `tag`, `filter_chip` and `choice_chip` take `width? : Double` (no
   default). The label is measured by the layout, the pill is `container_box` +
   `frame(height=…)`, and the border goes through `container_box` so fill and
   stroke share one radius. `View::border` gains `radius? : Double`: omitted, it
   keeps reading the ambient `corner_radius`; supplied, the stroke rounds to that
   radius whatever the modifier order, and the radius joins the declaration key.
   Every rounded face that draws a border — dialog shell (`lg`) and alert (`lg`),
   input group shell (`md`), disclosure (`md`), file import (`md`), feedback
   panel/status/progress (`style.radius`), form validation, and the nav chip
   (one shared `chip_radius = 6.0`) — passes the radius its own fill uses, so no
   square border sits on a rounded fill. Faces that are square by design (data
   table, tree row, menu commands, selectable list) stay square and keep the
   ambient default.
3. **A3 — the page column stretches.** The gallery's root column uses
   `align=Stretch`, so sections, cards and the divider share the page width
   (the divider's placed frame goes from `1 × 1` to the full 976 px).
4. **A4 — card content starts at the card's content origin.** `ContainerBox`
   centres its child in the extent it was placed into, so a card pinned to
   `width=976` pushed its whole form 175 px to the right. `container_box`,
   `container` and `card` take `fill~ : Bool = false`: off, they keep centring;
   on, the child gets the box's whole placed rect and is re-measured into it, so
   content lands on the padding line. On a hugging axis that rect already equals
   the child's own extent, so fill only moves content where the parent settled
   the size — the box never borrows a viewport bound on the other axis. The
   gallery's form section is `card(…, fill=true)`.
5. **B1 — light ramp right way up.** Desktop light becomes page `0.969`,
   surface `1.000`, variant `0.937`, outline `0.58`. Dark is left byte-identical:
   its ramp already separates the right way and no sample justifies moving it.
   The seed and host-accent branches inherit the same helper, so macOS keeps it.
6. **B2 — raised surfaces lift.** `SurfaceStyle::raised` paints
   `ControlThemeSet.surface.raised_shadow` and draws its edge with
   `outline_variant` instead of `outline`.
7. **B3 — states separate.** Disabled buttons/inputs go neutral,
   `ButtonVariant::Tonal` deepens its foreground, and `subtle` takes a resting
   fill so it no longer duplicates `ghost`.
8. **C1 — stat cards hug.** `stat_card` drops its fixed 180 × 116 box and
   fixed 22/34/22 row heights; a neutral tone value uses `foreground` instead
   of the accent hue.
9. **C2 — a real switch.** New `switch` control in `moui/views/checkbox` as a
   concrete `@core.ViewNode` (`@core.View::from_node`, no new core enum
   variant): 36 × 20 track, 16 px thumb, 2 px inset, primary when on and
   `surface_variant` when off, with `Switch` semantics. `toggle` delegates to
   it.

## Acceptance
- [x] The gallery form card's content starts at the card's content origin, no
      section paints a square border on a rounded fill, and the divider spans
      the page width.
- [x] Committed screenshots come from `skia_text_system()`, so the typography
      rows measure what they paint; `moon test moui/views --target native` and
      `moon test examples/gallery/app --target native` pass.
- [x] `switch` is exported through `views.mbt`, its generated interface and
      declarations are refreshed, and `docs/view-catalog.md` lists it.
- [x] Chips and tags report content-sized frames; `tag(..., width=…)` call
      sites still compile unchanged.
- [x] `View::border` rounds to a supplied radius, falls back to the ambient
      `corner_radius` when omitted, and records the radius in its declaration
      key; no rounded face paints a square border.
- [x] `fill=true` container boxes hand the child their whole placed rect and
      mark the frames tight, so the child re-wraps into it; a box that hugs on
      an axis is unchanged; the gallery form card's content lands on the padding
      line without a pinned width.
- [x] Desktop light separates page/surface/variant/outline in every branch
      (no seed, app seed, host accent) with card lighter than page, and
      Minimal is untouched.
- [x] `docs/design-metrics.md` and `moui/core/theme_desktop_test.mbt` carry the
      new ramp and ratios; `control_theme_set_test.mbt` covers the disabled and
      tonal split.
- [x] `moon test moui/core`, `moon test moui/views`, `moon test moui/theme/*`,
      `moon test examples/gallery/app`, `moon test moui_tests/golden` pass.
- [x] `sh scripts/check.sh --profile pr` ends with `MoUI pr checks passed.`,
      and the committed screenshots are regenerated with both freshness gates
      green.

## Decision log
| Date | Decision |
|------|----------|
| 2026-12-11 | Retired the "change `text`'s align default" remedy: re-rendering the gallery with `skia_text_system()` removed the indent, so the defect lived in the screenshot pipeline's estimator, not in the default. |
| 2026-12-11 | `ContainerBox` keeps centring its child by default — changing that is a silent semantic change to every container and chip. `container_box`/`container`/`card` take `fill~ = false`, and when set the child receives the box's placed rect and `child_frames_tight`, so the gallery's form section lands on the padding line without pinning a width. |
| 2026-12-11 | Dark scheme is not retuned in this batch: the suggested `outline 0.42` was never sampled, and dark already separates page from surface. |
| 2026-12-11 | Divider stays a paint-time `outline_variant` fill; the parents stretch instead of the divider guessing an unbounded width. |
| 2026-12-11 | Chip/tag border goes through `container_box`, because fill and stroke then share one radius by construction. `View::border` separately gains `radius?` for the faces whose fill comes from `.background()`: the ambient fallback cannot serve them, since a `.corner_radius()` written after `.border()` never reaches the stroke. |
| 2026-12-11 | `outline = 0.58` is justified by the luminance ratio (3.03:1 against white), not by taste; `outline_variant` stays derived. |
| 2026-12-11 | Disabled becomes neutral rather than "primary at low alpha", because that is what made it indistinguishable from Tonal. The label stays at full `foreground`: `.disabled(true)` already wraps the subtree in `PushOpacity(0.42)`, so fading the token too measured 1.5:1 against its own pill. |

## Progress
| Date | Note |
|------|------|
| 2026-12-11 | Plan created from the screenshot + placed-frame audit. |
| 2026-12-11 | Screenshot tool wired to `skia_text_system()`; gallery page column switched to `Stretch`, divider verified at 976 CSS px. Disabled label re-measured at 0.62 grey after the veil was accounted for. |
| 2026-12-11 | `switch`'s thumb reads `surface` (light) / `on_surface` (dark) instead of a hard-coded white, so the visual-token ratchet stays at zero raw colors in that file; light pixels are unchanged. The ratchet baseline itself dropped 37 → 32 because this batch moved the button/field colors into tokens. |
| 2026-12-11 | `toggle` is now a leaf switch: the old `toggle wraps a checkbox` assertions in `checkbox_test.mbt`, `choice_semantics_test.mbt` (checkbox and controls copies) were rewritten to assert `Switch` role, `Checked`, and zero children. Raised containers now emit two shadow passes before the fill, so `container_test.mbt` asserts four commands. |
| 2026-12-11 | `views.switch`/`switch_control` are additive public API: `checks/api-freeze.json` records the approval against `docs/releases/0.11.0.md`, where the switch, content-sized controls, and the light ramp are documented. |
| 2026-12-11 | `sh scripts/check.sh --profile pr` ended with `MoUI pr checks passed.` after the raw-color, API-freeze, and generated-report gates were satisfied.
| 2026-12-11 | `View::border` takes `radius?`; the nine rounded faces that draw a border pass their fill's radius, and `modifier_test.mbt` covers both resolution paths plus the declaration key.
| 2026-12-11 | `container_box`/`container`/`card` carry `fill~`; the gallery form section dropped its pinned width in favour of `fill=true`. `checks/viewnode-declarations.json` adds the flag to `ContainerBox`'s layout channel, so the declaration key still covers every layout input, and `container_fill_wbtest.mbt` covers filled, hugging and default-centring boxes. An earlier attempt filled the padding box instead and stretched the card to the viewport: a bounded height is not an inherited one, so fill now hands the rect from the placed frame only. Re-measured off the regenerated image: form content starts at 52 CSS px (page 32 + card 20) and the card's own height is 167.5 CSS px, so the sections below stay on the first screen. |
