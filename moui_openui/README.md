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

## Edit mode and source round-trip

Merge a complete edit-mode reply after its stream finishes. A reply may wrap
the patch in an `openui` fence; prose outside the fence is ignored. Patch
statements replace existing names in place, new names append, `name = null`
deletes, and unreachable statements are collected only when the merged program
still has a `root`. State declarations and `$`-named statements are kept, and
values referenced from a query's or mutation's arguments stay reachable.

```moonbit
let merged = program.merge(patch)
let source = merged.to_source()
let reparsed = parse(source)
```

`OpenUiProgram::to_source` serializes the complete statement tree, including
components, values, bindings, actions, queries, mutations, and state
declarations. `OpenUiStatement::to_source` and `OpenUiExpr::to_source` expose
the same serialization for individual nodes. `parse(program.to_source())`
keeps the statement set and order and the evaluated semantics.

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
- LibrarySpec custom functions and actions, including the fixture library's
  `@Upper` and `@CopyToClipboard`.
- Form validation rules: `required`, `email`, `url`, `numeric`, `minLength`,
  `maxLength`, `min`, `max`, and `pattern`, with empty non-required values
  accepted.
- Query and mutation statements are parsed and exposed to the host as
  descriptors with tool name, arguments, defaults, and optional refresh
  seconds.

## Known gaps

- Query and mutation execution is host-owned. The addon models
  `Query(tool, args, defaults, refreshSeconds?)` and `Mutation(tool, args)` but
  performs no fetching, retries, or network I/O.
- The renderer emits `OpenUiEvent` and the host applies state updates. It does
  not synthesize the full `continue_conversation` form-state event shape.
- Number formatting uses MoonBit's deterministic ordinary-number formatting,
  not the complete ECMAScript `Number::toString` algorithm. `@Sort` uses a
  deterministic Latin-1 accent-folding approximation rather than full Unicode
  locale collation.
## Fixture provenance

The complete MIT-licensed OpenUI 1.0 fixture tree, including its retained
interaction data, is vendored at
`moui_openui/testdata/openui-1.0/` from upstream commit
`d86e74b85c07b0fcf07363502954471493cf2c71`. The fixture
`README.md`, `LICENSE`, and source URLs are retained there. See
[`CONFORMANCE.md`](CONFORMANCE.md) for the result matrix and run command, and
`THIRD_PARTY.md` for the repository notice.

The language rules are described by the upstream 1.1 specification:
`https://github.com/thesysdev/openui/blob/main/spec/language.md` and
`https://www.openui.com/docs/openui-lang/syntax`.
