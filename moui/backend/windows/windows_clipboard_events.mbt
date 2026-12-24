///|
#borrow(call_closure)
#owned(callback)
extern "C" fn windows_clipboard_events_install(
  call_closure : FuncRef[
    ((Int32, Int32, Bytes, Bytes) -> Unit, Int32, Int32, Bytes, Bytes) -> Unit,
  ],
  callback : (Int32, Int32, Bytes, Bytes) -> Unit,
) -> Int32 = "moui_windows_clipboard_events_install"

///|
fn windows_clipboard_event_kind(code : Int32) -> @services.ClipboardChangeKind {
  match code {
    0 => Text
    1 => Image
    _ => Other
  }
}

///|
fn windows_clipboard_event_from_callback(
  kind_code : Int32,
  flags : Int32,
  text_bytes : Bytes,
  mime_bytes : Bytes,
) -> @services.ClipboardChangeEvent {
  let text = if (flags & 1) != 0 {
    Some(@utf8.decode_lossy(text_bytes[:], ignore_bom=false))
  } else {
    None
  }
  let mime_type = if (flags & 2) != 0 {
    Some(@utf8.decode_lossy(mime_bytes[:], ignore_bom=false))
  } else {
    None
  }
  @services.ClipboardChangeEvent::new(
    kind=windows_clipboard_event_kind(kind_code),
    text~,
    mime_type~,
  )
}

///|
fn windows_clipboard_change_availability(
  code : Int32,
) -> @services.ClipboardChangeAvailability {
  match code {
    1 => Available
    -1 =>
      Unavailable(
        "Win32 clipboard change notifications are unavailable on this host",
      )
    0 => Unavailable("Win32 AddClipboardFormatListener failed")
    _ =>
      Unavailable(
        "Win32 clipboard change listener installation returned unexpected code " +
        code.to_string(),
      )
  }
}

///|
fn windows_clipboard_change_event_source(
  source : @services.ClipboardChangeEventSource?,
) -> @services.ClipboardChangeEventSource {
  match source {
    Some(source) => source
    None => @services.ClipboardChangeEventSource::new()
  }
}

///|
/// Install the Win32 clipboard listener through a hidden top-level window.
/// The native bridge records the installing thread and emits one event for each
/// WM_CLIPBOARDUPDATE without polling ClipboardServices. Availability is only
/// reported as Available when AddClipboardFormatListener succeeds.
pub fn install_windows_clipboard_events(
  source : @services.ClipboardChangeEventSource,
) -> Bool {
  let result = windows_clipboard_events_install(
    fn(callback, kind, flags, text, mime_type) {
      callback(kind, flags, text, mime_type)
    },
    (kind, flags, text, mime_type) => {
      ignore(
        source.publish(
          windows_clipboard_event_from_callback(kind, flags, text, mime_type),
        ),
      )
    },
  )
  source.set_availability(windows_clipboard_change_availability(result))
  result == 1
}
