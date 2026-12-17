///|
#derive(Eq, Debug)
pub(all) suberror SupportError {
  Invalid(String)
}

///|
pub fn[T] fail(message : String) -> T raise SupportError {
  raise SupportError::Invalid(message)
}

///|
pub fn ensure(condition : Bool, message : String) -> Unit raise SupportError {
  if !condition {
    raise SupportError::Invalid(message)
  }
}

///|
pub fn[T] require_some(value : T?, message : String) -> T raise SupportError {
  match value {
    Some(inner) => inner
    None => raise SupportError::Invalid(message)
  }
}
