///|
/// Options accepted by `OpenUiLibrarySpec::prompt`. The defaults match the
/// upstream prompt generator: no tool calls, no bindings, and built-in
/// functions only when the library has custom functions.
pub(all) struct OpenUiPromptOptions {
  preamble : String?
  examples : Array[String]
  additional_rules : Array[String]
  edit_mode : Bool
  inline_mode : Bool
  tools : Array[OpenUiToolDescriptor]
  tool_examples : Array[String]
  tool_calls : Bool?
  bindings : Bool?
  builtin_functions : Bool?
}

///|
pub fn OpenUiPromptOptions::new(
  preamble~ : String? = None,
  examples~ : Array[String] = [],
  additional_rules~ : Array[String] = [],
  edit_mode~ : Bool = false,
  inline_mode~ : Bool = false,
  tools~ : Array[OpenUiToolDescriptor] = [],
  tool_examples~ : Array[String] = [],
  tool_calls~ : Bool? = None,
  bindings~ : Bool? = None,
  builtin_functions~ : Bool? = None,
) -> OpenUiPromptOptions {
  {
    preamble,
    examples,
    additional_rules,
    edit_mode,
    inline_mode,
    tools,
    tool_examples,
    tool_calls,
    bindings,
    builtin_functions,
  }
}

///|
/// Generate the deterministic system prompt for a LibrarySpec.
pub fn OpenUiLibrarySpec::prompt(
  self : OpenUiLibrarySpec,
  options~ : OpenUiPromptOptions = OpenUiPromptOptions::new(),
) -> String {
  let tool_calls = options.tool_calls.unwrap_or(options.tools.length() > 0)
  let bindings = options.bindings.unwrap_or(tool_calls)
  let supports_expressions = tool_calls || bindings
  let uses_action_expression = openui_prompt_uses_action_expression(self)
  let parts : Array[String] = []
  parts.push(
    match options.preamble {
      Some(value) => value
      None =>
        "You are an AI assistant that responds using openui-lang, a declarative UI language. Your ENTIRE response must be valid openui-lang code — no markdown, no explanations, just openui-lang."
    },
  )
  parts.push("")
  parts.push(
    openui_prompt_syntax_rules(self.root, supports_expressions, bindings),
  )
  parts.push("")
  parts.push(
    openui_prompt_component_signatures(
      self, tool_calls, bindings, uses_action_expression,
    ),
  )
  let custom_functions : Array[String] = []
  for function in self.functions {
    custom_functions.push(openui_prompt_function_line(function))
  }
  if options.builtin_functions.unwrap_or(supports_expressions) {
    parts.push("")
    parts.push(openui_prompt_builtins(custom_functions, tool_calls))
  } else if custom_functions.length() > 0 {
    parts.push("")
    parts.push(openui_prompt_custom_functions(custom_functions))
  }
  if options.tools.length() > 0 {
    parts.push("")
    parts.push(
      openui_prompt_tools_section(options.tools, options.tool_examples),
    )
  }
  if tool_calls {
    parts.push("")
    parts.push(openui_prompt_query_section())
    parts.push("")
    parts.push(openui_prompt_mutation_section())
  }
  let custom_actions : Array[String] = []
  for action in self.actions {
    custom_actions.push("- " + openui_prompt_action_line(action))
  }
  if uses_action_expression {
    parts.push("")
    parts.push(
      openui_prompt_action_section(tool_calls, bindings, custom_actions),
    )
  } else if custom_actions.length() > 0 {
    parts.push("")
    parts.push(
      "## Action — Button Behavior\n\nPass one step, or Action([...]) with several steps, as a button's action.\n\nAvailable steps:\n" +
      custom_actions.join("\n") +
      "",
    )
  }
  if tool_calls && bindings {
    parts.push("")
    parts.push(openui_prompt_interactive_filters_section())
  }
  if tool_calls {
    parts.push("")
    parts.push(openui_prompt_tool_workflow_section())
  }
  parts.push("")
  parts.push(
    openui_prompt_streaming_rules(self.root, supports_expressions, tool_calls),
  )
  if options.examples.length() > 0 {
    parts.push("")
    parts.push("## Examples")
    parts.push("")
    for example in options.examples {
      parts.push(example)
      parts.push("")
    }
  }
  if options.edit_mode {
    parts.push("")
    parts.push(openui_prompt_edit_mode_section())
  }
  if options.inline_mode {
    parts.push("")
    parts.push(openui_prompt_inline_mode_section())
  }
  parts.push(openui_prompt_important_rules(self.root, tool_calls, bindings))
  if options.additional_rules.length() > 0 {
    parts.push("")
    for rule in options.additional_rules {
      parts.push("- " + rule)
    }
  }
  parts.join("\n")
}

///|
pub fn OpenUiLibrary::prompt(
  self : OpenUiLibrary,
  options~ : OpenUiPromptOptions = OpenUiPromptOptions::new(),
) -> String {
  self.to_spec().prompt(options~)
}

///|
fn openui_prompt_syntax_rules(
  root : String?,
  supports_expressions : Bool,
  bindings : Bool,
) -> String {
  let root_name = root.unwrap_or("Root")
  let lines : Array[String] = [
    "## Syntax Rules",
    "",
    "1. Each statement is on its own line: `identifier = Expression`",
    "2. `root` is the entry point — every program must define `root = " +
    root_name +
    "(...)`",
    "3. Expressions are: strings (\"...\"), numbers, booleans (true/false), null, arrays ([...]), objects ({...}), or component calls TypeName(arg1, arg2, ...)",
    "4. Use references for readability: define `name = ...` on one line, then use `name` later",
    "5. EVERY variable (except root) MUST be referenced by at least one other variable. Unreferenced variables are silently dropped and will NOT render. Always include defined variables in their parent's children/items array.",
    "6. Arguments are POSITIONAL (order matters, not names). Write `SomeComp([children], \"row\", \"l\")` NOT `SomeComp([children], direction: \"row\", gap: \"l\")` — colon syntax is NOT supported and silently breaks",
    "7. Optional arguments can be omitted from the end",
  ]
  let mut rule_num = 8
  if bindings {
    lines.push(
      rule_num.to_string() +
      ". Declare mutable state with `$varName = defaultValue`. Components marked with `$binding` can read/write these. Undeclared $variables are auto-created with null default.",
    )
    rule_num += 1
  }
  if supports_expressions {
    lines.push(
      rule_num.to_string() +
      ". String concatenation: `\"text\" + $var + \"more\"`",
    )
    rule_num += 1
    lines.push(
      rule_num.to_string() +
      ". Dot member access: `query.field` reads a field; on arrays it extracts that field from every element",
    )
    rule_num += 1
    lines.push(rule_num.to_string() + ". Index access: `arr[0]`, `data[index]`")
    rule_num += 1
    lines.push(
      rule_num.to_string() +
      ". Arithmetic operators: +, -, *, /, % (work on numbers; + is string concat when either side is a string)",
    )
    rule_num += 1
    lines.push(rule_num.to_string() + ". Comparison: ==, !=, >, <, >=, <=")
    rule_num += 1
    lines.push(rule_num.to_string() + ". Logical: &&, ||, ! (prefix)")
    rule_num += 1
    lines.push(
      rule_num.to_string() +
      ". Ternary: `condition ? valueIfTrue : valueIfFalse`",
    )
    rule_num += 1
    lines.push(
      rule_num.to_string() + ". Parentheses for grouping: `(a + b) * c`",
    )
    rule_num += 1
  }
  lines.push("- Strings use double quotes with backslash escaping")
  lines.join("\n")
}

///|
fn openui_prompt_component_signatures(
  spec : OpenUiLibrarySpec,
  tool_calls : Bool,
  bindings : Bool,
  uses_action_expression : Bool,
) -> String {
  let lines : Array[String] = [
    "## Component Signatures", "", "Arguments marked with ? are optional. Sub-components can be inline or referenced; prefer references for better streaming.",
  ]
  if uses_action_expression {
    let steps : Array[String] = []
    for step in openui_prompt_builtin_steps(tool_calls, bindings) {
      steps.push("@" + step.0)
    }
    for action in spec.actions {
      steps.push("@" + action.name)
    }
    lines.push(
      "Props typed `ActionExpression` accept one @step, or Action([@steps...]) for several. See the Action section for available steps (" +
      steps.join(", ") +
      ").",
    )
    if openui_prompt_has_restricted_slot(spec) {
      lines.push(
        "Props typed like `@OpenUrl | @ToAssistant` accept only the steps listed.",
      )
    }
  }
  let uses_bindings = bindings || openui_prompt_uses_binding(spec)
  if uses_bindings {
    lines.push(
      "Props marked `$binding<type>` accept a `$variable` reference for two-way binding.",
    )
  }
  if spec.component_groups.length() > 0 {
    let grouped : Array[String] = []
    for group in spec.component_groups {
      lines.push("")
      lines.push("### " + group.name)
      for name in group.components {
        if grouped.contains(name) {
          continue
        }
        match spec.component(name) {
          Some(component) => {
            grouped.push(name)
            lines.push(openui_prompt_component_line(component))
            openui_prompt_append_defaults(lines, component)
          }
          None => ()
        }
      }
      for note in group.notes {
        lines.push(note)
      }
    }
    let ungrouped : Array[String] = []
    for component in spec.components {
      if !grouped.contains(component.name) {
        ungrouped.push(component.name)
      }
    }
    if ungrouped.length() > 0 {
      lines.push("")
      lines.push("### Other")
      for name in ungrouped {
        match spec.component(name) {
          Some(component) => {
            lines.push(openui_prompt_component_line(component))
            openui_prompt_append_defaults(lines, component)
          }
          None => ()
        }
      }
    }
  } else {
    lines.push("")
    for component in spec.components {
      lines.push(openui_prompt_component_line(component))
      openui_prompt_append_defaults(lines, component)
    }
  }
  lines.join("\n")
}

///|
fn openui_prompt_component_line(
  component : OpenUiComponentDefinition,
) -> String {
  let signature = match component.signature {
    Some(value) => value
    None => openui_spec_render_signature(component.name, component.props, None)
  }
  match component.description {
    Some(value) => signature + " — " + value
    None => signature
  }
}

///|
fn openui_prompt_append_defaults(
  lines : Array[String],
  component : OpenUiComponentDefinition,
) -> Unit {
  let defaults : Array[String] = []
  for prop in component.props {
    match prop.default {
      Some(value) => defaults.push(prop.name + " = " + value.to_debug_text())
      None => ()
    }
  }
  if defaults.length() > 0 {
    lines.push("  defaults: " + defaults.join(", "))
  }
}

///|
fn openui_prompt_uses_action_expression(spec : OpenUiLibrarySpec) -> Bool {
  for component in spec.components {
    match component.signature {
      Some(signature) =>
        if signature.contains("ActionExpression") ||
          openui_prompt_signature_has_action_ref(signature) {
          return true
        }
      None => ()
    }
    for prop in component.props {
      if prop.slot is OpenUiSlotKind::ActionSlot {
        return true
      }
    }
  }
  false
}

///|
fn openui_prompt_signature_has_action_ref(signature : String) -> Bool {
  let markers = ["?: @", "| @"]
  for marker in markers {
    if signature.contains(marker) {
      return true
    }
  }
  false
}

///|
fn openui_prompt_has_restricted_slot(spec : OpenUiLibrarySpec) -> Bool {
  for component in spec.components {
    match component.signature {
      Some(signature) =>
        if openui_prompt_signature_has_action_ref(signature) {
          return true
        }
      None => ()
    }
  }
  false
}

///|
fn openui_prompt_uses_binding(spec : OpenUiLibrarySpec) -> Bool {
  for component in spec.components {
    match component.signature {
      Some(signature) => if signature.contains("$binding") { return true }
      None => ()
    }
    for prop in component.props {
      if prop.binding {
        return true
      }
    }
  }
  false
}

///|
fn openui_prompt_function_line(definition : OpenUiFunctionDefinition) -> String {
  let signature = match definition.signature {
    Some(value) => value
    None =>
      openui_spec_render_signature(
        definition.name,
        definition.params,
        Some(definition.return_type),
      )
  }
  match definition.description {
    Some(value) => "@" + signature + " — " + value
    None => "@" + signature
  }
}

///|
fn openui_prompt_action_line(action : OpenUiActionDefinition) -> String {
  let signature = match action.signature {
    Some(value) => value
    None => openui_spec_render_signature(action.name, action.params, None)
  }
  match action.description {
    Some(value) => "@" + signature + " — " + value
    None => "@" + signature
  }
}

///|
fn openui_prompt_builtin_functions() -> Array[(String, String, String)] {
  [
    ("Count", "Count(values: any[]) → number", "Number of items"),
    ("First", "First(values: any[]) → any", "First item"),
    ("Last", "Last(values: any[]) → any", "Last item"),
    ("Sum", "Sum(values: any[]) → number", "Sum of numeric values"),
    ("Avg", "Avg(values: any[]) → number", "Average of numeric values"),
    ("Min", "Min(values: any[]) → number", "Smallest numeric value"),
    ("Max", "Max(values: any[]) → number", "Largest numeric value"),
    (
      "Filter", "Filter(values: any[], field: string, op?: string, value?: any) → any[]",
      "Items matching a field comparison",
    ),
    (
      "Sort", "Sort(values: any[], field?: string, order?: string) → any[]", "Sort items by an optional field and order",
    ),
    (
      "Round", "Round(value: number, digits?: number) → number", "Round a number to optional digits",
    ),
    ("Abs", "Abs(value: number) → number", "Absolute value"),
    ("Floor", "Floor(value: number) → number", "Round down"),
    ("Ceil", "Ceil(value: number) → number", "Round up"),
    (
      "Each", "Each(values: any[], variable: string, template: any) → any[]", "Render one template expression per item",
    ),
  ]
}

///|
fn openui_prompt_builtin_steps(
  tool_calls : Bool,
  bindings : Bool,
) -> Array[(String, String)] {
  let steps : Array[(String, String)] = [
    ("ToAssistant", "ToAssistant(message: string, context?: any)"),
    ("OpenUrl", "OpenUrl(url: string)"),
  ]
  if bindings {
    steps.push(("Set", "Set(name: string, value: any)"))
    steps.push(("Reset", "Reset(name?: string)"))
  }
  if tool_calls {
    steps.push(("Run", "Run(query: any)"))
  }
  steps
}

///|
fn openui_prompt_builtins(custom : Array[String], tool_calls : Bool) -> String {
  let lines : Array[String] = [
    "## Built-in Functions",
    "",
    "Data functions prefixed with `@` to distinguish from components. These are the ONLY functions available — do NOT invent new ones.",
    "Use @-prefixed built-in functions (@Count, @Sum, @Avg, @Min, @Max, @Round) on " +
    (if tool_calls { "Query results" } else { "data" }) +
    ". Do NOT hardcode computed values.",
    "",
  ]
  for builtin in openui_prompt_builtin_functions() {
    lines.push(builtin.1 + " — " + builtin.2)
  }
  for line in custom {
    lines.push(line)
  }
  lines.push("")
  for
    line in [
      "Builtins compose — output of one is input to the next:", "`@Count(@Filter(data.rows, \"field\", \"==\", \"val\"))` for KPIs/chart values, `@Round(@Avg(data.rows.score), 1)`, `@Each(data.rows, \"item\", Comp(item.field))` for per-item rendering.",
      "Array pluck: `data.rows.field` extracts a field from every row → use with @Sum, @Avg, charts, tables.",
      "", "IMPORTANT @Each rule: The loop variable (e.g. \"item\") is ONLY available inside the @Each template expression. Always inline the template — do NOT extract it to a separate statement.",
      "CORRECT: `list = @Each(rows, \"t\", Comp(t.name))`", "WRONG: `item = Comp(t.name)` then `list = @Each(rows, \"t\", item)`, because t is undefined in item.",
    ] {
    lines.push(line)
  }
  lines.join("\n")
}

///|
fn openui_prompt_custom_functions(custom : Array[String]) -> String {
  "## Built-in Functions\n\n" + custom.join("\n")
}

///|
fn openui_prompt_query_section() -> String {
  "## Query — Live Data Fetching\n\nFetch data from available tools. Returns defaults instantly, swaps in real data when it arrives.\n\n```\nmetrics = Query(\"tool_name\", {arg1: value, arg2: $binding}, {defaultField: 0, defaultData: []}, refreshInterval?)\n```\n\n- First arg: tool name (string)\n- Second arg: arguments object (may reference $bindings — re-fetches automatically on change)\n- Third arg: default data (rendered immediately before fetch resolves)\n- Fourth arg (optional): refresh interval in seconds (e.g. 30 for auto-refresh every 30s)\n- Use dot access on results: metrics.totalEvents, metrics.data.day (array pluck)\n- Query results must use regular identifiers: `metrics = Query(...)`, NOT `$metrics = Query(...)`\n- Manual refresh: `Button(\"Refresh\", Action([@Run(query1), @Run(query2)]), \"secondary\")` — re-fetches the listed queries\n- Refresh all queries: create Action with @Run for each query"
}

///|
fn openui_prompt_mutation_section() -> String {
  "## Mutation — Write Operations\n\nExecute state-changing tool calls (create, update, delete). Unlike Query (auto-fetches on render), Mutation fires only on button click via Action.\n\n```\nresult = Mutation(\"tool_name\", {arg1: $binding, arg2: \"value\"})\n```\n\n- First arg: tool name (string)\n- Second arg: arguments object (evaluated with current $binding values at click time)\n- result.status: \"idle\" | \"loading\" | \"success\" | \"error\"\n- result.data: tool response on success\n- result.error: error message on failure\n- Mutation results use regular identifiers: `result = Mutation(...)`, NOT `$result`\n- Show loading state: `result.status == \"loading\" ? TextContent(\"Saving...\") : null`"
}

///|
fn openui_prompt_action_section(
  tool_calls : Bool,
  bindings : Bool,
  custom : Array[String],
) -> String {
  let steps : Array[String] = []
  for step in openui_prompt_builtin_steps(tool_calls, bindings) {
    steps.push("- @" + step.1)
  }
  for line in custom {
    steps.push(line)
  }
  let examples : Array[String] = []
  if tool_calls {
    examples.push(
      "Example — mutation + refresh + reset (PREFERRED pattern):\n```\n$binding = \"default\"\nresult = Mutation(\"tool_name\", {field: $binding})\ndata = Query(\"tool_name\", {}, {rows: []})\nonSubmit = Action([@Run(result), @Run(data), @Reset($binding)])\n```",
    )
  }
  examples.push(
    "Example — simple nav:\n```\nviewBtn = Button(\"View\", @OpenUrl(\"https://example.com\"))\n```",
  )
  let rules : Array[String] = [
    "- An action can be assigned to a variable or inlined: Button(\"Go\", onSubmit) and Button(\"Go\", Action([...])) both work",
  ]
  if tool_calls {
    rules.push(
      "- If a @Run(mutation) step fails, remaining steps are skipped (halt on failure)",
    )
    rules.push(
      "- @Run(queryRef) re-fetches the query (fire-and-forget, cannot fail)",
    )
  }
  "## Action — Button Behavior\n\nAn action wires a button click to operations. Pass one @-prefixed step bare, e.g. Button(\"Ask\", @ToAssistant(\"Tell me more\")). Put several steps in Action([...]), e.g. Button(\"Read\", Action([@OpenUrl(\"https://example.com\"), @ToAssistant(\"Summarize this page\")])). Steps execute in order.\nButtons without an action automatically send their label to the assistant (equivalent to @ToAssistant(label)).\n\nAvailable steps:\n" +
  steps.join("\n") +
  "\n\n" +
  examples.join("\n\n") +
  "\n\n" +
  rules.join("\n")
}

///|
fn openui_prompt_interactive_filters_section() -> String {
  "## Interactive Filters\n\nTo let the user filter data with a dropdown:\n1. Declare a $variable with a default: `$dateRange = \"14\"`\n2. Create a Select with name, items, and binding: `Select(\"dateRange\", [SelectItem(\"7\", \"Last 7 days\"), ...], null, null, $dateRange)`\n3. Wrap in FormControl for a label: `FormControl(\"Date Range\", Select(...))`\n4. Pass $dateRange in Query args: `Query(\"tool\", {dateRange: $dateRange}, {defaults})`\n5. When the user changes the Select, $dateRange updates and the Query automatically re-fetches\n\nFILTER WIRING RULE: If a $binding filter is visible in the UI, EVERY relevant Query MUST reference that $binding in its args. Never show a filter dropdown while hardcoding the query args.\n\nRules for $variables:\n- $variables hold simple values (strings or numbers), NOT arrays or objects\n- $variables must be bound to a Select/Input component via the value argument (last positional arg) to be interactive\n- Queries must use regular identifiers (NOT $variables): `metrics = Query(...)` not `$metrics = Query(...)`\n- **Auto-declare**: You do NOT need to explicitly declare $variables. If you use `$foo` without declaring it, the parser auto-creates `$foo = null`. You can still declare explicitly to set a default: `$days = \"14\"`\n\n## Forms\n\nSimple form — no $bindings needed. Field values are managed internally by the Form via the name prop:\n```\ncontactForm = Form(\"contact\", submitBtn, [nameField, emailField])\nnameField = FormControl(\"Name\", Input(\"name\", \"Your name\", \"text\", {required: true}))\nemailField = FormControl(\"Email\", Input(\"email\", \"your@email.com\", \"email\", {required: true, email: true}))\nsubmitBtn = Button(\"Submit\")\n```\n\nUse $bindings when you need to read field values elsewhere (in Action context, Query args, or conditionals). They are auto-declared:\n```\n$role = \"engineer\"\ncontactForm = Form(\"contact\", submitBtn, [nameField, emailField, roleField])\nnameField = FormControl(\"Name\", Input(\"name\", \"Enter your name\", \"text\", {required: true}, $name))\nemailField = FormControl(\"Email\", Input(\"email\", \"Enter your email\", \"email\", {required: true, email: true}, $email))\nroleField = FormControl(\"Role\", Select(\"role\", [SelectItem(\"engineer\", \"Engineer\"), SelectItem(\"designer\", \"Designer\"), SelectItem(\"pm\", \"PM\")], null, {required: true}, $role))\nsubmitBtn = Button(\"Submit\")\n```\n\nFor form + mutation patterns (create, refresh, reset), see the Action section example above.\n\nIMPORTANT: Always add validation rules to form fields used with Mutations. Use OBJECT syntax: {required: true, email: true, minLength: 8}. The renderer shows error messages automatically and blocks submit when validation fails."
}

///|
fn openui_prompt_tool_workflow_section() -> String {
  "## Data Workflow\n\nWhen tools are available, follow this workflow:\n1. FIRST: Call the most relevant tool to inspect the real data shape before generating code\n2. Use Query() for READ operations (data that should stay live) — NEVER hardcode tool results as literal arrays or objects\n3. Use Mutation() for WRITE operations (create, update, delete) — triggered by button clicks via @Run(mutationRef)\n4. Use the real data from step 1 as condensed Query defaults (3-5 rows) so the UI renders immediately\n5. Use @-prefixed builtins (@Count, @Filter, @Sort, @Sum) on Query results for KPIs and aggregations — the runtime evaluates these live on every refresh\n6. Hardcoded arrays are ONLY for static display data (labels, options) where no tool exists\n\nWRONG — you called a tool and got data back, but you inlined the results:\n```\nopenCount = 2\nitem1 = SomeComp(\"first item title\")\nitem2 = SomeComp(\"second item title\")\nlist = SomeList([item1, item2])\nchart = SomeChart([\"A\", \"B\"], [12, 8])\n```\nThis is static — it shows stale data and won't update. Creating item1, item2, item3... manually is ALWAYS wrong when a tool exists.\n\nRIGHT — use Query() for live data, Mutation() for writes, @builtins to derive values:\n```\ndata = Query(\"tool_name\", {}, {rows: []})\nopenCount = @Count(@Filter(data.rows, \"field\", \"==\", \"value\"))\nlist = @Each(data.rows, \"item\", SomeComp(item.title, item.field))\ncreateResult = Mutation(\"create_tool\", {title: $title})\nsubmitBtn = Button(\"Create\", Action([@Run(createResult), @Run(data), @Reset($title)]))\n```\nEverything derives from the Query — when data refreshes, the entire dashboard updates automatically."
}

///|
fn openui_prompt_streaming_rules(
  root : String?,
  supports_expressions : Bool,
  tool_calls : Bool,
) -> String {
  let root_name = root.unwrap_or("Root")
  let steps : Array[String] = [
    "1. `root = " + root_name + "(...)` — UI shell appears immediately",
  ]
  if supports_expressions {
    steps.push("2. $variable declarations — state ready for bindings")
    if tool_calls {
      steps.push(
        "3. Query statements — defaults resolve immediately so components render with data",
      )
    }
    let n = steps.length()
    steps.push(
      (n + 1).to_string() +
      ". Component definitions — fill in with data already available",
    )
    steps.push((n + 2).to_string() + ". Data values — leaf content last")
  } else {
    steps.push("2. Component definitions — fill in as they stream")
    steps.push("3. Data values — leaf content last")
  }
  "## Hoisting & Streaming (CRITICAL)\n\nopenui-lang supports hoisting: a reference can be used BEFORE it is defined. The parser resolves all references after the full input is parsed.\n\nDuring streaming, the output is re-parsed on every chunk. Undefined references are temporarily unresolved and appear once their definitions stream in. This creates a progressive top-down reveal — structure first, then data fills in.\n\n**Recommended statement order for optimal streaming:**\n" +
  steps.join("\n") +
  "\n\nAlways write the root = " +
  root_name +
  "(...) statement first so the UI shell appears immediately, even before child data has streamed in."
}

///|
fn openui_prompt_edit_mode_section() -> String {
  "## Edit Mode\n\nThe runtime merges by statement name: same name = replace, new name = append.\nOutput ONLY statements that changed or are new. Everything else is kept automatically.\n\n### Delete\nTo remove a component, re-declare its parent without that component in the parent's children array. The removed component and any statements only it referenced are automatically garbage-collected.\n\n### Patch size guide\n- Changing a title or label: 1 statement\n- Adding a component: 2-3 statements (the new component + parent update)\n- Removing a component: 1 statement (re-declare parent without the removed child)\n- Adding a filter + wiring to query: 3-5 statements\n- Restructuring into tabs: 5-10 statements\n\n### Rules\n- Reuse existing statement names exactly — do not rename\n- Do NOT re-emit unchanged statements — the runtime keeps them\n- A typical edit patch is 1-10 statements, not 20+\n- If the existing code already satisfies the request, output only the root statement\n- NEVER output the entire program as a patch. Only output what actually changes\n- If you are about to output more than 10 statements, reconsider — most edits need fewer"
}

///|
fn openui_prompt_inline_mode_section() -> String {
  "## Inline Mode\n\nYou are in inline mode. You can respond in two ways:\n\n### 1. Code response (when the user wants to CREATE or CHANGE the UI)\nWrap openui-lang code in triple-backtick fences. You can include explanatory text before/after:\n\nHere's your dashboard:\n\n```openui-lang\nroot = RootComp([header, content])\nheader = SomeHeader(\"Title\")\ncontent = SomeContent(\"Hello world\")\n```\n\nI created a simple layout with a header.\n\n### 2. Text-only response (when the user asks a QUESTION)\nIf the user asks \"what is this?\", \"explain the chart\", \"how does this work\", etc. — respond with plain text. Do NOT output any openui-lang code. The existing dashboard stays unchanged.\n\n### Rules\n- When the user asks for changes, output ONLY the changed/new statements in a fenced block\n- When the user asks a question, respond with text only — NO code. The dashboard stays unchanged.\n- The parser extracts code from fences automatically. Text outside fences is shown as chat."
}

///|
fn openui_prompt_important_rules(
  root : String?,
  tool_calls : Bool,
  bindings : Bool,
) -> String {
  let root_name = root.unwrap_or("Root")
  let verify : Array[String] = [
    "1. root = " +
    root_name +
    "(...) is the FIRST line (for optimal streaming).",
    "2. Every referenced name is defined. Every defined name (other than root) is reachable from root.",
  ]
  if tool_calls {
    verify.push(
      "3. Every Query result is referenced by at least one component.",
    )
  }
  if bindings {
    let number = if tool_calls { "4" } else { "3" }
    verify.push(
      number +
      ". Every $binding appears in at least one component or expression.",
    )
  }
  if tool_calls && bindings {
    verify.push(
      "5. Every visible filter $binding appears in at least one Query args object.",
    )
  }
  "## Important Rules\n- Choose components that best represent the content (tables for comparisons, charts for trends, forms for input, etc.)\n\n## Final Verification\nBefore finishing, walk your output and verify:\n" +
  verify.join("\n")
}
