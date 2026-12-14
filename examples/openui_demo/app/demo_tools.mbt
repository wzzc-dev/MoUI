///|
fn demo_object(
  fields : Array[(String, @openui.OpenUiValue)],
) -> @openui.OpenUiValue {
  let object : Map[String, @openui.OpenUiValue] = Map([])
  for pair in fields {
    object.set(pair.0, pair.1)
  }
  @openui.OpenUiValue::Object(object)
}

///|
fn demo_argument_text(
  args : @openui.OpenUiValue,
  name : String,
  fallback : String,
) -> String {
  match args {
    @openui.OpenUiValue::Object(fields) =>
      match fields.get(name) {
        Some(@openui.OpenUiValue::String(value)) => value
        Some(value) => value.to_text()
        None => fallback
      }
    _ => fallback
  }
}

///|
fn demo_ticket(
  id : Int32,
  title : String,
  status : String,
) -> @openui.OpenUiValue {
  demo_object([
    ("id", @openui.OpenUiValue::Number(id.to_double())),
    ("title", @openui.OpenUiValue::String(title)),
    ("status", @openui.OpenUiValue::String(status)),
  ])
}

///|
fn demo_ticket_rows(status : String, created : Int32) -> @openui.OpenUiValue {
  let rows : Array[@openui.OpenUiValue] = []
  if status == "closed" {
    rows.push(demo_ticket(1, "Billing export failed", "closed"))
  } else {
    let total = 2 + created
    let mut index = 1
    while index <= total {
      let title = if index == 1 {
        "Printer offline"
      } else if index == 2 {
        "VPN expired"
      } else {
        "Created ticket #" + index.to_string()
      }
      rows.push(demo_ticket(index, title, "open"))
      index += 1
    }
  }
  @openui.OpenUiValue::Array(rows)
}

///|
/// A host-local registry with deterministic tools. No network or async work is
/// involved; listTickets reacts to query args and createTicket updates the
/// next visible ticket count.
fn demo_tool_registry() -> @openui.OpenUiToolRegistry {
  let created : Ref[Int32] = Ref(0)
  let next_id : Ref[Int32] = Ref(1)
  let tools = @openui.OpenUiToolRegistry::new()
  tools.set_tool_handler("listTickets", args => {
    let status = demo_argument_text(args, "status", "open")
    Some(demo_object([("rows", demo_ticket_rows(status, created.val))]))
  })
  tools.set_tool_handler("createTicket", args => {
    let id = next_id.val
    next_id.val = id + 1
    created.val = created.val + 1
    Some(
      demo_object([
        ("id", @openui.OpenUiValue::Number(id.to_double())),
        (
          "title",
          @openui.OpenUiValue::String(demo_argument_text(args, "title", "")),
        ),
        ("status", @openui.OpenUiValue::String("open")),
      ]),
    )
  })
  tools
}
