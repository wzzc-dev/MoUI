# Plan: Modern theme preview

- **Status**: active
- **Goal**: Add an opt-in Modern addon in `moui_theme/modern` and a gallery A/B preview for Desktop/Modern, light/dark, and three densities.
- **Non-goals**: Change framework defaults, `moui new`, Showcase, or official screenshots; copy Astryx source; add a JS dependency.
- **Acceptance**: Modern tokens, contrast, focus, semantics, preview coverage, ignored artifacts, docs, and validation evidence are all closed without changing defaults.
- **Decision**: Use an addon rather than widening the frozen core `ThemePreset` API; Astryx is a visual/token/interaction reference only.
- **Progress**: Implemented from `origin/main` at `0647ae7db0f1eb090cb6cbddb88f08198b1d6c48`; theme, visual, and static validation passed; artifacts generated under ignored `artifacts/modern-theme-preview/`. Review feedback closed the Actions-row overflow and retuned Modern to Astryx's cool neutral ramp and 6/10/12/28 radii. The owner then rejected the dashboard composition, so the preview was reconceived as a component catalog: centered hero and divider, nine requested categories in a responsive 300 px-minimum card grid, live specimens above compact left-aligned captions, and a gray catalog canvas behind white cards. Tests now pin category order, control coverage, density metrics, caption completeness at all densities, card-grid gaps, and the old-dashboard copy's absence. The Skia shadow path fix remains pinned by its native pixel test.
