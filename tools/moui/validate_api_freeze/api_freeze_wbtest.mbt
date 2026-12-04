// White-box tests for tools/moui/validate_api_freeze. They pin the declaration
// inventory, diff classification, release-line rule, and approval failures that
// the pr gate depends on.

///|
test "declaration inventory covers functions, structs, enums, and using" {
  let text =
    #|// Generated using `moon info`, DON'T EDIT IT
    #|package "wzzc-dev/moui/fixture"
    #|
    #|// Values
    #|pub fn[Msg] button(String, on_click? : Msg) -> @core.View[Msg]
    #|
    #|// Types and methods
    #|pub(all) struct Card {
    #|  title : String
    #|  count : Int
    #|}
    #|pub(all) enum Tone {
    #|  Neutral
    #|  Danger
    #|}
    #|pub using @core {type View}
    #|
  let declarations = parse_declarations(text)
  assert_eq(declarations.length(), 4)
  let map = declaration_map(declarations)
  match map.get("fn:button") {
    Some(value) =>
      assert_true(value.contains("pub fn[Msg] button(String, on_click? : Msg)"))
    None => fail("fn:button must be parsed")
  }
  match map.get("struct:Card") {
    Some(value) => {
      assert_true(value.contains("title : String"))
      assert_true(value.contains("count : Int"))
    }
    None => fail("struct:Card must be parsed as one declaration")
  }
  match map.get("enum:Tone") {
    Some(value) => assert_true(value.contains("Danger"))
    None => fail("enum:Tone must include its variants")
  }
  assert_true(map.get("using:pub using @core {type View}") is Some(_))
}

///|
test "parse_package_name reads the generated header" {
  let text =
    #|// Generated using `moon info`, DON'T EDIT IT
    #|package "wzzc-dev/moui/views"
    #|pub fn[Msg] text(String) -> @core.View[Msg]
  assert_eq(parse_package_name(text), Some("wzzc-dev/moui/views"))
  assert_eq(parse_package_name("no package here"), None)
}

///|
test "impl identities keep the implemented trait and target" {
  assert_eq(
    declaration_id("pub impl @json.ToJson for SemanticId"),
    "impl:pub impl @json.ToJson for SemanticId",
  )
  assert_eq(
    declaration_id("pub impl ViewStateValue for Bool"),
    "impl:pub impl ViewStateValue for Bool",
  )
}

///|
test "diff classifies added, changed, and removed identities" {
  let before = [
    "pub fn foo(Int) -> Int", "pub fn gone() -> Unit", "pub struct Flat { field : Int }",
  ]
  let after = [
    "pub fn foo(Int, Bool) -> Int", "pub fn added() -> Unit", "pub struct Flat { field : Int }",
  ]
  let diff = diff_declarations(before, after)
  assert_eq(diff.added.length(), 1)
  assert_eq(diff.added[0], "fn:added")
  assert_eq(diff.changed.length(), 1)
  assert_eq(diff.changed[0], "fn:foo")
  assert_eq(diff.removed.length(), 1)
  assert_eq(diff.removed[0], "fn:gone")
}

///|
test "release line rule keeps frozen changes out of patches" {
  match validate_breaking_release("0.10.x", "0.11.0") {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match validate_breaking_release("0.10.x", "0.10.8") {
    Ok(_) => fail("a patch must not carry a frozen breaking change")
    Err(message) => assert_true(message.contains("next minor line"))
  }
  match validate_breaking_release("1.4.x", "2.0.0") {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match validate_breaking_release("1.4.x", "1.5.0") {
    Ok(_) => fail("a minor must not carry a frozen breaking change after 1.0")
    Err(message) => assert_true(message.contains("next major line"))
  }
}

///|
test "approval validation rejects a missing release note and patch break" {
  let additive = {
    kind: "additive",
    line_at_approval: "0.10.x",
    release: "",
    release_note: "",
    exception: "",
    packages: ["moui/views"],
    added: ["moui/views!fn:new_control"],
    changed: [],
    removed: [],
    declaration_count: 10,
  }
  let failures = validate_approval("", additive, 1)
  assert_true(
    failures.any(message => message.contains("releaseNote must point")),
  )
  let breaking = {
    kind: "breaking",
    line_at_approval: "0.10.x",
    release: "0.10.8",
    release_note: "docs/compatibility-policy.md",
    exception: "",
    packages: ["moui/views"],
    added: [],
    changed: ["moui/views!fn:button"],
    removed: [],
    declaration_count: 10,
  }
  let breaking_failures = validate_approval("", breaking, 1)
  assert_true(
    breaking_failures.any(message => message.contains("next minor line")),
  )
}
