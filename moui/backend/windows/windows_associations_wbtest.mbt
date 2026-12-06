///|
test "Windows ProgID construction rejects unsafe ids and extensions" {
  inspect(
    windows_association_prog_id("dev.example.demo", "md").unwrap_or(""),
    content="dev.example.demo.md",
  )
  inspect(
    windows_association_prog_id("Company.Product_App!Id", "moui-p2a").unwrap_or(
      "",
    ),
    content="Company.Product_App!Id.moui-p2a",
  )
  inspect(
    windows_association_prog_id("../demo", "md").is_none(),
    content="true",
  )
  inspect(
    windows_association_prog_id("dev.example.demo", ".md").is_none(),
    content="true",
  )
  inspect(
    windows_association_prog_id("dev.example.demo", "md/evil").is_none(),
    content="true",
  )
}

///|
test "Windows command quoting preserves the %1 placeholder" {
  inspect(
    windows_association_command("C:\\Program Files\\Demo\\demo.exe").unwrap_or(
      "",
    ),
    content="\"C:\\Program Files\\Demo\\demo.exe\" \"%1\"",
  )
  inspect(windows_association_command("").is_none(), content="true")
  inspect(
    windows_association_command("C:\\bad\"path.exe").is_none(),
    content="true",
  )
}
