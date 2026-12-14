# OpenUI 1.0 conformance

The upstream OpenUI 1.0 level-1 fixtures are vendored under
`moui_openui/testdata/openui-1.0/`. The runner is a native MoonBit executable;
it reads only the local fixture tree and does not require network access.

## Fixture provenance

- Upstream: [`thesysdev/openui`](https://github.com/thesysdev/openui)
- Pinned commit: [`d86e74b85c07b0fcf07363502954471493cf2c71`](https://github.com/thesysdev/openui/tree/d86e74b85c07b0fcf07363502954471493cf2c71)
- Fixture root: [`spec/fixtures/1.0`](https://github.com/thesysdev/openui/tree/d86e74b85c07b0fcf07363502954471493cf2c71/spec/fixtures/1.0)
- Vendored path: `moui_openui/testdata/openui-1.0/`
- Upstream fixture files: 144 (the fixture README, `library.json`, area
  READMEs, and all level-1 case inputs/expected results), plus a copied
  `LICENSE` and this repository's `VENDOR.md`
- License: MIT, retained in
  [`LICENSE`](https://github.com/thesysdev/openui/blob/d86e74b85c07b0fcf07363502954471493cf2c71/LICENSE)
  and in `moui_openui/testdata/openui-1.0/LICENSE`

The upstream fixture README is retained as
`moui_openui/testdata/openui-1.0/README.md`. See
`moui_openui/testdata/openui-1.0/VENDOR.md` for the re-vendoring notes.

## Run

From the repository root:

```sh
moon run tools/moui_openui/conformance --target native -- \
  --fixtures moui_openui/testdata/openui-1.0
```

The runner exits `0` when every runnable level-1 case passes, `1` when a
canonical comparison fails, and `2` on usage or fixture-loading errors. Use
`--area NAME` to run one area and `--help` for the command summary.

Tool tests:

```sh
moon test tools/moui_openui/conformance --target native
```

## Result matrix

Counts are fixture cases, not files. The current baseline is 59 passed, 0
failed, and 0 pending out of 59 cases.

| Area | Cases | Passed | Failed | Pending | Notes |
| --- | ---: | ---: | ---: | ---: | --- |
| grammar | 7 | 7 | 0 | 0 | Includes the roundtrip serialization case |
| evaluation | 9 | 9 | 0 | 0 | Includes query defaults and locale sort |
| entry | 7 | 7 | 0 | 0 | Includes fallback and fatal no-root cases |
| actions | 10 | 10 | 0 | 0 | Level-1 canonical action shapes |
| state | 5 | 5 | 0 | 0 | Includes the validation-rules subcase |
| streaming | 4 | 4 | 0 | 0 | Streamed and batch results are both checked |
| errors | 12 | 12 | 0 | 0 | Error multisets and structural error objects |
| editing | 5 | 5 | 0 | 0 | Replace/append, delete, state, fenced prose, no-root |
| **total** | **59** | **59** | **0** | **0** | |

### Editing cases

Editing cases merge `patch.oui` into `input.oui` with
`merge_with_library`, then evaluate the merged program and compare the
canonical `root`, `state`, and merged `statements` order.

Level-2 `interactions.json` cases are intentionally outside this baseline.
Those fixtures remain vendored for P1 interaction work, but the runner checks the
level-1 canonical program result only.

## Comparison rules

The runner loads `library.json`, parses `input.oui` with that library, evaluates
at stream end, and emits the Appendix B canonical fields: `root`, `errors`,
`unresolved`, `orphans`, `incomplete`, plus `state` and `statements` when
present. It also emits structural `errorObjects` for fixture checks.
`library.json` is loaded through `OpenUiLibrary::from_json`, so the suite also
exercises LibrarySpec ingestion and typed bindings such as
`$binding<string>`.

- `errors` are compared as a multiset; omitted `statementId` fields match any
  statement.
- `unresolved` and `orphans` are compared as sets.
- All other fields are compared exactly.
- Streaming cases must match both the final streamed result and a batch parse
  of the joined chunks.
- `*-roundtrip-*` cases serialize the full program with
  `OpenUiProgram::to_source()`, parse it again, and compare the root and
  statement order.
