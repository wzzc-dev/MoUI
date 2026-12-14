///|
fn prompt_tools_test_read(relative : String) -> String raise {
  let candidates = [
    relative,
    "moui_openui/" + relative,
    "../" + relative,
    "../moui_openui/" + relative,
    "../../" + relative,
    "../../moui_openui/" + relative,
    "../../../" + relative,
    "../../../moui_openui/" + relative,
    "../../../../" + relative,
    "../../../../moui_openui/" + relative,
    "../../../../../" + relative,
    "../../../../../moui_openui/" + relative,
    "../../../../../../" + relative,
    "../../../../../../moui_openui/" + relative,
  ]
  for path in candidates {
    if @fs.path_exists(path) {
      return @fs.read_file_to_string(path) catch {
        _ =>
          fail(
            "could not read " +
            path +
            " from test cwd " +
            @env.current_dir().unwrap_or("<unknown>"),
          )
      }
    }
  }
  fail(
    "could not locate " +
    relative +
    " from test cwd " +
    @env.current_dir().unwrap_or("<unknown>"),
  )
}

///|
fn prompt_tools_test_descriptors_json() -> String {
  (
    #|[
    #|  {
    #|    "name": "listTickets",
    #|    "description": "List support tickets, optionally filtered by status.",
    #|    "inputSchema": {
    #|      "type": "object",
    #|      "properties": {
    #|        "status": { "type": "string", "enum": ["open", "closed"] },
    #|        "limit": { "type": "integer" }
    #|      },
    #|      "required": ["status"]
    #|    },
    #|    "outputSchema": {
    #|      "type": "object",
    #|      "properties": {
    #|        "rows": { "type": "array", "items": { "$ref": "#/$defs/Ticket" } },
    #|        "total": { "type": "integer" }
    #|      },
    #|      "required": ["rows", "total"]
    #|    },
    #|    "annotations": { "readOnlyHint": true }
    #|  },
    #|  {
    #|    "name": "createTicket",
    #|    "description": "Create a support ticket.",
    #|    "inputSchema": {
    #|      "type": "object",
    #|      "properties": {
    #|        "title": { "type": "string" },
    #|        "body": { "type": "string" }
    #|      },
    #|      "required": ["title"]
    #|    },
    #|    "outputSchema": {
    #|      "type": "object",
    #|      "properties": {
    #|        "id": { "type": "integer" },
    #|        "title": { "type": "string" }
    #|      },
    #|      "required": ["id", "title"]
    #|    },
    #|    "annotations": { "destructiveHint": true }
    #|  }
    #|]
  )
}

///|
fn prompt_tools_test_tools() -> Array[OpenUiToolDescriptor] {
  match OpenUiToolDescriptor::parse_many(prompt_tools_test_descriptors_json()) {
    Ok(value) => value
    Err(message) => abort(message)
  }
}

///|
fn prompt_tools_test_tool_examples() -> Array[String] {
  [
    "listTickets({\"status\": \"open\"}) -> {\"rows\": [{\"id\": 1, \"title\": \"Login fails\"}], \"total\": 1}",
    "createTicket({\"title\": \"Login fails\", \"body\": \"SSO redirect loops\"}) -> {\"id\": 2, \"title\": \"Login fails\"}",
  ]
}

///|
test "tool descriptors accept bare names and upstream object shapes" {
  let bare = OpenUiToolDescriptor::parse("\"listTickets\"").unwrap()
  inspect(bare.name, content="listTickets")
  inspect(bare.description is None, content="true")
  inspect(bare.input_schema.to_debug_text(), content="{}")
  inspect(bare.output_schema.to_debug_text(), content="{}")
  inspect(bare.annotations.to_debug_text(), content="{}")
  let descriptor = OpenUiToolDescriptor::parse(
    (
      #|{
      #|  "name": "listTickets",
      #|  "description": "List support tickets",
      #|  "inputSchema": { "type": "object" },
      #|  "outputSchema": { "type": "array" },
      #|  "annotations": { "readOnlyHint": true }
      #|}
    ),
  ).unwrap()
  inspect(descriptor.name, content="listTickets")
  match descriptor.description {
    Some(value) => inspect(value, content="List support tickets")
    None => fail("expected a description")
  }
  match descriptor.input_schema.object_get("type").as_string() {
    Some(value) => inspect(value, content="object")
    None => fail("expected an input schema type")
  }
  match descriptor.output_schema.object_get("type").as_string() {
    Some(value) => inspect(value, content="array")
    None => fail("expected an output schema type")
  }
  inspect(descriptor.annotations.to_debug_text(), content="{readOnlyHint:true}")
  let many = prompt_tools_test_tools()
  inspect(many.length(), content="2")
  inspect(many[1].name, content="createTicket")
}

///|
test "tool descriptor parsing reports malformed descriptors" {
  let missing_name = OpenUiToolDescriptor::parse("{}")
  match missing_name {
    Ok(_) => fail("expected a missing-name error")
    Err(message) => assert_true(message.contains("missing name"))
  }
  let wrong_name = OpenUiToolDescriptor::parse("{\"name\": 3}")
  match wrong_name {
    Ok(_) => fail("expected a non-string-name error")
    Err(message) => assert_true(message.contains("name must be a string"))
  }
  let bad_array = OpenUiToolDescriptor::parse_many("{}")
  match bad_array {
    Ok(_) => fail("expected a non-array error")
    Err(message) => assert_true(message.contains("JSON array"))
  }
}

///|
test "prompt infers tool calls and bindings from tools and emits examples" {
  let tools = prompt_tools_test_tools()
  let prompt = prompt_test_mini().prompt(
    options=OpenUiPromptOptions::new(
      tools~,
      tool_examples=prompt_tools_test_tool_examples(),
    ),
  )
  assert_true(prompt.contains("## Query — Live Data Fetching"))
  assert_true(prompt.contains("## Mutation — Write Operations"))
  assert_true(prompt.contains("Declare mutable state with `$varName"))
  assert_true(prompt.contains("- @Set(name: string, value: any)"))
  assert_true(prompt.contains("### listTickets"))
  assert_true(
    prompt.contains("- input: {limit?: integer, status: \"open\" | \"closed\"}"),
  )
  assert_true(prompt.contains("- output: {rows: Ticket[], total: integer}"))
  assert_true(prompt.contains("- annotations: {\"readOnlyHint\": true}"))
  assert_true(prompt.contains("### Tool Examples"))
  assert_true(
    prompt.contains(
      "listTickets({\"status\": \"open\"}) -> {\"rows\": [{\"id\": 1, \"title\": \"Login fails\"}], \"total\": 1}",
    ),
  )
  let builtins_at = prompt.find("## Built-in Functions").unwrap()
  let tools_at = prompt.find("## Tools").unwrap()
  let query_at = prompt.find("## Query — Live Data Fetching").unwrap()
  inspect(builtins_at < tools_at && tools_at < query_at, content="true")
}

///|
test "explicit prompt options win over tool defaults" {
  let tools = prompt_tools_test_tools()
  let no_calls = prompt_test_mini().prompt(
    options=OpenUiPromptOptions::new(
      tools~,
      tool_calls=Some(false),
      bindings=Some(false),
    ),
  )
  assert_true(no_calls.contains("## Tools"))
  inspect(no_calls.contains("## Query — Live Data Fetching"), content="false")
  inspect(
    no_calls.contains("## Mutation — Write Operations"),
    content="false",
  )
  inspect(no_calls.contains("- @Run("), content="false")
  inspect(no_calls.contains("- @Set("), content="false")
  let bindings_only = prompt_test_mini().prompt(
    options=OpenUiPromptOptions::new(
      tools~,
      tool_calls=Some(false),
      bindings=Some(true),
    ),
  )
  inspect(
    bindings_only.contains("## Query — Live Data Fetching"),
    content="false",
  )
  assert_true(bindings_only.contains("- @Set(name: string, value: any)"))
}

///|
test "prompt omits the tool section when tools are empty" {
  let prompt = prompt_test_mini().prompt(
    options=OpenUiPromptOptions::new(tool_examples=[
      "listTickets({\"status\": \"open\"}) -> {}",
    ]),
  )
  inspect(prompt.contains("## Tools"), content="false")
  inspect(prompt.contains("### Tool Examples"), content="false")
  inspect(
    prompt.contains("listTickets({\"status\": \"open\"})"),
    content="false",
  )
}

///|
test "prompt golden for the full vendored library with tools" {
  let library_json = prompt_tools_test_read("testdata/openui-1.0/library.json")
  let spec = match OpenUiLibrarySpec::parse(library_json) {
    Ok(value) => value
    Err(errors) => {
      let messages : Array[String] = []
      for error in errors {
        messages.push(error.summary())
      }
      abort(messages.join("; "))
    }
  }
  let tools = prompt_tools_test_tools()
  let options = OpenUiPromptOptions::new(
    tools~,
    tool_examples=prompt_tools_test_tool_examples(),
  )
  let prompt = spec.prompt(options~)
  assert_true(prompt.contains("### listTickets"))
  assert_true(prompt.contains("### createTicket"))
  assert_true(prompt.contains("Stack(children: any[], direction?"))
  assert_true(prompt.contains("CopyToClipboard(text: string)"))
  assert_true(prompt.contains("## Query — Live Data Fetching"))
  assert_true(prompt.contains("## Mutation — Write Operations"))
  let library = match OpenUiLibrary::from_json(library_json) {
    Ok(value) => value
    Err(errors) => {
      let messages : Array[String] = []
      for error in errors {
        messages.push(error.summary())
      }
      abort(messages.join("; "))
    }
  }
  inspect(library.prompt(options~) == prompt, content="true")
  let expected = prompt_tools_test_read(
    "testdata/prompt/full-library.prompt.txt",
  )
  if prompt != expected {
    fail(
      "full-library prompt differs from the checked-in golden (actual " +
      prompt.length().to_string() +
      " bytes, golden " +
      expected.length().to_string() +
      " bytes)",
    )
  }
  inspect(true, content="true")
}
