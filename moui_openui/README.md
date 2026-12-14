# `moui_openui`

`moui_openui` is a host-neutral OpenUI Lang 1.1 parser, incremental streamer,
evaluator, in-process interaction runtime, and MoUI view adapter. It turns an
OpenUI Lang response into an `@moui.View[Msg]` using the existing `moui/views`
constructors. The package has no network I/O and no app-specific rendering
rules.

## Install

```sh
moon add wzzc-dev/moui_openui
```

The addon's runtime imports are only inward: `wzzc-dev/moui`,
`wzzc-dev/moui/core`, and `wzzc-dev/moui/views`. Tests use
`moonbitlang/x/fs` to load the vendored conformance fixtures.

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

The program keeps the library it was parsed with. `evaluate` and `render` use
that library automatically, including a library extended after parsing; an
explicit `library~` argument to the renderer still wins.

## Interaction runtime

`OpenUiInteractionRuntime` mounts a parsed program with deterministic tools
supplied by the host. It builds an index from statement name to mounted
component, runs initial queries when their tools are registered, executes
button action plans, and writes typed input into form fields and bound state.
No network, HTTP, or SSE path is involved; a host transport can feed the same
registry.

```moonbit
let tools = @openui.OpenUiToolRegistry::new()
tools.set_tool_result(
  "listTickets",
  @openui.OpenUiValue::Object(Map([
    ("rows", @openui.OpenUiValue::Array([])),
  ])),
)
tools.set_tool_handler("createTicket", args => {
  Some(@openui.OpenUiValue::Object(Map([
    ("id", @openui.OpenUiValue::Number(1.0)),
  ])))
})
let runtime = @openui.OpenUiInteractionRuntime::mount(
  program,
  tools=Some(tools),
)
runtime.type_text("filter", "closed") // reruns state-dependent queries
runtime.click("create")                // Set/Reset/Run/ToAssistant/OpenUrl...
let event = @openui.OpenUiEvent::SelectSet("$status", "closed")
runtime.dispatch(event)                // same semantics for rendered events
let events = runtime.events()          // host event shapes, in order
let calls = runtime.tool_calls()       // deduped consecutive identical calls
let state = runtime.state()            // current store
let evaluation = runtime.evaluation()  // current root and statement values
```

`dispatch` is the bridge from host-rendered events: `Action` and `Actions`
execute the same ordered action plan as `click`; `FormAction` and
`FormActions` do the same with an explicit form scope; `InputSet` writes the
mounted input field and its `$binding`, using `form_name~` when the host knows
the form scope, then reruns dependent queries; `SelectSet` and `TabSelect`
write state and rerun dependent queries. A host can therefore forward one
event to both `OpenUiRenderer::apply_event` for visual state and
`runtime.dispatch` for query, mutation, and host-event semantics.

Mounting runs each query once when its tool has a registered result; otherwise
the query keeps its declared defaults until a state change reruns it. Queries
rerun only when their arguments depend on changed state, using the query
dependency graph rather than rerunning the whole plan. `@Run` on a mutation
calls its tool and writes `{status, data, error}` into the mounted evaluation;
`@Run` on a query refreshes it. A missing mutation tool records an error and
stops the remaining actions. A successful mutation with a `message` field also
emits `continue_conversation`. `set_tool_result` can be called on the registry
before mount or on the runtime afterwards. `set_tool_handler` registers a
synchronous in-process function that receives each evaluated argument object;
a static `set_tool_result` for the same tool takes precedence over the handler.

Input typing writes `{value, componentType: "input"}` under the enclosing
`Form` name, or at page level when there is no form, and writes a `$binding`
to the state store. `continue_conversation`, `open_url`, and custom actions
carry `formName`/`formState` snapshots. Custom action arguments become `params`
in LibrarySpec parameter order. `type_text` is the runtime spelling because
`type` is a MoonBit keyword.

Queries may declare optional `refreshSeconds` (`refresh_seconds` on the
descriptor). `tick(now_ms)` reruns each due query whose tool result is
registered, updates `last_refresh_ms`, and increments `refresh_count`; it is
driven by the host's fake or real clock, so the addon has no timer or async
dependency. The interaction runtime keeps deduping consecutive identical tool
calls even when a refresh executes the query again.

## Validation and submit gating

The runtime evaluates each Input's `rules` object on mount and again after
`InputSet`, `type_text`, or an action plan changes state. Rules follow spec
5.4 order: the first failing rule in object order becomes the field error, and
empty values (null, `""`, `[]`, `{}`) skip every rule except `required`.
`field_error(id)` returns that rule key, `field_valid(id)` and
`validation_errors()` expose per-field results, and `form_valid(name)` /
`page_valid()` check the fields under a form or outside every form.

When an action plan reaches `@ToAssistant` with a form scope, the runtime
blocks the `continue_conversation` event if any field in that form fails.
`blocked_submits()` and `last_blocked_submit()` report the form, message, and
failing fields so a host can render `blocked: <rule>`. Earlier `@Set`,
custom, clipboard, and open-url actions still run, and a later successful
submit clears that form's blocked record. A page-level `@ToAssistant` (no form
scope) is not gated by `page_valid()`; hosts can consult that check directly.
Buttons rendered inside a `Form` emit `FormAction` / `FormActions` events so
the scope survives the host round trip.

## LibrarySpec input

`OpenUiLibrarySpec::parse` accepts an upstream LibrarySpec JSON document and
retains its schema order, `$defs`, `$ref`, `anyOf`, `enum`, `const`, defaults,
required lists, component groups, functions, actions, and `$binding<type>`
signatures. Property key order is the positional argument order. Component
`$ref` unions become component slots; `ActionExpression` and action `$ref`
unions become action slots; data arrays and objects remain data props.

```moonbit
let spec = @openui.OpenUiLibrarySpec::parse(library_json).unwrap()
let library = @openui.OpenUiLibrary::from_spec(spec).unwrap()
```

`OpenUiLibrary::from_json(text)` parses and builds in one step.
`OpenUiLibrary::default()` and `OpenUiLibrary::new` remain the hand-written
compatibility path; `OpenUiLibrary::to_spec()` synthesizes a rich spec when a
library has no parsed spec.

## Prompt generation

`OpenUiLibrarySpec::prompt` and `OpenUiLibrary::prompt` generate the upstream
prompt sections deterministically: preamble, syntax rules, grouped component
signatures with defaults, built-in and custom functions, host tools,
Query/Mutation, actions, interactive filters, data workflow, streaming
guidance, examples, edit/inline modes, and final rules. `OpenUiPromptOptions`
selects optional sections. A non-empty `tools` list turns `tool_calls` on by
default, and effective `tool_calls` turns `bindings` on by default; explicit
`tool_calls`/`bindings` values win. `tool_examples` adds host-written examples
under the tool section, and an empty `tools` list emits no tool section.

Tool descriptors accept the upstream JSON shape: a bare name string or an
object with `name`, optional `description`, `inputSchema`, `outputSchema`, and
`annotations`. Schemas and annotations are retained as `OpenUiValue`.

```moonbit
let tools = @openui.OpenUiToolDescriptor::parse_many(
  (
    #|[
    #|  {
    #|    "name": "listTickets",
    #|    "description": "List support tickets",
    #|    "inputSchema": { "type": "object" },
    #|    "outputSchema": { "type": "array" },
    #|    "annotations": { "readOnlyHint": true }
    #|  },
    #|  "createTicket"
    #|]
  ),
).unwrap()
let options = @openui.OpenUiPromptOptions::new(
  tools~,
  tool_examples=["listTickets({\"status\": \"open\"}) -> {\"rows\": []}"],
)
let prompt = spec.prompt(options~)
```

The small canonical spec and the full vendored `testdata/openui-1.0/library.json`
with `listTickets`/`createTicket` descriptors are both checked byte-for-byte;
the full golden lives at `testdata/prompt/full-library.prompt.txt` and its
README records the provenance and update rule.

## Library extension

`library.extend()` upstream is exposed as `OpenUiLibrarySpec::extend_with` and
`OpenUiLibrary::extend_with` because `extend` is a MoonBit keyword. Additions
append, overrides replace in place, removals update slot unions and component
groups, and only-type removals fail. A derived library drops the base public
`id` and keeps its `version`.

```moonbit
let extension = @openui.OpenUiLibraryExtension::new(
  components_add=[
    @openui.OpenUiComponentAddition::new(
      badge,
      slots=Some(["Card.children"]),
    ),
  ],
  components_override=[replacement],
  components_remove=["Tag"],
)
let extended = library.extend_with(extension).unwrap()
```

## Message protocol

`OpenUiMessage::parse` reads `]]>openui:content`, `]]>openui:context`, and
`]]>openui:end` marker lines, including plain text and multiple marker
segments. The last `content` section wins; a `context` before it is ignored.
Attributes use the upstream URLSearchParams encoding (`+` for space,
`%40` for `@`). JSON context is exposed as `context`; `context_raw` preserves
the original body, including non-JSON text. Recoverable malformed markers,
attribute escapes, and unknown kinds stay in `diagnostics` instead of
panicking. `streaming=true` holds back a trailing partial marker.

```moonbit
let message = @openui.OpenUiMessage::parse(raw)
let program = @openui.parse(message.content)
let wire = @openui.OpenUiMessage::new(
  program.to_source(),
  context_raw=Some(context_json),
  attributes=[("library", "support@1.2.0")],
  ended=true,
).build()
```

`openui_prepare_source` recognizes protocol-marked responses, so passing a
complete stored message to `parse` extracts its winning content. The legacy
same-line `]]>openui:root = ...` form remains supported.

## Session and transport seam

`OpenUiSession` is the multi-turn store between a model transport and the
renderer. It owns the library prompt, prior user/assistant turns, the current
user turn, the raw assistant response, extracted content/context blocks, and
the incremental `OpenUiStream`. Nothing in this package performs network I/O;
transports feed raw model chunks through `feed_raw` and call `finish_turn` when
the response ends.

```moonbit
let session = @openui.OpenUiSession::new(
  state=Some(renderer.state()),
  model=Some("openui-demo"),
)
let request_json = session.request_json() // deterministic prompt/messages
ignore(session.begin_turn("Build a revenue dashboard"))
for chunk in model_chunks {
  session.feed_raw(chunk)
  let current = session.program() // render incrementally
}
let turn = session.finish_turn().unwrap() // history for the next request
```

`request_payload` exposes the transport-neutral prompt and messages;
`request_json` emits the common OpenAI-compatible `{stream, model, messages}`
shape. `reset_current_turn` clears a failed partial attempt before a transport
replays it, while `retry_last_turn` also drops an aborted or incomplete turn
from history so its partial assistant response cannot leak into the retry.
`abort` records a sticky reason and `mark_failed`/`failure`/`retryable` expose
terminal versus retryable states. `OpenUiRetryPolicy::next_delay_ms` provides
deterministic exponential backoff for transport and protocol failures; parse
and abort failures are terminal.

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

- `]]>openui:` content/context/end message parsing and building,
  protocol/legacy marker extraction, markdown fences including `openui-js`
  skipping, inline triple-backtick handling, and unterminated fences.
- LibrarySpec JSON ingestion, rich prompt generation, and `extend_with`
  add/override/remove semantics.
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
- Interaction runtime mounting, state-dependent query reruns, action plan
  execution, form-field snapshots, and mutation status are exercised by the
  level-2 interaction fixtures.

## Known gaps

- The addon executes tools from an in-process registry only. It has no
  concrete HTTP/SSE transport; the native demo provides one in its own module,
  while the Web build keeps the canned offline stream.
- The renderer still emits `OpenUiEvent` and the host applies state updates;
  full host event shapes and form-state snapshots are produced by the
  interaction runtime, not by the renderer.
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
