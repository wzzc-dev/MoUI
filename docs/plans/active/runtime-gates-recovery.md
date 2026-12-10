# Plan: Runtime gates and platform evidence recovery
- **Status / Owner**: active · `platform/windows`, `platform/macos`, `ci`
- **Last reviewed**: 2026-12-04
- **Goal**: Make runtime gates runner-visible and platform evidence truthful.
- **Acceptance**:
  - [x] Catalog/Web/TUI gates on Ubuntu; Windows zip regression; stale-pass guard; timed macOS phases with process-tree kill.
  - [x] Windows and macOS matching-host reruns recorded truthfully.
  - [ ] Interactive GPU resize artifact from a matching host.
- **Evidence**: Runtime Gates 47192824676 red; Windows 47298432638 passed after the extraction fix, previous 46802938367 failed; macOS 47298124455 passed first frame but IME markers were missing, the fixed marker step failed rerun 47301075991 as intended, and run 47358736941 then passed first frame plus all 8 IME markers; resize pending. Created 2026-12-04 from WANG-17.
