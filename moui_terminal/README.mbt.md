# moui_terminal

`wzzc-dev/moui_terminal` is the renderer-independent terminal domain model for
MoUI. It owns the cell grid, VT/ANSI parser, scrollback, alternate screen,
selection and copy behavior. It does not depend on MoUI runtime, backends or
any TUI renderer.

Use this module from terminal applications. The experimental
`moui_tui_renderer` / `moui_tui_host` output stack lives in the external
`wzzc-dev/MoUI-TUI` repository (ADR 0081), while the featured Skia terminal
emulator and its PTY helper remain in this repository. This module also owns
`encode_key`, the keyboard encoder whose key vocabulary the external TUI host
decoder consumes.
