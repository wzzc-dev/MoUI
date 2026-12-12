# 0082: p5 creative coding moves to mo_creative

- **Date**: 2026-12-12
- **Status**: Accepted
- **Deciders**: Agent-assisted
- **Related**: [mo_creative PR #13](https://github.com/moui-mbt/mo_creative/pull/13)

## Context

MoUI carried a reusable p5-style creative-coding layer as the public
`wzzc-dev/moui_p5` addon, plus a demo workspace and MoUI-specific rendering
adapter. The addon mixed a generic drawing core with host responsibilities:
PNG/JPEG codecs, file ports, a native HTTP image loader, and a `MoUISurface` /
`SketchView` adapter tied to MoUI draw commands. That coupling made the layer
harder to reuse outside MoUI and kept creative-coding work in a framework
portfolio whose primary job is UI runtime and rendering.

The general p5 drawing layer now belongs to the separate
`moui-mbt/mo_creative` repository. Its Toy host owns browser decoding and
export, while the MoonBit core remains renderer-neutral and draw-only.

## Decision

MoUI no longer maintains the p5 creative-coding addon or its example workspace.
This change removes `moui_p5/` and `examples/p5_sketch/` from the workspace,
release catalog, portfolio governance, check profiles, source policy, and
maintenance scan roots.

The general p5 layer continues in `moui-mbt/mo_creative` under `p5/`. The
creative-coding entry point is the new `P5 Playground` Toy, and its
documentation lives at `docs/p5.md` in that repository.

The published `wzzc-dev/moui_p5@0.10.7` artifact remains available on
Mooncakes for existing consumers, but it is unmaintained. MoUI will not publish
further versions or accept feature work for it.

The following pieces were intentionally not migrated: the MoUI-specific
`MoUISurface` / `SketchView` adapter, PNG/JPEG codecs, `FilePorts`, and the
native HTTP `load_image_async` loader. Image decoding and export stay with the
browser host in mo_creative rather than entering its core.

## Options Considered

### Option A: Keep the addon in MoUI and continue maintaining it

- Pros: No repository move; existing MoUI consumers keep a local implementation.
- Cons: Keeps host-specific codecs and the MoUI adapter coupled to a general
  drawing API, and splits creative-coding ownership across two projects.

### Option B: Retire the MoUI addon and continue the generic layer in mo_creative

- Pros: One owner for creative coding, a renderer-neutral core, and a host
  boundary that matches browser decoding and export.
- Cons: Existing MoUI consumers must migrate to `mo_creative`; the old
  Mooncakes artifact needs a clear unmaintained status.

### Option C: Move the entire addon, including codecs and MoUI adapter

- Pros: Maximum behavioral carry-over for existing demos.
- Cons: Pulls host I/O, native HTTP, and MoUI-specific rendering into a
  general creative core, recreating the coupling this change removes.

## Rationale

Option B keeps the reusable drawing model while placing host responsibilities
where they belong. The browser Toy host can decode images and export output;
the MoonBit core records and replays vector drawing operations without owning
codecs, file access, or network I/O. The MoUI adapter has no consumer once the
MoUI demo is retired, so carrying it over would preserve dead integration code
rather than reusable capability.

Keeping the old Mooncakes artifact published but unmaintained avoids breaking
existing dependency resolution while making the ownership boundary explicit.

## Consequences

- MoUI's workspace, release catalogs, checks, and generated facts no longer
  list `moui_p5` or `examples/p5_sketch`.
- Existing p5 users should move to `moui-mbt/mo_creative` `p5/` and its
  `P5 Playground` example.
- `wzzc-dev/moui_p5@0.10.7` remains resolvable but receives no further
  maintenance.
- Browser image decoding, font selection, and export remain host concerns in
  mo_creative; the MoonBit layer only performs feature state and drawing.

## Agent Notes

- **Session context**: Retiring the MoUI p5 addon after migrating the generic
  drawing layer and a new playable Toy to mo_creative.
- **Agent model**: OpenAI Codex
- **Key prompt or instruction**: Move only generic p5 drawing capability, keep
  host/codec responsibilities out of the mo_creative core, and open unmerged
  PRs in both repositories.
- **Validation**: MoUI PR-profile checks plus workspace, generated-doc,
  release-catalog, portfolio, profile, source-policy, and maintenance
  validators.

## References

- mo_creative PR: <https://github.com/moui-mbt/mo_creative/pull/13>
- mo_creative p5 documentation: `docs/p5.md`
- mo_creative entry point: `examples/p5_playground/`
