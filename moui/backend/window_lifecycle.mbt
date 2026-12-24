///|
#derive(Eq, Debug, ToJson)
pub(all) struct WindowId {
  value : Int32
}

///|
pub extend WindowId with Debug::{to_repr}

///|
pub extend WindowId with Eq::{not_equal, equal}

///|
pub extend WindowId with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum WindowLifecyclePhase {
  WindowCreated
  WindowVisible
  WindowFocused
  WindowMinimized
  WindowCloseRequested
  WindowClosed
}

///|
pub extend WindowLifecyclePhase with Debug::{to_repr}

///|
pub extend WindowLifecyclePhase with Eq::{not_equal, equal}

///|
pub extend WindowLifecyclePhase with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct WindowScene {
  scene_id : String
  payload : String
}

///|
pub extend WindowScene with Debug::{to_repr}

///|
pub extend WindowScene with Eq::{not_equal, equal}

///|
pub extend WindowScene with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct WindowRecord {
  id : WindowId
  title : String
  scene : WindowScene
  metrics : @core.SurfaceMetrics
  phase : WindowLifecyclePhase
  primary : Bool
  /// Last observed/requested maximize state. Focus and maximized are
  /// independent facts, so they are separate fields rather than more
  /// `WindowLifecyclePhase` variants ("focused + maximized" stays expressible).
  maximized : Bool
  /// Last observed/requested fullscreen state.
  fullscreen : Bool
}

///|
pub extend WindowRecord with Debug::{to_repr}

///|
pub extend WindowRecord with Eq::{not_equal, equal}

///|
pub extend WindowRecord with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct WindowOpenRequest {
  title : String
  scene : WindowScene
  metrics : @core.SurfaceMetrics
  primary : Bool
}

///|
pub extend WindowOpenRequest with Debug::{to_repr}

///|
pub extend WindowOpenRequest with Eq::{not_equal, equal}

///|
pub extend WindowOpenRequest with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum WindowRequest {
  OpenWindow(WindowOpenRequest)
  FocusWindow(WindowId)
  CloseWindow(WindowId)
  ResizeWindow(WindowId, @core.SurfaceMetrics)
  MinimizeWindow(WindowId)
  ShowWindow(WindowId)
  SetPrimaryWindow(WindowId)
  /// Maximize (zoom) the window.
  MaximizeWindow(WindowId)
  /// Leave maximized/fullscreen state; this does not clear minimized state.
  RestoreWindow(WindowId)
  /// Enter or leave fullscreen.
  SetFullscreenWindow(WindowId, Bool)
  /// Show or hide native decorations (client-side chrome stays untouched).
  SetDecorationsWindow(WindowId, Bool)
}

///|
pub extend WindowRequest with Debug::{to_repr}

///|
pub extend WindowRequest with Eq::{not_equal, equal}

///|
pub extend WindowRequest with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum WindowRequestResult {
  WindowOpened(WindowId)
  WindowUpdated(WindowId)
  WindowRejected(String)
}

///|
pub extend WindowRequestResult with Debug::{to_repr}

///|
pub extend WindowRequestResult with Eq::{not_equal, equal}

///|
pub extend WindowRequestResult with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct WindowRequestCompletion {
  request : WindowRequest
  result : WindowRequestResult
}

///|
pub extend WindowRequestCompletion with Debug::{to_repr}

///|
pub extend WindowRequestCompletion with Eq::{not_equal, equal}

///|
pub extend WindowRequestCompletion with ToJson::{to_json}

///|
pub fn WindowId::new(value : Int32) -> WindowId {
  { value, }
}

///|
pub fn WindowScene::new(
  scene_id~ : String,
  payload~ : String = "",
) -> WindowScene {
  { scene_id, payload, }
}

///|
pub fn WindowScene::main() -> WindowScene {
  WindowScene::new(scene_id="main")
}

///|
pub fn WindowRecord::new(
  id~ : WindowId,
  title~ : String,
  scene~ : WindowScene = WindowScene::main(),
  metrics~ : @core.SurfaceMetrics,
  phase~ : WindowLifecyclePhase = WindowCreated,
  primary~ : Bool = false,
) -> WindowRecord {
  {
    id,
    title,
    scene,
    metrics,
    phase,
    primary,
    maximized: false,
    fullscreen: false,
  }
}

///|
pub fn WindowOpenRequest::new(
  title~ : String,
  scene~ : WindowScene = WindowScene::main(),
  metrics~ : @core.SurfaceMetrics,
  primary~ : Bool = false,
) -> WindowOpenRequest {
  { title, scene, metrics, primary, }
}
