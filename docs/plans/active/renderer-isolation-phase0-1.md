# Plan: Renderer isolation gate and WGPU diagnostic demotion
- **Status**: active
- **Last reviewed**: 2026-12-23
- **Goal**: Gate root/default renderer isolation in PR CI, share contract fixtures through a versioned module, and make WGPU/Sun selection explicit rather than implicit under ADR 0084.
- **Non-goals**: Renames, physical moves, Metal/Sun internals, publishing, tagging, merging, default flips, or Skia retirement.

## Acceptance

- [ ] Phase 0 gate and fixture tests plus Phase 1 CLI/docs pass PR checks; WGPU stays explicit Tier 3 diagnostic, Sun stays external opt-in, and Skia remains the current default (baseline: 71/71 renderer, 6/6 contract).
