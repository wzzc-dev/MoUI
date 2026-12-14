# Vendored OpenUI 1.0 fixtures

This directory is a local copy of the OpenUI 1.0 conformance fixture tree.

- Source repository: https://github.com/thesysdev/openui
- Pinned commit: `d86e74b85c07b0fcf07363502954471493cf2c71`
- Source path: https://github.com/thesysdev/openui/tree/d86e74b85c07b0fcf07363502954471493cf2c71/spec/fixtures/1.0
- Raw README: https://raw.githubusercontent.com/thesysdev/openui/d86e74b85c07b0fcf07363502954471493cf2c71/spec/fixtures/1.0/README.md
- Raw library: https://raw.githubusercontent.com/thesysdev/openui/d86e74b85c07b0fcf07363502954471493cf2c71/spec/fixtures/1.0/library.json
- License: MIT; the upstream repository `LICENSE` is copied here as `LICENSE`.
- Raw license: https://raw.githubusercontent.com/thesysdev/openui/d86e74b85c07b0fcf07363502954471493cf2c71/LICENSE

The upstream fixture README is retained as `README.md`. Case files are kept
under the upstream area/name layout, including `interactions.json` data, so a
future runner can add level-2 coverage without re-downloading the tree.

Re-vendor by replacing this directory from the pinned source path, then copy the
repository `LICENSE` and restore this `VENDOR.md`. Do not edit fixture
expectations to make the local runner pass; fix the implementation or mark an
unimplemented case as pending in `moui_openui/CONFORMANCE.md`.
