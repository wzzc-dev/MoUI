# MoUI Sun lab

This directory is the isolated workspace for the experimental Sun CPU raster
renderer. The main MoUI workspace only keeps the public `RendererFamily::Sun`
and `RendererBackendKind::SunRasterNative` compatibility surface plus the CLI
module mapping; Sun implementation, entrypoints, tests, benchmarks, and parity
tooling live here.

## Local workflow

The lab expects the sibling MoUI checkout to be present at its usual place in
this repository. The workspace manifest uses relative members such as
`../moui`, `../examples/showcase`, and `../examples/excel`; keep those modules
checked out and run the commands from the repository root:

```sh
cd sun
moon fmt --check
moon test moui_sun/graphics moui_sun/text moui_sun/renderer moui_sun/softbuffer \
  moui_sun_renderer moui_tests/golden --target native
```

The package list is explicit because a bare `moon test` also walks the sibling
desktop backend packages, which only compile on their matching host. On macOS
that broader sweep is available; Linux CI uses the explicit list above.

Focused tests can be run directly:

```sh
cd sun
moon test moui_sun/graphics --target native
moon test moui_sun/softbuffer --target native
moon test moui_sun_renderer --target native
moon test moui_tests/golden --target native
```

The Sun showcase entrypoints live under `sun/examples/showcase`. They consume
the sibling `examples/showcase` application module and are built from this
workspace.

## Evidence boundary

Headless Xvfb and CI runner results are behavior evidence for this lab. They
are not physical-desktop L3 evidence and must not be labeled as L3. Matching
host/device evidence, with the presentation route actually observed, remains
the only route to an L3 claim.
