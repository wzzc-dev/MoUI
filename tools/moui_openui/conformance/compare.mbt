///|
fn openui_check_canonical(expected : Json, actual : Json) -> Array[String] {
  let diffs : Array[String] = []
  let want = match expected {
    Json::Object(fields) => fields
    _ => return ["expected.json must be an object"]
  }
  let got = match actual {
    Json::Object(fields) => fields
    _ => return ["actual result must be an object"]
  }
  let required = ["root", "errors", "unresolved", "orphans", "incomplete"]
  for key in required {
    let default = match key {
      "root" => Json::null()
      "errors" | "unresolved" | "orphans" => Json::array([])
      "incomplete" => Json::boolean(false)
      _ => Json::null()
    }
    let wanted = want.get(key).unwrap_or(default)
    let received = got.get(key).unwrap_or(default)
    if !openui_compare_field(key, wanted, received) {
      diffs.push(
        key +
        ": expected " +
        wanted.stringify() +
        ", got " +
        received.stringify(),
      )
    }
  }
  let optional = ["state", "statements", "errorObjects"]
  for key in optional {
    match want.get(key) {
      Some(wanted) => {
        let received = got.get(key).unwrap_or(Json::null())
        if !openui_compare_field(key, wanted, received) {
          diffs.push(
            key +
            ": expected " +
            wanted.stringify() +
            ", got " +
            received.stringify(),
          )
        }
      }
      None => ()
    }
  }
  diffs
}

///|
fn openui_compare_field(key : String, wanted : Json, received : Json) -> Bool {
  match key {
    "errors" => {
      let want = match wanted {
        Json::Array(items) => items
        _ => return false
      }
      let got = match received {
        Json::Array(items) => items
        _ => return false
      }
      want.length() == got.length() && openui_json_claims(want, got)
    }
    "errorObjects" => {
      let want = match wanted {
        Json::Array(items) => items
        _ => return false
      }
      let got = match received {
        Json::Array(items) => items
        _ => return false
      }
      openui_json_claims(want, got)
    }
    "unresolved" | "orphans" => {
      let want = match wanted {
        Json::Array(items) => items
        _ => return false
      }
      let got = match received {
        Json::Array(items) => items
        _ => return false
      }
      openui_json_set_equal(want, got)
    }
    _ => openui_json_equal(wanted, received)
  }
}

///|
fn openui_json_equal(left : Json, right : Json) -> Bool {
  match (left, right) {
    (Json::Null, Json::Null) => true
    (Json::True, Json::True) => true
    (Json::False, Json::False) => true
    (Json::Number(a, repr=_), Json::Number(b, repr=_)) => a == b
    (Json::String(a), Json::String(b)) => a == b
    (Json::Array(a), Json::Array(b)) => {
      if a.length() != b.length() {
        return false
      }
      let mut index = 0
      while index < a.length() {
        if !openui_json_equal(a[index], b[index]) {
          return false
        }
        index += 1
      }
      true
    }
    (Json::Object(a), Json::Object(b)) => {
      if a.length() != b.length() {
        return false
      }
      for key, value in a {
        match b.get(key) {
          Some(other) => if !openui_json_equal(value, other) { return false }
          None => return false
        }
      }
      true
    }
    _ => false
  }
}

///|
fn openui_json_claims(expected : Array[Json], actual : Array[Json]) -> Bool {
  let ordered : Array[Json] = []
  for item in expected {
    ordered.push(item)
  }
  ordered.sort_by((left, right) => {
    openui_json_key_count(right) - openui_json_key_count(left)
  })
  let pool : Array[Json] = []
  for item in actual {
    pool.push(item)
  }
  for claim in ordered {
    let claim_fields = match claim {
      Json::Object(fields) => fields
      _ => return false
    }
    let mut found = -1
    let mut index = 0
    while index < pool.length() {
      let candidate = match pool[index] {
        Json::Object(fields) => fields
        _ => Map([])
      }
      let mut matches = true
      for key, value in claim_fields {
        let actual_value = candidate.get(key).unwrap_or(Json::null())
        if !openui_json_equal(value, actual_value) {
          matches = false
          break
        }
      }
      if matches {
        found = index
        break
      }
      index += 1
    }
    if found < 0 {
      return false
    }
    let _ = pool.remove(found)
  }
  true
}

///|
fn openui_json_key_count(value : Json) -> Int32 {
  match value {
    Json::Object(fields) => fields.length()
    _ => 0
  }
}

///|
fn openui_json_set_equal(left : Array[Json], right : Array[Json]) -> Bool {
  let left_set = openui_json_set(left)
  let right_set = openui_json_set(right)
  left_set.length() == right_set.length() &&
  left_set.all(left_value => {
    right_set.any(right_value => openui_json_equal(left_value, right_value))
  })
}

///|
fn openui_json_set(items : Array[Json]) -> Array[Json] {
  let output : Array[Json] = []
  for item in items {
    if !output.any(existing => openui_json_equal(existing, item)) {
      output.push(item)
    }
  }
  output
}

///|
fn openui_string_arrays_equal(
  left : Array[String],
  right : Array[String],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  let mut index = 0
  while index < left.length() {
    if left[index] != right[index] {
      return false
    }
    index += 1
  }
  true
}
