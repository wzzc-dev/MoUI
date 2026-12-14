///|
fn prompt_test_mini_json() -> String {
  (
    #|{
    #|  "id": "mini",
    #|  "version": "1.0.0",
    #|  "root": "Root",
    #|  "schema": {
    #|    "properties": {
    #|      "Root": { "$ref": "#/$defs/Root" },
    #|      "Button": { "$ref": "#/$defs/Button" },
    #|      "Input": { "$ref": "#/$defs/Input" }
    #|    },
    #|    "$defs": {
    #|      "Root": {
    #|        "type": "object",
    #|        "description": "Page shell",
    #|        "properties": {
    #|          "children": {
    #|            "type": "array",
    #|            "items": { "anyOf": [
    #|              { "$ref": "#/$defs/Root" },
    #|              { "$ref": "#/$defs/Button" },
    #|              { "$ref": "#/$defs/Input" }
    #|            ] }
    #|          },
    #|          "gap": { "type": "number", "default": 8 }
    #|        },
    #|        "required": ["children"]
    #|      },
    #|      "Button": {
    #|        "type": "object",
    #|        "description": "A button",
    #|        "properties": {
    #|          "label": { "type": "string" },
    #|          "action": { "$ref": "#/$defs/ActionExpression" }
    #|        },
    #|        "required": ["label"]
    #|      },
    #|      "Input": {
    #|        "type": "object",
    #|        "description": "A text field",
    #|        "properties": {
    #|          "name": { "type": "string" },
    #|          "value": { "type": "string" }
    #|        },
    #|        "required": ["name"]
    #|      },
    #|      "ActionExpression": {
    #|        "anyOf": [
    #|          { "type": "object", "properties": { "type": { "const": "open_url" } } }
    #|        ]
    #|      }
    #|    },
    #|    "functions": {
    #|      "Upper": {
    #|        "description": "Upper case",
    #|        "params": {
    #|          "type": "object",
    #|          "properties": { "text": { "type": "string" } },
    #|          "required": ["text"]
    #|        },
    #|        "returns": { "type": "string" }
    #|      }
    #|    },
    #|    "actions": {
    #|      "Copy": {
    #|        "description": "Copy text",
    #|        "params": {
    #|          "type": "object",
    #|          "properties": { "text": { "type": "string" } },
    #|          "required": ["text"]
    #|        }
    #|      }
    #|    }
    #|  },
    #|  "components": {
    #|    "Root": {
    #|      "signature": "Root(children: any[], gap?: number)",
    #|      "description": "Page shell"
    #|    },
    #|    "Button": {
    #|      "signature": "Button(label: string, action?: ActionExpression)",
    #|      "description": "A button"
    #|    },
    #|    "Input": {
    #|      "signature": "Input(name: string, value?: $binding<string>)",
    #|      "description": "A text field"
    #|    }
    #|  },
    #|  "componentGroups": [
    #|    {
    #|      "name": "Layout",
    #|      "components": ["Root"],
    #|      "notes": ["Start with Root."]
    #|    },
    #|    { "name": "Content", "components": ["Button", "Input"] }
    #|  ],
    #|  "functions": {
    #|    "Upper": {
    #|      "signature": "Upper(text: string) → string",
    #|      "description": "Upper case"
    #|    }
    #|  },
    #|  "actions": {
    #|    "Copy": {
    #|      "signature": "Copy(text: string)",
    #|      "description": "Copy text"
    #|    }
    #|  }
    #|}
  )
}

///|
fn prompt_test_mini() -> OpenUiLibrarySpec {
  match OpenUiLibrarySpec::parse(prompt_test_mini_json()) {
    Ok(value) => value
    Err(errors) => {
      let messages : Array[String] = []
      for error in errors {
        messages.push(error.summary())
      }
      abort(messages.join("; "))
    }
  }
}

///|
test "prompt is byte-identical across runs and parse paths" {
  let spec = prompt_test_mini()
  let first = spec.prompt()
  let second = spec.prompt()
  inspect(first == second, content="true")
  let library = OpenUiLibrary::from_json(prompt_test_mini_json()).unwrap()
  inspect(library.prompt() == first, content="true")
  let synthesized = library.to_spec()
  inspect(synthesized.prompt() == first, content="true")
}

///|
test "prompt includes groups, required and binding markers, defaults, calls" {
  let prompt = prompt_test_mini().prompt()
  assert_true(prompt.contains("### Layout"))
  assert_true(prompt.contains("### Content"))
  assert_true(
    prompt.contains("Root(children: any[], gap?: number) — Page shell"),
  )
  assert_true(
    prompt.contains("start with Root") || prompt.contains("Start with Root."),
  )
  assert_true(
    prompt.contains(
      "Button(label: string, action?: ActionExpression) — A button",
    ),
  )
  assert_true(
    prompt.contains(
      "Input(name: string, value?: $binding<string>) — A text field",
    ),
  )
  assert_true(
    prompt.contains(
      "Props marked `$binding<type>` accept a `$variable` reference",
    ),
  )
  assert_true(prompt.contains("defaults: gap = 8"))
  assert_true(prompt.contains("@Upper(text: string) → string — Upper case"))
  assert_true(prompt.contains("- @Copy(text: string) — Copy text"))
  assert_true(
    prompt.contains("`@ToAssistant`") || prompt.contains("@ToAssistant"),
  )
  let group_at = prompt.find("### Layout").unwrap()
  let content_at = prompt.find("### Content").unwrap()
  inspect(group_at < content_at, content="true")
}

///|
test "prompt option builtin_functions controls the built-in list" {
  let spec = prompt_test_mini()
  let custom_only = spec.prompt(
    options=OpenUiPromptOptions::new(builtin_functions=Some(false)),
  )
  inspect(
    custom_only.contains("@Upper(text: string) → string"),
    content="true",
  )
  inspect(custom_only.contains("Count(values: any[])"), content="false")
  let with_builtins = spec.prompt(
    options=OpenUiPromptOptions::new(builtin_functions=Some(true)),
  )
  inspect(with_builtins.contains("Count(values: any[])"), content="true")
  inspect(
    with_builtins.contains("@Upper(text: string) → string"),
    content="true",
  )
}

///|
test "prompt golden for the small canonical spec" {
  // The vendored fixture prompt is several thousand lines; this small
  // canonical spec exercises every section and keeps the golden reviewable.
  let expected =
    #|You are an AI assistant that responds using openui-lang, a declarative UI language. Your ENTIRE response must be valid openui-lang code — no markdown, no explanations, just openui-lang.
    #|
    #|## Syntax Rules
    #|
    #|1. Each statement is on its own line: `identifier = Expression`
    #|2. `root` is the entry point — every program must define `root = Root(...)`
    #|3. Expressions are: strings ("..."), numbers, booleans (true/false), null, arrays ([...]), objects ({...}), or component calls TypeName(arg1, arg2, ...)
    #|4. Use references for readability: define `name = ...` on one line, then use `name` later
    #|5. EVERY variable (except root) MUST be referenced by at least one other variable. Unreferenced variables are silently dropped and will NOT render. Always include defined variables in their parent's children/items array.
    #|6. Arguments are POSITIONAL (order matters, not names). Write `SomeComp([children], "row", "l")` NOT `SomeComp([children], direction: "row", gap: "l")` — colon syntax is NOT supported and silently breaks
    #|7. Optional arguments can be omitted from the end
    #|- Strings use double quotes with backslash escaping
    #|
    #|## Component Signatures
    #|
    #|Arguments marked with ? are optional. Sub-components can be inline or referenced; prefer references for better streaming.
    #|Props typed `ActionExpression` accept one @step, or Action([@steps...]) for several. See the Action section for available steps (@ToAssistant, @OpenUrl, @Copy).
    #|Props marked `$binding<type>` accept a `$variable` reference for two-way binding.
    #|
    #|### Layout
    #|Root(children: any[], gap?: number) — Page shell
    #|  defaults: gap = 8
    #|Start with Root.
    #|
    #|### Content
    #|Button(label: string, action?: ActionExpression) — A button
    #|Input(name: string, value?: $binding<string>) — A text field
    #|
    #|## Built-in Functions
    #|
    #|@Upper(text: string) → string — Upper case
    #|
    #|## Action — Button Behavior
    #|
    #|An action wires a button click to operations. Pass one @-prefixed step bare, e.g. Button("Ask", @ToAssistant("Tell me more")). Put several steps in Action([...]), e.g. Button("Read", Action([@OpenUrl("https://example.com"), @ToAssistant("Summarize this page")])). Steps execute in order.
    #|Buttons without an action automatically send their label to the assistant (equivalent to @ToAssistant(label)).
    #|
    #|Available steps:
    #|- @ToAssistant(message: string, context?: any)
    #|- @OpenUrl(url: string)
    #|- @Copy(text: string) — Copy text
    #|
    #|Example — simple nav:
    #|```
    #|viewBtn = Button("View", @OpenUrl("https://example.com"))
    #|```
    #|
    #|- An action can be assigned to a variable or inlined: Button("Go", onSubmit) and Button("Go", Action([...])) both work
    #|
    #|## Hoisting & Streaming (CRITICAL)
    #|
    #|openui-lang supports hoisting: a reference can be used BEFORE it is defined. The parser resolves all references after the full input is parsed.
    #|
    #|During streaming, the output is re-parsed on every chunk. Undefined references are temporarily unresolved and appear once their definitions stream in. This creates a progressive top-down reveal — structure first, then data fills in.
    #|
    #|**Recommended statement order for optimal streaming:**
    #|1. `root = Root(...)` — UI shell appears immediately
    #|2. Component definitions — fill in as they stream
    #|3. Data values — leaf content last
    #|
    #|Always write the root = Root(...) statement first so the UI shell appears immediately, even before child data has streamed in.
    #|## Important Rules
    #|- Choose components that best represent the content (tables for comparisons, charts for trends, forms for input, etc.)
    #|
    #|## Final Verification
    #|Before finishing, walk your output and verify:
    #|1. root = Root(...) is the FIRST line (for optimal streaming).
    #|2. Every referenced name is defined. Every defined name (other than root) is reachable from root.
  inspect(prompt_test_mini().prompt(), content=expected)
}
