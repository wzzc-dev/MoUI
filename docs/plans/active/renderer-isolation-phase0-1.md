# Plan: Renderer isolation gate and WGPU diagnostic demotion
- **Status**: active
- **Last reviewed**: 2026-12-14
- **Goal**: Gate root/default renderer isolation in PR CI, share contract fixtures through a versioned module, and remove implicit WGPU/Sun selection.
- **Non-goals**: Renames, physical moves, Metal/Sun internals, publishing, tagging, or merging.

## Acceptance

- [ ] Phase 0 gate and fixture tests plus Phase 1 CLI/docs demotion pass PR checks; WGPU remains explicit Tier 3 diagnostic only (baseline: 71/71 renderer, 6/6 contract).
