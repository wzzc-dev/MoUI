///|
test "conformance fixture library loads the advertised signatures" {
  let library = match
    openui_load_fixture_library(
      "{\"root\":\"Stack\",\"components\":{\"Stack\":{\"signature\":\"Stack(children: any[], direction?: \\\"row\\\" | \\\"column\\\")\"},\"Input\":{\"signature\":\"Input(name: string, value?: $binding<string>)\"}},\"functions\":{\"Upper\":{\"signature\":\"Upper(text: string) → string\"}},\"actions\":{\"CopyToClipboard\":{\"signature\":\"CopyToClipboard(text: string)\"}}}",
    ) {
    Ok(value) => value
    Err(error) => fail(error)
  }
  assert_eq(library.root, Some("Stack"))
  assert_eq(
    library.component("Input").unwrap().props[1].type_name,
    "$binding<string>",
  )
  assert_eq(library.function("Upper").unwrap().params[0].required, true)
  assert_eq(library.action("CopyToClipboard").unwrap().params[0].name, "text")
}

///|
test "conformance error claims ignore unspecified actual fields" {
  let expected = [Json::object(Map([("code", Json::string("no-root"))]))]
  let actual = [
    Json::object(
      Map([
        ("code", Json::string("no-root")),
        ("statementId", Json::string("root")),
      ]),
    ),
  ]
  assert_true(openui_json_claims(expected, actual))
}

///|
test "conformance set comparison ignores order and duplicates" {
  let left = [Json::string("b"), Json::string("a")]
  let right = [Json::string("a"), Json::string("b"), Json::string("a")]
  assert_true(openui_json_set_equal(left, right))
  assert_false(openui_json_set_equal(left, [Json::string("a")]))
}

///|
test "interaction event comparison is key-wise and accepts a null formName" {
  let expected = Json::array([
    Json::object(
      Map([
        ("type", Json::string("continue_conversation")),
        ("formName", Json::null()),
        (
          "formState",
          Json::object(
            Map([
              (
                "contact",
                Json::object(
                  Map([
                    (
                      "email",
                      Json::object(Map([("value", Json::string("a@b.co"))])),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ]),
    ),
  ])
  let actual = [
    Json::object(
      Map([
        ("type", Json::string("continue_conversation")),
        ("humanFriendlyMessage", Json::string("Send")),
        (
          "formState",
          Json::object(
            Map([
              (
                "contact",
                Json::object(
                  Map([
                    (
                      "email",
                      Json::object(
                        Map([
                          ("value", Json::string("a@b.co")),
                          ("componentType", Json::string("input")),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ]),
    ),
  ]
  let failures : Array[String] = []
  conformance_interaction_compare_events(expected, actual, failures)
  assert_true(failures.is_empty())
}

///|
test "conformance roundtrip source reparses to the same root" {
  let library = match
    openui_load_fixture_library(
      "{\"root\":\"Stack\",\"components\":{\"Stack\":{\"signature\":\"Stack(children: any[])\"},\"Text\":{\"signature\":\"Text(text: string)\"}}}",
    ) {
    Ok(value) => value
    Err(error) => fail(error)
  }
  let program = @openui.parse_with_library(
    "root = Stack([Text(\"Hi\")])\n", library,
  )
  let source = program.to_source()
  assert_true(source.has_prefix("root = "))
  let reparsed = @openui.parse_with_library(source, library)
  let state = @openui.OpenUiStateStore::new()
  let result = openui_canonical_result(program, library, state)
  let reparsed_result = openui_canonical_result(
    reparsed,
    library,
    @openui.OpenUiStateStore::new(),
  )
  let wanted = match result.json {
    Json::Object(fields) => fields.get("root").unwrap_or(Json::null())
    _ => fail("expected an object")
  }
  let got = match reparsed_result.json {
    Json::Object(fields) => fields.get("root").unwrap_or(Json::null())
    _ => fail("expected an object")
  }
  assert_true(openui_json_equal(wanted, got))
}
