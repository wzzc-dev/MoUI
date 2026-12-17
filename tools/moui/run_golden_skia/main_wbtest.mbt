///|
test "golden child environment strips stubs and pins the host" {
  let inherited : Map[String, String] = Map([
    ("MOUI_SKIA_DISABLE_PREBUILD_SKIA", "0"),
    ("MOUI_SKIA_STUB_LIB", "stub.a"),
    ("MOUI_SKIA_STUB_MODE", "build"),
    ("PATH", "/bin"),
  ])
  let env = golden_child_env(inherited, "linux")
  assert_eq(env.get("MOUI_SKIA_DISABLE_PREBUILD_SKIA"), None)
  assert_eq(env.get("PATH"), Some("/bin"))
  assert_eq(env.get("MOUI_GOLDEN_HOST"), Some("linux"))
}
