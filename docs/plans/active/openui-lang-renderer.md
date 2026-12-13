# Plan: OpenUI Lang 1.1 renderer addon
- **Status**: active
- **Last reviewed**: 2026-12-13
- **Goal**: Ship `moui_openui` as a public addon that parses, incrementally streams, evaluates, and renders the OpenUI Lang 1.1 reference set with a reproducible demo; non-goals are network-backed queries/mutations, a full validation engine, contract changes, and product-specific behavior.
- **Acceptance**: source/lexer/parser/eval/streaming and default components are complete; native and wasm-gc tests, the Web build, generated docs, and governance gates are green.
- **Decision**: One root package with split files; queries/mutations stay host-owned; reference positional props take precedence over MoUI aliases; `addons/openui` remains a lab route.
