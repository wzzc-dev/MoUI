///|
test "Linux association stable id and desktop id reject traversal" {
  inspect(
    linux_association_valid_stable_id("dev.example.moui-p2a"),
    content="true",
  )
  inspect(
    linux_association_valid_stable_id("../dev.example.moui-p2a"),
    content="false",
  )
  inspect(linux_association_valid_stable_id(".hidden"), content="false")
  inspect(
    linux_association_desktop_id("dev.example.demo").unwrap_or(""),
    content="dev.example.demo.desktop",
  )
  inspect(
    linux_association_desktop_id("dev.example.demo.desktop").unwrap_or(""),
    content="dev.example.demo.desktop",
  )
  inspect(linux_association_desktop_id("../unsafe").is_none(), content="true")
}

///|
test "Linux Exec quoting follows desktop entry escaping" {
  inspect(
    linux_association_quote_exec("/opt/MoUI Demo/demo"),
    content="\"/opt/MoUI Demo/demo\"",
  )
  inspect(
    linux_association_quote_exec("/opt/a%b\\c\"d`e$f"),
    content="\"/opt/a%%b\\\\c\\\"d\\`e\\$f\"",
  )
}

///|
test "Linux MIME merging is unique and removal is exact" {
  let values = linux_association_mime_add([], "text/markdown")
  inspect(values.join(";"), content="text/markdown")
  let duplicate = linux_association_mime_add(values, "text/markdown")
  inspect(duplicate.length(), content="1")
  let both = linux_association_mime_add(duplicate, "x-scheme-handler/moui-p2a")
  inspect(both.join(";"), content="text/markdown;x-scheme-handler/moui-p2a")
  inspect(
    linux_association_mime_remove(both, "text/markdown").join(";"),
    content="x-scheme-handler/moui-p2a",
  )
}

///|
test "Linux desktop entry text carries required keys" {
  let entry = linux_association_desktop_entry_text(
    "MoUI P2a",
    "/opt/MoUI P2a/moui",
    ["text/plain", "x-scheme-handler/moui-p2a"],
  )
  assert_true(entry.contains("[Desktop Entry]\n"))
  assert_true(entry.contains("Type=Application\n"))
  assert_true(entry.contains("Name=MoUI P2a\n"))
  assert_true(entry.contains("Exec=\"/opt/MoUI P2a/moui\" %U\n"))
  assert_true(entry.contains("Terminal=false\n"))
  assert_true(
    entry.contains("MimeType=text/plain;x-scheme-handler/moui-p2a;\n"),
  )
}
