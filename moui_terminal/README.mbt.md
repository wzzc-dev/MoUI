# moui_terminal

`wzzc-dev/moui_terminal` is the renderer-independent terminal domain model for
MoUI. It owns the cell grid, VT/ANSI parser, scrollback, alternate screen,
selection and copy behavior. It does not depend on MoUI runtime, backends or
any TUI renderer.

Use this module from terminal applications. `moui_tui_renderer` is the TUI
rendering backend that projects MoUI semantics into ANSI, and `moui_tui_host`
owns the raw-mode TTY loop and composition for terminal apps. The module also
owns `encode_key`, the keyboard encoder whose key vocabulary is shared with
`moui_tui_host`'s byte decoder.
