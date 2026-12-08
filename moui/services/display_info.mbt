///|
/// One display work-area rectangle in desktop coordinates. Coordinates may be
/// negative on secondary outputs; extents must be positive.
#derive(Eq, Debug, ToJson)
pub(all) struct DisplayRect {
  x : Int32
  y : Int32
  width : Int32
  height : Int32
}

///|
pub extend DisplayRect with Debug::{to_repr}

///|
pub extend DisplayRect with Eq::{not_equal, equal}

///|
pub extend DisplayRect with ToJson::{to_json}

///|
pub fn DisplayRect::new(
  x~ : Int32,
  y~ : Int32,
  width~ : Int32,
  height~ : Int32,
) -> DisplayRect {
  { x, y, width, height, }
}

///|
pub fn DisplayRect::is_valid(self : DisplayRect) -> Bool {
  self.width > 0 && self.height > 0
}

///|
/// One connected display. `width`/`height` are the current mode pixels,
/// `scale_percent` is the compositor scale in percent, and
/// `refresh_millihz` is the refresh rate in millihertz. `work_area` carries
/// the usable area and may have negative coordinates on a secondary display.
#derive(Eq, Debug, ToJson)
pub(all) struct DisplayInfo {
  id : String
  name : String
  is_primary : Bool
  width : Int32
  height : Int32
  scale_percent : Int32
  refresh_millihz : Int32
  work_area : DisplayRect
}

///|
pub extend DisplayInfo with Debug::{to_repr}

///|
pub extend DisplayInfo with Eq::{not_equal, equal}

///|
pub extend DisplayInfo with ToJson::{to_json}

///|
pub fn DisplayInfo::new(
  id~ : String,
  name~ : String,
  is_primary~ : Bool,
  width~ : Int32,
  height~ : Int32,
  scale_percent~ : Int32,
  refresh_millihz~ : Int32,
  work_area~ : DisplayRect,
) -> DisplayInfo {
  {
    id,
    name,
    is_primary,
    width,
    height,
    scale_percent,
    refresh_millihz,
    work_area,
  }
}

///|
pub fn DisplayInfo::is_valid(self : DisplayInfo) -> Bool {
  self.id.trim().to_owned() != "" &&
  self.width > 0 &&
  self.height > 0 &&
  self.scale_percent > 0 &&
  self.refresh_millihz > 0 &&
  self.work_area.is_valid()
}

///|
/// Validate a non-empty display list with unique, non-empty ids. The shared
/// decoder and native hosts use the same rule so duplicate connectors cannot
/// be accepted as success.
pub fn DisplayInfo::list_is_valid(displays : Array[DisplayInfo]) -> Bool {
  if displays.is_empty() {
    return false
  }
  let seen : Map[String, Bool] = Map([])
  for display in displays {
    if !display.is_valid() {
      return false
    }
    if seen.get(display.id) is Some(_) {
      return false
    }
    seen.set(display.id, true)
  }
  true
}

///|
pub struct DisplayInfoServices {
  list_fn : () -> ServiceTask[Array[DisplayInfo]]
}

///|
pub fn DisplayInfoServices::new(
  list~ : () -> ServiceTask[Array[DisplayInfo]] = () => {
    unavailable_task("display:list", "display information")
  },
) -> DisplayInfoServices {
  { list_fn: list, }
}

///|
pub fn DisplayInfoServices::list(
  self : DisplayInfoServices,
) -> ServiceTask[Array[DisplayInfo]] {
  (self.list_fn)()
}
