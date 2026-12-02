# MoUI Dev skill pack

Source for the `moui-dev` skill bundle. The release packager copies `SKILL.md`,
`agents/openai.yaml`, `skill.json`, and this README, generates
`reference/catalog.md` and `reference/catalog.json` from `skill.json`, then
writes `SHA256SUMS` and `provenance.json` into the release artifact.

## Install from a pack

1. Import the pack through the host's existing skill import/allow/enable flow.
2. Run the `moui.version` command and confirm the binary satisfies
   `requires.versionRange` in `skill.json`.
3. Verify every file hash against `SHA256SUMS` before enabling the pack. A
   missing binary, version mismatch, hash mismatch, missing allowlist entry, or
   malformed manifest must fail closed.

The pack declares only fixed-argv commands. The host must not accept extra
arguments from the model or expose a generic shell through `skill.invoke`.
`reference/catalog.*` is generated for inspection; `skill.json` remains the
source of truth for command registration.

## Build

```sh
node scripts/package-agent-skill.mjs
node scripts/package-agent-skill.mjs --check
```

The default output is `artifacts/agent-skill/moui-dev-<version>/`; generated
artifacts are not committed.
