///|
#borrow(pixels)
extern "C" fn macos_present_pixels_to_view(
  raw_content_view_handle : UInt64,
  width : Int32,
  height : Int32,
  row_bytes : Int32,
  pixels : Bytes,
  pixels_len : Int32,
) -> Int32 = "moui_macos_present_pixels_to_view"

///|
#borrow(packed_pixels, rect_meta)
extern "C" fn macos_present_partial_pixels_to_view(
  raw_content_view_handle : UInt64,
  width : Int32,
  height : Int32,
  packed_pixels : Bytes,
  packed_len : Int32,
  rect_meta : Bytes,
  rect_meta_len : Int32,
  rect_count : Int32,
) -> Int32 = "moui_macos_present_partial_pixels_to_view"

///|
/// Encode physical rectangles as little-endian x, y, width, height tuples for
/// the native resident-surface presenter.  The renderer has already clipped
/// and rounded them to integer physical pixels.
fn macos_partial_rect_meta(rects : Array[@core.Rect]) -> Bytes {
  let out : Array[Byte] = []
  for rect in rects {
    macos_push_i32le(out, rect.origin.x.to_int())
    macos_push_i32le(out, rect.origin.y.to_int())
    macos_push_i32le(out, rect.size.width.to_int())
    macos_push_i32le(out, rect.size.height.to_int())
  }
  Bytes::from_array(out)
}

///|
fn macos_push_i32le(out : Array[Byte], value : Int32) -> Unit {
  out.push((value & 0xFF).to_byte())
  out.push(((value >> 8) & 0xFF).to_byte())
  out.push(((value >> 16) & 0xFF).to_byte())
  out.push(((value >> 24) & 0xFF).to_byte())
}

///|
extern "C" fn macos_surface_layer_from_view(
  raw_content_view_handle : UInt64,
  width : Int32,
  height : Int32,
  scale_factor : Double,
) -> UInt64 = "moui_macos_surface_layer_from_view"

///|
/// Declare (or replace) the window-drag region on a host content view.
///
/// `raw_content_view_handle` is the borrowed AppKit content-view pointer from
/// `macos_native_view_handle`. The rect is in MoUI logical (top-left origin)
/// coordinates of that content view; a non-positive width or height clears the
/// region. Clicks inside the region drag the window instead of reaching
/// application input; clicks outside behave exactly as before.
extern "C" fn macos_set_drag_region(
  raw_content_view_handle : UInt64,
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Unit = "moui_macos_set_drag_region"

///|
/// Remove the window-drag region from a host content view, restoring the
/// presenter's default hit testing. Safe to call for an unset region.
extern "C" fn macos_clear_drag_region(raw_content_view_handle : UInt64) -> Unit = "moui_macos_clear_drag_region"

///|
/// Order a host-owned modal sheet on the key window for a native modal
/// presentation (overlay plan slice 6). Returns 1 when the sheet was
/// accepted onto a host window, 0 when no host window is available (the
/// presentation transparently falls back to the view-level surface).
extern "C" fn macos_present_modal_sheet(
  x : Double,
  y : Double,
  width : Double,
  height : Double,
) -> Int32 = "moui_macos_present_modal_sheet"

///|
/// Dismiss the host-owned modal sheet previously ordered by
/// `macos_present_modal_sheet`. Safe to call when no sheet is open.
extern "C" fn macos_close_modal_sheet() -> Unit = "moui_macos_close_modal_sheet"

///|
/// Native sheet-state observations used by the matching-host modal smoke.
/// These read the same controller the production presenter drives; they are
/// diagnostics only and never change lifecycle state.
extern "C" fn macos_modal_sheet_is_open() -> Int32 = "moui_macos_modal_sheet_is_open"

///|
extern "C" fn macos_modal_sheet_owner_is_key() -> Int32 = "moui_macos_modal_sheet_owner_is_key"

///|
extern "C" fn macos_modal_sheet_present_count() -> Int32 = "moui_macos_modal_sheet_present_count"

///|
extern "C" fn macos_modal_sheet_completion_count() -> Int32 = "moui_macos_modal_sheet_completion_count"

///|
extern "C" fn macos_modal_sheet_close_request_count() -> Int32 = "moui_macos_modal_sheet_close_request_count"

///|
extern "C" fn macos_modal_sheet_last_response() -> Int32 = "moui_macos_modal_sheet_last_response"

///|
extern "C" fn macos_modal_sheet_last_owner_key() -> Int32 = "moui_macos_modal_sheet_last_owner_key"

///|
extern "C" fn macos_modal_sheet_last_focus_restored() -> Int32 = "moui_macos_modal_sheet_last_focus_restored"

///|
extern "C" fn macos_modal_sheet_last_sheet_visible() -> Int32 = "moui_macos_modal_sheet_last_sheet_visible"

///|
/// Click the sheet's Confirm (1) or Cancel (0) control, driving the same
/// target/action a user click reaches. Returns 0 when no sheet is open.
extern "C" fn macos_modal_sheet_click(confirm : Int32) -> Int32 = "moui_macos_modal_sheet_click"

///|
/// Pump the main run loop for the given wall-clock interval so AppKit can
/// finish sheet ordering/dismissal animations.
extern "C" fn macos_modal_sheet_drain(seconds : Double) -> Unit = "moui_macos_modal_sheet_drain"
