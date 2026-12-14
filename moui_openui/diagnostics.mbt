///|
/// Severity of an OpenUI diagnostic. Fatal diagnostics suppress rendering;
/// warnings leave a usable fallback render.
pub(all) enum OpenUiSeverity {
  Fatal
  Error
  Warning
}

///|
/// A parser, evaluation, or renderer diagnostic with a source span.
pub(all) struct OpenUiDiagnostic {
  code : String
  severity : OpenUiSeverity
  message : String
  statement_id : String?
  component : String?
  path : String?
  hint : String?
  start : Int32
  end : Int32
}

///|
pub fn OpenUiDiagnostic::new(
  code~ : String,
  message~ : String,
  severity~ : OpenUiSeverity = OpenUiSeverity::Error,
  statement_id~ : String? = None,
  component~ : String? = None,
  path~ : String? = None,
  hint~ : String? = None,
  start~ : Int32 = 0,
  end~ : Int32 = 0,
) -> OpenUiDiagnostic {
  { code, severity, message, statement_id, component, path, hint, start, end, }
}

///|
pub fn OpenUiDiagnostic::is_fatal(self : OpenUiDiagnostic) -> Bool {
  self.severity is OpenUiSeverity::Fatal
}

///|
pub fn OpenUiSeverity::label(self : OpenUiSeverity) -> String {
  match self {
    OpenUiSeverity::Fatal => "fatal"
    OpenUiSeverity::Error => "error"
    OpenUiSeverity::Warning => "warning"
  }
}

///|
pub fn OpenUiDiagnostic::summary(self : OpenUiDiagnostic) -> String {
  let suffix = match self.statement_id {
    Some(id) => " [" + id + "]"
    None => ""
  }
  self.code + ": " + self.message + suffix
}
