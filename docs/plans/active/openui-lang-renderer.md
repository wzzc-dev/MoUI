# Plan: OpenUI Lang 1.1 renderer addon
- **Status**: active
- **Last reviewed**: 2026-12-14
- **Goal**: Ship `moui_openui` as a public addon that parses, incrementally streams, evaluates, renders, keeps multi-turn session history, and ticks `refreshSeconds`; the demo adds an env-gated native SSE transport while non-goals are network-backed query/mutation execution inside the addon, a full validation engine, contract changes, and product-specific behavior.
- **Acceptance**: parser/lexer/eval/streaming, default components, session/prompt/retry seam, refresh timers, and native SSE demo tests including a real-socket mock relay path are complete; native and wasm-gc tests, the Web build, generated docs, and governance gates are green.
- **Decision**: One root package with split files; the addon stays host-neutral with no async/HTTP imports, the demo module owns the native SSE worker, queries/mutations stay host-owned, reference positional props take precedence over MoUI aliases, and `addons/openui` remains a lab route.
