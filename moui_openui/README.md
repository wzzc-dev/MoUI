# `moui_openui`

`moui_openui` is a host-neutral OpenUI Lang 1.1 parser, incremental streamer,
evaluator, and MoUI view adapter. It turns an OpenUI Lang response into an
`@moui.View[Msg]` using the existing `moui/views` constructors. The package has
no network I/O and no app-specific rendering rules.

## Install

```sh
moon add wzzc-dev/moui_openui
```

The addon imports only inward: `wzzc-dev/moui`, `wzzc-dev/moui/core`, and
`wzzc-dev/moui/views`.

## Parse, evaluate, render

```moonbit
import {
  "wzzc-dev/moui_openui" @openui,
}

let program = @openui.parse(
  "$tab = \"overview\"\nroot = Stack([header, tabs])\nheader = Text(\"Revenue\", \"heading\")\ntabs = Tabs([TabItem(\"overview\", \"Overview\", [Text(\"Ready\")]), TabItem(\"forecast\", \"Forecast\", [Text(\"Q1\")])], $tab)\n",
)

let evaluation = program.evaluate()
let diagnostics = program.diagnostics()
let state = @openui.OpenUiStateStore::new()
let renderer = @openui.OpenUiRenderer::new(state=Some(state))
let view = renderer.render(program, event => Msg::OpenUi(event))
```

`OpenUiProgram::evaluate` returns the entry value, every statement value,
diagnostics, unresolved references, query/mutation descriptors, and the state
store. `OpenUiRenderer::apply_event` writes input, select, tab, and action
events into the attached `OpenUiStateStore`.

## Streaming

Every `feed` keeps the current program renderable. A pending tail is closed
implicitly: unterminated strings and brackets close at the chunk boundary, and
an unfinished ternary does not replace an already completed statement.
`finish` reparses the concatenated chunks as a batch, so it can include late
statements, redefinitions, and state declarations.

```moonbit
let stream = @openui.OpenUiStream::new()
for chunk in chunks {
  stream.feed(chunk)
  let current = stream.program()
  let frame = stream.evaluation()
  // Render `current` or `frame` here. Query/mutation descriptors remain
  // dormant until `finish`.
}
let final_program = stream.finish()
let final_evaluation = final_program.evaluate(state=Some(stream.state()))
```

`OpenUiStream::evaluation` clears query and mutation descriptors while the
stream is incomplete, so a host cannot start side effects from a partial
response. `finish` returns a program equivalent to `parse` of the concatenated
chunks.

## Default component mapping

The default library keeps the reference positional prop order and maps it to
MoUI views:

| OpenUI component | MoUI view |
| --- | --- |
| `Stack` | `@views.column` or `@views.row`, with gap/alignment/wrap |
| `Row` | `@views.row` |
| `Card` | `@views.card` with title, children, and padding |
| `Text` / `TextContent` | `@views.text` with body/heading role |
| `Tag` | `@views.tag` |
| `Metric` | Label/value column using caption and headline text |
| `Button` | `@views.button`, dispatching `OpenUiEvent` |
| `Buttons` | Row of buttons |
| `Form` | `@views.form` |
| `FormControl` | Label plus child controls |
| `Input` | `@views.text_field` with name/placeholder/value |
| `Select` / `SelectItem` | `@views.choice_chip` choices with bound state |
| `Tabs` / `TabItem` | Tab row plus the selected tab's children |
| `Table` / `Col` | Header and rows built from text cells |
| `BarChart` | Labeled progress rows derived from series and values |

Unknown components and unresolved roots produce a compact diagnostic card
instead of panicking. Non-root statements are evaluated but render nothing
outside their parent component.

## Supported language surface

- `]]>openui:` marker extraction, markdown fences including `openui-js`
  skipping, inline triple-backtick handling, and unterminated fences.
- Comment stripping for `//` and `#` only outside strings.
- Identifiers, `$state`, `@functions`, JSON and restricted single-quoted
  strings, numbers with exponents, all operators, `&`/`|` aliases, arrays,
  objects, optional/trailing commas, member access with digit fields, indexing,
  calls, bindings, and `Action([...])`.
- Statement classification, forward references, last-binding-wins duplicates,
  `root` lookup with a library-root fallback, orphan/unresolved metadata, and
  cycle handling.
- ECMAScript-like coercion, loose equality, short-circuit boolean operators,
  ternaries, arithmetic, member/pluck/`length`/index access, and division or
  modulo by zero yielding zero.
- Built-ins: `@Count`, `@First`, `@Last`, `@Sum`, `@Avg`, `@Min`, `@Max`,
  `@Filter`, `@Sort`, `@Round`, `@Abs`, `@Floor`, `@Ceil`, and `@Each`.
- State defaults evaluated once in declaration order, persisted state,
  `@Set`, `@Reset`, `@Run`, `@ToAssistant`, `@OpenUrl`, and the
  `Action([...])` list form.
- Query and mutation statements are parsed and exposed to the host as
  descriptors with tool name, arguments, defaults, and optional refresh
  seconds.

## Known gaps

- Query and mutation execution is host-owned. The addon models
  `Query(tool, args, defaults, refreshSeconds?)` and `Mutation(tool, args)` but
  performs no fetching, retries, or network I/O.
- Form validation is partial: rules are accepted as descriptor data, but the
  addon does not implement the full OpenUI validation rules engine.
- The renderer emits `OpenUiEvent` and the host applies state updates. It does
  not synthesize the full `continue_conversation` form-state event shape.
- Number formatting uses MoonBit's deterministic ordinary-number formatting,
  not the complete ECMAScript `Number::toString` algorithm. `@Sort` uses a
  deterministic stable numeric/string comparison rather than locale collation.
- Undeclared state reads return null, but an undeclared name is not inserted
  into `OpenUiStateStore::keys()` until a declaration or host write creates it.
- Custom function lookup is a single optional hook returning an optional value;
  unsupported names report `unknown-function`.
- Custom actions are represented by `OpenUiAction::Custom`, but no
  custom-action registry is wired into the default library.

## Fixture provenance

Six tests adapt small cases from the MIT-licensed OpenUI 1.0 conformance
fixtures. They are rewritten as MoonBit tests; no fixture files are vendored,
so `THIRD_PARTY.md` is unchanged. Source directories:

- `https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/grammar/004-comment-strip`
- `https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/grammar/006-lex-minus-and-skip`
- `https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/evaluation/005-op-coerce-values`
- `https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/evaluation/010-function-registered`
- `https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/actions/001-several-actions`
- `https://github.com/thesysdev/openui/tree/main/spec/fixtures/1.0/streaming/001-worked-example`

The language rules are described by the upstream 1.1 specification:
`https://github.com/thesysdev/openui/blob/main/spec/language.md` and
`https://www.openui.com/docs/openui-lang/syntax`.
