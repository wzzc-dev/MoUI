///|
fn spec_test_json() -> String {
  (
    #|{
    #|  "id": "support",
    #|  "version": "1.2.0",
    #|  "root": "Card",
    #|  "schema": {
    #|    "properties": {
    #|      "Card": { "$ref": "#/$defs/Card" },
    #|      "Button": { "$ref": "#/$defs/Button" },
    #|      "Text": { "$ref": "#/$defs/Text" },
    #|      "Input": { "$ref": "#/$defs/Input" }
    #|    },
    #|    "$defs": {
    #|      "Card": {
    #|        "type": "object",
    #|        "description": "A titled container",
    #|        "properties": {
    #|          "title": { "type": "string" },
    #|          "children": {
    #|            "type": "array",
    #|            "items": { "anyOf": [
    #|              { "$ref": "#/$defs/Card" },
    #|              { "$ref": "#/$defs/Button" },
    #|              { "$ref": "#/$defs/Text" },
    #|              { "$ref": "#/$defs/Input" }
    #|            ] }
    #|          },
    #|          "tone": { "type": "string", "enum": ["plain", "accent"], "default": "plain" }
    #|        },
    #|        "required": ["title"]
    #|      },
    #|      "Button": {
    #|        "type": "object",
    #|        "description": "A clickable button",
    #|        "properties": {
    #|          "label": { "type": "string" },
    #|          "action": { "$ref": "#/$defs/ActionExpression" },
    #|          "share": { "anyOf": [
    #|            { "$ref": "#/$defs/CopyToClipboard" }
    #|          ] }
    #|        },
    #|        "required": ["label"]
    #|      },
    #|      "Text": {
    #|        "type": "object",
    #|        "properties": {
    #|          "text": { "type": "string" },
    #|          "variant": { "type": "string", "enum": ["body", "heading"] }
    #|        },
    #|        "required": ["text"]
    #|      },
    #|      "Input": {
    #|        "type": "object",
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
    #|      },
    #|      "CopyToClipboard": {
    #|        "type": "object",
    #|        "properties": {
    #|          "type": { "const": "CopyToClipboard" },
    #|          "params": { "type": "object" }
    #|        }
    #|      }
    #|    },
    #|    "functions": {
    #|      "Upper": {
    #|        "description": "The text in upper case",
    #|        "params": {
    #|          "type": "object",
    #|          "properties": { "text": { "type": "string" } },
    #|          "required": ["text"]
    #|        },
    #|        "returns": { "type": "string" }
    #|      }
    #|    },
    #|    "actions": {
    #|      "CopyToClipboard": {
    #|        "description": "Copies text to the clipboard",
    #|        "params": {
    #|          "type": "object",
    #|          "properties": { "text": { "type": "string" } },
    #|          "required": ["text"]
    #|        }
    #|      }
    #|    }
    #|  },
    #|  "components": {
    #|    "Card": {
    #|      "signature": "Card(title: string, children?: any[], tone?: \"plain\" | \"accent\")",
    #|      "description": "A titled container"
    #|    },
    #|    "Button": {
    #|      "signature": "Button(label: string, action?: ActionExpression, share?: @CopyToClipboard)"
    #|    },
    #|    "Text": { "signature": "Text(text: string, variant?: \"body\" | \"heading\")" },
    #|    "Input": { "signature": "Input(name: string, value?: $binding<string>)" }
    #|  },
    #|  "componentGroups": [
    #|    {
    #|      "name": "Layout",
    #|      "components": ["Card"],
    #|      "notes": ["Use Card for the page shell."]
    #|    },
    #|    { "name": "Content", "components": ["Text", "Input", "Button"] }
    #|  ],
    #|  "functions": {
    #|    "Upper": {
    #|      "signature": "Upper(text: string) → string",
    #|      "description": "The text in upper case"
    #|    }
    #|  },
    #|  "actions": {
    #|    "CopyToClipboard": {
    #|      "signature": "CopyToClipboard(text: string)",
    #|      "description": "Copies text to the clipboard"
    #|    }
    #|  }
    #|}
  )
}

///|
fn spec_test_parse() -> OpenUiLibrarySpec {
  match OpenUiLibrarySpec::parse(spec_test_json()) {
    Ok(spec) => spec
    Err(errors) => {
      let messages : Array[String] = []
      for error in errors {
        messages.push(error.summary())
      }
      abort("spec parse failed: " + messages.join("; "))
    }
  }
}

///|
fn spec_test_prop_names(props : Array[OpenUiPropDefinition]) -> Array[String] {
  let names : Array[String] = []
  for prop in props {
    names.push(prop.name)
  }
  names
}

///|
fn spec_test_default_text(value : OpenUiValue?) -> String {
  match value {
    Some(item) => item.to_debug_text()
    None => "<none>"
  }
}

///|
test "library spec parses metadata, groups, calls, and positional props" {
  let spec = spec_test_parse()
  inspect(spec.id, content="Some(support)")
  inspect(spec.version, content="Some(1.2.0)")
  inspect(spec.root, content="Some(Card)")
  inspect(spec.component_groups.length(), content="2")
  inspect(spec.component_groups[0].name, content="Layout")
  inspect(spec.component_groups[0].notes.length(), content="1")
  let card = spec.component("Card").unwrap()
  inspect(spec_test_prop_names(card.props), content="[title, children, tone]")
  inspect(card.props[0].required, content="true")
  inspect(card.props[1].required, content="false")
  inspect(spec_test_default_text(card.props[2].default), content="\"plain\"")
  inspect(card.props[0].type_name, content="string")
  inspect(card.props[1].slot is OpenUiSlotKind::ComponentSlot, content="true")
  inspect(card.props[1].slot_components.length(), content="4")
  let button = spec.component("Button").unwrap()
  inspect(button.props[1].slot is OpenUiSlotKind::ActionSlot, content="true")
  inspect(button.props[2].slot is OpenUiSlotKind::ActionSlot, content="true")
  let input = spec.component("Input").unwrap()
  inspect(input.props[1].binding, content="true")
  inspect(input.props[1].type_name, content="$binding<string>")
  inspect(spec.function("Upper").unwrap().return_type, content="string")
  inspect(
    spec.action("CopyToClipboard").unwrap().params[0].name,
    content="text",
  )
}

///|
test "library spec builds the runtime library with slots and bindings" {
  let library = match OpenUiLibrary::from_json(spec_test_json()) {
    Ok(value) => value
    Err(errors) => {
      let messages : Array[String] = []
      for error in errors {
        messages.push(error.summary())
      }
      abort("library build failed: " + messages.join("; "))
    }
  }
  inspect(library.id, content="Some(support)")
  inspect(library.version, content="Some(1.2.0)")
  inspect(library.root, content="Some(Card)")
  let card = library.component("Card").unwrap()
  inspect(card.props[1].type_name, content="component[]")
  let input = library.component("Input").unwrap()
  inspect(input.props[1].type_name, content="$binding<string>")
  let button = library.component("Button").unwrap()
  inspect(button.props[1].type_name, content="ActionExpression")
  let upper = library.function("Upper").unwrap()
  inspect(upper.return_type, content="string")
  inspect(
    library.action("CopyToClipboard").unwrap().params.length(),
    content="1",
  )
}

///|
test "library spec rejects malformed JSON and missing roots" {
  let broken = match OpenUiLibrarySpec::parse("{") {
    Ok(_) => abort("expected malformed JSON to fail")
    Err(errors) => errors
  }
  inspect(broken[0].code, content="invalid-json")
  let missing_root = match
    OpenUiLibrarySpec::parse(
      "{\"root\":\"Missing\",\"schema\":{\"properties\":{},\"$defs\":{}}}",
    ) {
    Ok(_) => abort("expected missing root to fail")
    Err(errors) => errors
  }
  let mut found = false
  for error in missing_root {
    if error.code == "missing-root" {
      found = true
    }
  }
  inspect(found, content="true")
}

///|
test "library spec uses components metadata order for the component list" {
  let spec = match
    OpenUiLibrarySpec::parse(
      (
        #|{
        #|  "root": "A",
        #|  "schema": {
        #|    "properties": {
        #|      "A": { "$ref": "#/$defs/A" },
        #|      "B": { "$ref": "#/$defs/B" }
        #|    },
        #|    "$defs": {
        #|      "A": { "type": "object", "properties": {} },
        #|      "B": { "type": "object", "properties": {} }
        #|    }
        #|  },
        #|  "components": {
        #|    "B": { "signature": "B()" },
        #|    "A": { "signature": "A()" }
        #|  }
        #|}
      ),
    ) {
    Ok(value) => value
    Err(errors) => abort(errors[0].summary())
  }
  inspect(spec.components[0].name, content="B")
  inspect(spec.components[1].name, content="A")
}

///|
test "library spec validates component names and group members" {
  let errors = match
    OpenUiLibrarySpec::parse(
      (
        #|{
        #|  "root": "Card",
        #|  "schema": {
        #|    "properties": {
        #|      "card": { "$ref": "#/$defs/card" },
        #|      "Query": { "$ref": "#/$defs/Query" }
        #|    },
        #|    "$defs": {
        #|      "card": { "type": "object", "properties": {} },
        #|      "Query": { "type": "object", "properties": {} }
        #|    }
        #|  },
        #|  "componentGroups": [
        #|    { "name": "Main", "components": ["Missing"] }
        #|  ]
        #|}
      ),
    ) {
    Ok(_) => abort("expected invalid component definitions to fail")
    Err(value) => value
  }
  let codes : Array[String] = []
  for error in errors {
    codes.push(error.code)
  }
  inspect(codes.contains("component-name"), content="true")
  inspect(codes.contains("component-conflict"), content="true")
  inspect(codes.contains("group-component-missing"), content="true")
}

///|
test "hand-written libraries synthesize a rich spec without losing defaults" {
  let library = OpenUiLibrary::default()
  let spec = library.to_spec()
  inspect(spec.root, content="Some(Stack)")
  inspect(spec.components.length(), content="19")
  let stack = spec.component("Stack").unwrap()
  inspect(
    spec_test_prop_names(stack.props),
    content="[children, direction, gap, align, justify, wrap]",
  )
  inspect(spec_test_default_text(stack.props[1].default), content="\"column\"")
}
