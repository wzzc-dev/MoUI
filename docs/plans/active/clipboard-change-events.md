# Plan: Clipboard change events
- **Last reviewed**: 2026-12-24 · **Status**: active · **Goal**: Platform-neutral clipboard-change subscriptions with fail-closed availability and documented debounced foreground polling fallback; Windows matching-host event observation remains pending. **Non-goals**: silent polling in the event path and unobservable host event claims.
## Acceptance
- [x] Typed event source, host wiring, contract/adapter/host tests, and docs land; matching-host Windows clipboard-change event observation remains pending.
