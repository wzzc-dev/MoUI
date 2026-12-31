# Design Metrics

> Single source for the default control and surface metrics. The numbers here are the contract: `moui/core/theme_desktop_test.mbt`, `moui/views/style/control_theme_set_test.mbt`, and `moui/views/button/button_test.mbt` assert them, and the gallery screenshots are judged against them. Change a number here only together with the tests and an ADR note.

Related: [visual-theme-system.md](visual-theme-system.md), [button-styling-guide.md](button-styling-guide.md), [plans/done/visual-quality.md](plans/done/visual-quality.md), ADR 0071 (Desktop preset).

## Where metrics live

| Layer | Owner | Contents |
|---|---|---|
| `Theme.palette` / `typography` / `radius_scale` / `shadow_scale` / `motion` / **`layout_scale`** | `moui/core` | Neutral, size-only tokens. `layout_scale` carries control height, row height and container padding — no colors, no variant vocabulary. |
| `ControlThemeSet` | `moui/views` | Per-control style tokens (colors, borders, radii) resolved from the theme. Elevation and surface padding read the theme scales, so a preset moves them without a second token set. |
| Constructor defaults | `moui/views` | Only sizes a caller can reasonably override (`width`, explicit `height`, card `padding`). A zero/omitted size means "use `layout_scale`". |

Density (`ThemeSpec.density`) multiplies spacing and layout metrics:
`Compact` ×0.82, `Standard` ×1.0, `Comfortable` ×1.18.

## Type scale

`Minimal` (existing default, unchanged from 0.6.x) and `Desktop` (new opt-in preset). Each tier is a `FontSpec` (size / weight / line height); `FontSpec` also carries optional `letter_spacing` and OpenType `features` (tag → value). The desktop tier sets line heights today; tracking stays unset because no preset defines a value yet, while Skia, Sun, and Web all apply it (see [Known gaps](#known-gaps)).

| Role | Minimal | Desktop | Use |
|---|---|---|---|
| display | 38 / 600 | 32 / 700 | page hero numbers, empty-state art |
| headline | 27 / 600 | 24 / 600 | page/section headline |
| title | 21 / 600 | 18 / 600 | card/panel title |
| subtitle | 18 / 600 | 15 / 500 | secondary title |
| body | 16 / 400 | 14 / 400 | default copy |
| label | 16 / 600 | 13 / 500 | buttons, tabs, form labels |
| control | = label | = label | control text |
| caption | 13 / 400 | 12 / 400 | metadata, status bar |
| overline | 11 / 600 | 11 / 600 | eyebrows, table headers |

Desktop draws every weight from the four instances text faces actually ship
(`400 / 500 / 600 / 700`); nominal values such as 550 or 650 snap onto a
neighbour and flatten the ladder, which is why display and headline used to
read as one weight. Hierarchy comes from size plus instance: display is the only
700, headline/title/overline share 600 at three sizes, subtitle and label sit on
500, and body/caption stay at 400.

Desktop line heights: display 35.8, headline 28.8, title 23.4, subtitle/body 20.3 (1.45× for body), label 16.9, caption 16.2, overline 14.3. `FontSpec` carries an optional `line_height`; the read-only `text` view re-flows line boxes onto it (provider leading stays the fallback when unset), so prose gets 1.45× without touching text providers.

## Radii

| Token | Minimal | Desktop |
|---|---|---|
| sm | 4 | 4 |
| md | 6 | 8 |
| lg | 8 | 12 |
| pill | 999 | 999 |

`md` carries controls and inputs; `lg` carries cards, popovers and dialogs.

## Layout metrics (`Theme.layout_scale`)

| Field | Minimal | Desktop | Consumers |
|---|---|---|---|
| `control_height` | 40 | 32 | `button`, `text_field` (when no explicit height) |
| `control_padding_x` | 16 | 12 | `button` horizontal padding and icon gap |
| `row_height` | 34 | 30 | `sidebar` rows |
| `card_padding` | 24 | 16 | `card` / raised `container` |
| `overlay_padding` | 12 | 8 | popover/menu panel padding, sidebar inset |
| `dialog_padding` | 16 | 20 | `dialog` panel padding |

Buttons hug their content horizontally; the old fixed 100×40 default is gone.
An explicit `width`/`height` still wins.

## Elevation (`Theme.shadow_scale`)

| Tier | Minimal | Desktop (light) |
|---|---|---|
| sm | 0 0 0 @3% | 0 1 2 @5% |
| md | 0 2 8 @6% | 0 8 24 −6 @10% |
| lg | 0 2 16 @8.4% | 0 12 32 −8 @18% |

Desktop dark uses 28/38/52% alphas. Cards take `sm`, popovers `md`, dialogs
`lg`. The paint model carries one shadow per layer, so a tier is one tuned
shadow rather than a stacked pair; stacked elevation is a follow-up.

## State layers

`ControlThemeSet.button.state_layer` tints with `palette.foreground`, not the
brand color, so hover/pressed on ghost buttons and list rows stays neutral.
Selected rows still read through a heavier alpha and the control's own token.

| State | Light alpha | Dark alpha |
|---|---|---|
| hover | 0.06 | 0.06 of near-white foreground |
| focus | 0.10 | 0.10 |
| pressed | 0.10 | 0.10 |
| dragged | 0.14 | 0.14 |
| selected | 0.10 | 0.10 |
| disabled | 0.38 | 0.38 |

Focus is a visible state layer today; a dedicated 2 px accent ring that does
not change border width is a V2 item (it needs a paint-side inset stroke).

## Accent

Desktop's palette uses a brand accent in place of Minimal's monochrome
primary. The fallback is chosen for AA contrast at 13 px control text:

| Scheme | Accent | On-accent | Contrast |
|---|---|---|---|
| Light | `#1D6FE0` | white | 4.77:1 |
| Dark | `#60A5FA` | near-black | 6.38:1 |

On macOS the host reports the system accent (`NSColor.controlAccentColor`) as
`AccentColorChanged(0xAARRGGBB)`: once at startup and again whenever
`NSSystemColorsDidChangeNotification` fires. `HostRuntimeDriver` stores it in
`Environment.system_accent`. The resolver picks the palette in this order:

1. `ThemeSpec.seed` — an app-pinned accent always wins.
2. `Environment.system_accent` on the `Desktop` preset — the OS accent drives
   the palette (accent, tonal rows, focus ring).
3. The Desktop fallback table above.
4. Minimal ignores both; it stays monochrome.

Hosts without an accent service (Windows, Linux, Web) leave `system_accent`
empty and land on the fallback, so behavior there is unchanged. The value is
kept as an environment input instead of being written into `ThemeSpec`, which
keeps theme specs reproducible and lets a spec pinned by an app ignore the OS.

## Modern preview

`moui_theme/modern` is an opt-in addon preview, not a default preset. It keeps the `ThemeSpec` pipeline and overrides reusable `@core.Theme` tokens from the Astryx neutral ramp: light accent `#0064E0`, background `#F1F4F7`, surface white, primary text `#0A1317`, secondary text `#445564`, outline `#05365919`; dark accent `#0171E3`, background `#111112`, surface `#1F1F22`, popover `#28292C`, primary text `#DFE2E5`, secondary text `#B0B5BB`. Control-specific helpers carry the darker input border `#878D95` / `#666A70`, emphasized border `#CCD3DB` / `#494D53`, muted and neutral fills, disabled text, and pale error-muted fills.
Typography is display 42/600/52, headline 20/600/28, body 14/400/20, label and control 14/500/20, caption 12/400/16; radii are 6/10/12 with a 28 px page radius. Density changes layout while keeping the same type: compact 28/28/10/6/8, standard 32/32/12/8/12, comfortable 36/36/16/10/16 (control height, row height, card padding, overlay padding, dialog padding). The preview uses a compact site header, centered “Browse the library” hero, primary/secondary actions, a hero divider, and nine catalog categories in a responsive 300 px-minimum card grid with 12 px gaps. Cards are white on the cool body background, with a muted specimen stage above a compact left-aligned caption; buttons, inputs, segmented controls, tabs, cards, overlays, tables, progress, sliders, and tooltips are live specimens.

Astryx is a visual, token, and interaction reference only: no Astryx or JavaScript dependency is added, no component source is copied, shadcn is not mixed in, and this is not official Astryx parity. Cards use the palette outline hairline while inputs use the explicit control-border token, so the two neutral tiers coexist without changing built-in adapters.

Enable with `moon run examples/gallery/macos_skia --target native -- --modern` (add `--dark`, `--compact`, or `--comfortable`). Pass `--preview` to `moui_tests/gallery_screenshots` or run `node scripts/generate-modern-theme-preview.mjs` for ignored A/B evidence; defaults, scaffold, Showcase, and committed gallery images stay unchanged. Rollback removes `moui_theme/modern`, the preview wiring/dependency, the screenshot script, and this section; no core change is required.

The preview also exposed a Skia shadow-path defect: `saveLayer` with a `MaskFilter` produced an unblurred, offset slab on the locked prebuild. `moui_skia_renderer` now draws soft shadows through a blurred `ImageFilter`, with a native pixel test pinning the falloff outside the source rect. Desktop and Modern both consume that renderer path.

## Frame background

The runtime clears each frame to the root view's scoped theme background (`theme.palette.background`), falling back to the runtime environment's theme when the root does not scope one. A root view that paints no background still lands on the theme backdrop: `.theme(dark_theme())` on the root keeps dark themes from showing a white page, and the offscreen gallery screenshots render the runtime's commands unchanged. Frames stay transparent when a platform view owns the surface.

## Surface layering

Desktop's light neutrals run *upward* on the card tier so a raised container
reads as a panel lifted off a quieter page, not a grey hole punched into white:

| Token | Light value | Role |
|---|---|---|
| `background` | 0.969 | page |
| `surface` | 1.000 | cards, raised containers, inputs |
| `surface_variant` | 0.937 | track fills, neutral badge, hover wash, `subtle` fill |
| `outline` | 0.580 | hairline border, 3.03:1 against `surface` |

`outline` is the hairline tier, not a divider: `0.580` is the channel value that
clears WCAG's 3:1 non-text target against the white surface (`L = 0.296`,
`1.05 / 0.346 = 3.03`). Separators and card edges take `outline_variant`
(`outline.lerp(surface, 0.55)` = 0.811), so a card can be bounded without every
rule turning into a 3:1 line.

The ramp is applied by one `desktop_palette` helper
(`moui/core/theme.mbt`), which both `ColorPalette::desktop` and the resolver's
seed / host-accent branches call — otherwise panels would flatten on macOS,
which always reports an accent. Dark already separates (`0.090` page against
`0.145` surface, `0.290` outline) and is deliberately unchanged: the audit never
sampled a dark ramp. Minimal keeps its `0.984 / 0.957 / 0.898` ramp; the
white-card one is Desktop-only.

## Badge metrics

Badges hug their label. `badge` / `status_badge` take `width? : Double` with no
default — the old `72.0` stretched an empty box — and the horizontal inset is
its own token, `BadgeTheme.padding_x` (8), against `padding` (3) vertically on
a 24 px pill whose radius is `min(height / 2, radius.pill)`. `tag` and `chip`
already hug; badges now match them.

Tone fills are containers, not raw hues: `tone.lerp(surface, 0.84)` as the
fill, `tone.lerp(surface, 0.55)` as the 1 px hairline, and the on-color is
`darken(0.30)` in light and `lighten(0.35)` in dark. The hue therefore survives
in the text and the border instead of flooding a 24 px block, which is what the
audit asked for. `ColorPalette` has no `success/warning/info` container roles,
so the derivation is mirrored locally in `control_theme_set.mbt` rather than
extending the core palette; `DesignBadgeTokens` carries the same `padding_x`
so addons keep the hugging contract.

## Motion

`Theme.motion` carries `fast 120 / normal 180 / slow 280 ms` with
`EaseInOut`. Reduced motion zeroes all three in the resolver.

Every interactive control in the state matrix animates hover/press through the
shared `pressable_transition` slot: button background, text-field border,
checkbox/radio/toggle row overlay, slider halo. The duration is `fast_ms`
capped at **150 ms**, and reduced motion snaps to the terminal color. Controls
read `environment.reduced_motion` even when their theme is pinned, because
`Environment::with_theme_spec` now keeps `reduced_motion`/`accessibility_contrast`
in sync with the spec.

## Validation

```sh
moon test moui/core --target native
moon test moui/views --target native
node scripts/visual-control-matrix.mjs
node scripts/generate-control-previews.mjs --check
node scripts/generate-gallery-screenshots.mjs --check
node scripts/generate-icon-set.mjs --check
```

- `moui/core/theme_desktop_test.mbt` — preset numbers, density, seed,
  contrast, reduced motion, accent on-color, host-accent precedence over the
  Desktop fallback (and Minimal ignoring it).
- `moui/apphost/host_runtime_driver_test.mbt` — an
  `Event::AccentColorChanged` dispatch rebuilds `Environment.system_accent`.
- `moui/views/style/control_theme_set_test.mbt` — control tokens derive from
  the theme; Minimal metrics unchanged.
- `moui/views/button/button_test.mbt` — control height follows
  `layout_scale`; explicit height wins; default hugs.
- `moui_tests/visual_matrix` + `scripts/visual-control-matrix.mjs` — every
  interactive control at default/hover/pressed/focused/disabled × light/dark;
  an expected state that paints like the resting state fails as
  `missing_states`.
- `scripts/generate-control-previews.mjs --check` — the committed
  Skia-rendered `docs/assets/controls/*.png` sheets still match the matrix
  pixels (hosts without Skia skip this comparison).
- `scripts/generate-gallery-screenshots.mjs --check` — the committed
  README/homepage `gallery-{light,dark}.png` still match an offscreen render
  of `examples/gallery` at 1080×820 (hosts without Skia skip).

## Material defaults

`material(width, height)` defaults: `blur_radius` 16, `corner_radius` 12,
`tint` = theme `surface` at 65% alpha. Skia blurs the painted backdrop inside
the rounded clip; the external Sun CPU raster lab blurs it through a rounded
mask with a rounded tint fill (rectangular path at `corner_radius <= 0`); Sun Metal
has no native backdrop read and hands exact-name `backdrop-blur` frames to a one-shot CPU
companion; Web/WGPU/TUI paint the tint. Native macOS `NSVisualEffectView` is declared in
the platform readiness declaration but not implemented yet. `scroll_edge` defaults to a 24 DIP fade from the theme background to transparent.

## Known gaps

1. **Letter-spacing / OpenType features** — tokens and declaration plumbing
   exist; no preset sets a tracking value yet. Sun applies tracking in its text
   layout; Skia applies it to shaped glyph runs and Web to WebGPU glyph runs
   plus the Canvas2D fallback, all as `(glyph count - 1)` gaps. Skia also
   forwards the value to SkParagraph for wrapped text, `text_field` and
   `text_area`; a stub build measured `n` spacings there instead of `n - 1`
   (`"ABC"` at 16 px, 4 px tracking: 32.898438 → 44.898438), so those lines
   carry one extra trailing gap in reported width. That path only takes effect
   once `moui-skia-stub-release.yml` republishes the stub asset. Line height is
   applied once by the `text` view re-flow. OpenType features now reach the
   source-built Skia HarfBuzz glyph run through the extended shaping ABI, and
   both Web hosts apply them through CSS `fontFeatureSettings`; the pinned
   prebuilt Skia stub ignores the trailing feature arguments, so features have
   no effect there until it is republished. Paragraph text
   (`Paragraph::layout_utf8`) remains follow-up work in both native and Web
   paths, and the WebGPU atlas still rasterizes per cluster, which limits
   cross-cluster ligature substitution.
2. **Stacked shadows** — `ShadowStyle` is one layer; double shadows wait on
   the paint model.
3. **System accent on other hosts** — macOS reads `controlAccentColor`;
   Windows (DWM) and Linux (portal `accent-color`) fall back to the preset.
4. **Icons** — 24×24 built-ins, `icon_svg`, and `lucide_icon` (vendored
   103-icon subset, ISC); `sf_symbol_icon` bridges names to that set. Native
   Apple artwork (per-weight SF Symbols via AppKit) remains open.
