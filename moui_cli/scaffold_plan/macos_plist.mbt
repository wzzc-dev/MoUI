///|
/// Escape text embedded in an XML property-list string value.
pub fn macos_plist_xml_escape(value : String) -> String {
  value
  .replace(old="&", new="&amp;")
  .replace(old="<", new="&lt;")
  .replace(old=">", new="&gt;")
  .replace(old="\"", new="&quot;")
  .replace(old="'", new="&apos;")
}

///|
fn plist_string(value : String) -> String {
  "    <string>" + macos_plist_xml_escape(value) + "</string>\n"
}

///|
fn plist_string_array(values : Array[String]) -> String {
  let mut text = "    <array>\n"
  for value in values {
    text += "      <string>" + macos_plist_xml_escape(value) + "</string>\n"
  }
  text + "    </array>\n"
}

///|
/// Render `CFBundleDocumentTypes` from manifest declarations. The empty array
/// omits the plist section entirely.
pub fn macos_plist_document_types(manifest : ProjectManifest) -> String {
  if manifest.file_associations.is_empty() {
    return ""
  }
  let base_name = if manifest.title.trim().to_owned() != "" {
    manifest.title
  } else {
    manifest.id
  }
  let mut text = "  <key>CFBundleDocumentTypes</key>\n  <array>\n"
  for association in manifest.file_associations {
    text += "    <dict>\n"
    text += "      <key>CFBundleTypeName</key>\n"
    text += plist_string(base_name + " " + association.extension + " document")
    text += "      <key>CFBundleTypeRole</key>\n"
    text += plist_string("Editor")
    text += "      <key>LSHandlerRank</key>\n"
    text += plist_string("Default")
    text += "      <key>CFBundleTypeExtensions</key>\n"
    text += plist_string_array([association.extension])
    text += "      <key>CFBundleTypeMIMETypes</key>\n"
    text += plist_string_array([association.mime_type])
    text += "    </dict>\n"
  }
  text + "  </array>\n"
}

///|
/// Render `CFBundleURLTypes` from manifest declarations. The empty array omits
/// the plist section entirely.
pub fn macos_plist_url_types(manifest : ProjectManifest) -> String {
  if manifest.url_schemes.is_empty() {
    return ""
  }
  let url_name_base = match manifest.bundle_id {
    Some(value) if value.trim().to_owned() != "" => value
    _ => manifest.id
  }
  let mut text = "  <key>CFBundleURLTypes</key>\n  <array>\n"
  for registration in manifest.url_schemes {
    text += "    <dict>\n"
    text += "      <key>CFBundleURLName</key>\n"
    text += plist_string(url_name_base + "." + registration.scheme)
    text += "      <key>CFBundleURLSchemes</key>\n"
    text += plist_string_array([registration.scheme])
    text += "    </dict>\n"
  }
  text + "  </array>\n"
}
