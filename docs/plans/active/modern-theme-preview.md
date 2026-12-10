# Plan: Modern theme preview

- **Status**: active
- **Goal**: Add an opt-in Modern addon in `moui_theme/modern` and a gallery A/B preview for Desktop/Modern, light/dark, and three densities.
- **Non-goals**: Change framework defaults, `moui new`, Showcase, or official screenshots; copy Astryx source; add a JS dependency.
- **Acceptance**: Modern tokens, contrast, focus, semantics, preview coverage, ignored artifacts, docs, and validation evidence are all closed without changing defaults.
- **Decision**: Use an addon rather than widening the frozen core `ThemePreset` API; Astryx is a visual/token/interaction reference only.
- **Progress**: Implemented from `origin/main` at `0647ae7db0f1eb090cb6cbddb88f08198b1d6c48`; theme, visual, and static validation passed; artifacts generated under ignored `artifacts/modern-theme-preview/`. Review feedback closed the Actions-row overflow with a right-aligned version tag and a two-row control group, fixed the shared Skia shadow path by switching `DrawShadow` from the ignored `MaskFilter` save-layer to a blurred `ImageFilter` with a native pixel test, and retuned Modern to Astryx's measured warm neutral ramp, near-black accent, 8/10/12 radii, 14/500 controls, and restrained layered-shadow approximation; the shared card/control `outline` limitation is documented rather than papered over.
