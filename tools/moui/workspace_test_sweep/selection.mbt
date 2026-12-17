///|
struct WorkspacePackage {
  path : String
  manifest : String
}

///|
struct SkippedPackage {
  package_path : String
  host_tags : Array[String]
}

///|
struct HostSelection {
  host_tag : String?
  selected : Array[String]
  skipped : Array[SkippedPackage]
}

///|
struct ProviderAlias {
  path : String
  tag : String
}

///|
fn platform_aliases() -> Array[String] {
  [
    "macos", "ios", "linux", "windows", "win32", "android", "harmonyos", "wechat",
  ]
}

///|
fn manifest_import_aliases() -> Array[String] {
  ["macos", "linux", "windows", "ios", "android", "harmonyos", "wechat"]
}

///|
fn platform_alias_tag(candidate : String) -> String? {
  match candidate {
    "macos" => Some("macos")
    "ios" => Some("ios")
    "linux" => Some("linux")
    "windows" | "win32" => Some("windows")
    "android" => Some("android")
    "harmonyos" => Some("harmonyos")
    "wechat" => Some("wechat")
    _ => None
  }
}

///|
fn host_platform_tag(platform : String) -> String? {
  match platform.to_lower() {
    "darwin" | "macos" => Some("macos")
    "linux" => Some("linux")
    "win32" | "windows" => Some("windows")
    "android" => Some("android")
    "ios" => Some("ios")
    "harmonyos" => Some("harmonyos")
    "wechat" => Some("wechat")
    _ => None
  }
}

///|
fn normalize_package_path(package_path : String) -> String {
  let mut normalized = package_path.replace_all(old="\\", new="/")
  while normalized.has_prefix("./") {
    normalized = normalized[2:].to_owned()
  }
  while normalized.has_suffix("/") {
    normalized = normalized[:normalized.length() - 1].to_owned()
  }
  normalized.to_lower()
}

///|
fn add_platform_tag(tags : Array[String], tag : String) -> Unit {
  if !tags.contains(tag) {
    tags.push(tag)
  }
}

///|
fn is_ascii_word_char(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') ||
  (ch >= 'A' && ch <= 'Z') ||
  (ch >= '0' && ch <= '9') ||
  ch == '_'
}

///|
fn is_stub_char(ch : Char) -> Bool {
  is_ascii_word_char(ch) || ch == '.' || ch == '-'
}

///|
fn is_stub_extension(file_name : StringView) -> Bool {
  file_name.has_suffix(".c") ||
  file_name.has_suffix(".cc") ||
  file_name.has_suffix(".cpp") ||
  file_name.has_suffix(".m") ||
  file_name.has_suffix(".mm") ||
  file_name.has_suffix(".mbt")
}

///|
fn is_quote(ch : Char) -> Bool {
  ch == '"' || ch == '\''
}

///|
fn collect_native_stub_at(
  text : String,
  quote_index : Int32,
  tags : Array[String],
) -> Unit {
  let start = quote_index + 1
  for candidate in platform_aliases() {
    let prefix = candidate + "_"
    if !text[start:].has_prefix(prefix) {
      continue
    }
    let mut allowed_end = start + prefix.length()
    while allowed_end < text.length() &&
          is_stub_char(text[allowed_end].unsafe_to_char()) {
      allowed_end = allowed_end + 1
    }
    let mut end = allowed_end
    while end > start {
      if end < text.length() &&
        is_quote(text[end].unsafe_to_char()) &&
        is_stub_extension(text[start:end]) {
        match platform_alias_tag(candidate) {
          Some(tag) => add_platform_tag(tags, tag)
          None => ()
        }
        break
      }
      end = end - 1
    }
  }
}

///|
fn collect_manifest_import_tags(text : String, tags : Array[String]) -> Unit {
  let prefixes = [
    "window/", "moui/backend/", "moui_3d/backend/", "moui_webview/backend/",
  ]
  for prefix in prefixes {
    let mut offset = 0
    let mut searching = true
    while searching && offset <= text.length() {
      match text[offset:].find(prefix) {
        Some(relative_start) => {
          let start = offset + relative_start
          let boundary_before = start == 0 ||
            !is_ascii_word_char(text[start - 1].unsafe_to_char())
          if boundary_before {
            let alias_start = start + prefix.length()
            for candidate in manifest_import_aliases() {
              if text[alias_start:].has_prefix(candidate) {
                let alias_end = alias_start + candidate.length()
                let boundary_after = alias_end >= text.length() ||
                  !is_ascii_word_char(text[alias_end].unsafe_to_char())
                if boundary_after {
                  match platform_alias_tag(candidate) {
                    Some(tag) => add_platform_tag(tags, tag)
                    None => ()
                  }
                }
              }
            }
          }
          offset = start + 1
        }
        None => searching = false
      }
    }
  }
}

///|
fn collect_manifest_stub_tags(text : String, tags : Array[String]) -> Unit {
  let mut index = 0
  while index < text.length() {
    let ch = text[index].unsafe_to_char()
    if is_quote(ch) {
      collect_native_stub_at(text, index, tags)
    }
    index = index + 1
  }
}

///|
fn package_platform_tags(
  package_path : String,
  manifest_text~ : String = "",
) -> Array[String] {
  let normalized = normalize_package_path(package_path)
  let tags : Array[String] = []
  let providers : Array[ProviderAlias] = [
    { path: "moui_text_providers/coretext", tag: "macos", },
    { path: "moui_text_providers/directwrite", tag: "windows", },
    { path: "moui_text_providers/fontconfig", tag: "linux", },
  ]
  for provider in providers {
    if normalized == provider.path || normalized.has_prefix(provider.path + "/") {
      add_platform_tag(tags, provider.tag)
    }
  }
  for segment in normalized.split("/") {
    for candidate in platform_aliases() {
      if segment == candidate ||
        segment.has_prefix(candidate + "_") ||
        segment.has_suffix("_" + candidate) {
        match platform_alias_tag(candidate) {
          Some(tag) => add_platform_tag(tags, tag)
          None => ()
        }
      }
    }
  }
  collect_manifest_import_tags(manifest_text, tags)
  collect_manifest_stub_tags(manifest_text, tags)
  tags.sort()
  tags
}

///|
fn select_host_packages(
  packages : Array[WorkspacePackage],
  platform : String,
) -> HostSelection {
  let host_tag = host_platform_tag(platform)
  let selected : Array[String] = []
  let skipped : Array[SkippedPackage] = []
  for entry in packages {
    let host_tags = package_platform_tags(
      entry.path,
      manifest_text=entry.manifest,
    )
    let keep = if host_tags.is_empty() {
      true
    } else {
      match host_tag {
        Some(tag) => host_tags.contains(tag)
        None => false
      }
    }
    if keep {
      selected.push(entry.path)
    } else {
      skipped.push({ package_path: entry.path, host_tags, })
    }
  }
  { host_tag, selected, skipped, }
}
