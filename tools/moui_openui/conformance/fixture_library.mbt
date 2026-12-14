///|
/// Load the vendored `library.json` through the same LibrarySpec ingestion
/// path applications use.
fn openui_load_fixture_library(
  text : String,
) -> Result[@openui.OpenUiLibrary, String] {
  match @openui.OpenUiLibrary::from_json(text) {
    Ok(library) => Ok(library)
    Err(diagnostics) => {
      let messages : Array[String] = []
      for diagnostic in diagnostics {
        messages.push(diagnostic.summary())
      }
      Err(messages.join("; "))
    }
  }
}
