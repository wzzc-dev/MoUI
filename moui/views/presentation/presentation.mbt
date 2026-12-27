///|
/// A presentation kind describes the interaction and semantic role of a
/// surface. The runtime may use this value when selecting focus and host
/// presentation behavior.
#derive(Eq, Debug)
pub(all) enum PresentationKind {
  Popover
  Dialog
  Sheet
  Tooltip
  ContextMenu
  Toast
}

///|
pub extend PresentationKind with Debug::{to_repr}

///|
pub extend PresentationKind with Eq::{not_equal, equal}

///|
/// An anchor is a stable view key, a viewport point, or — inside
/// `popup_host` — the host node's own base frame.
#derive(Eq, Debug)
pub(all) enum PresentationAnchor {
  StableKey(String)
  Viewport(@core.Point)
  HostBase
}

///|
pub extend PresentationAnchor with Debug::{to_repr}

///|
pub extend PresentationAnchor with Eq::{not_equal, equal}

///|
/// Candidate placement around an anchor. Candidates are tried in order.
/// `Start` and `End` name the anchor's leading and trailing edges, and
/// `Left`/`Right` are the two physical sides, so right-to-left layout mirrors
/// each candidate rather than using a second set of names.
#derive(Eq, Debug)
pub(all) enum PresentationPlacementCandidate {
  AboveStart
  AboveCenter
  AboveEnd
  BelowStart
  BelowCenter
  BelowEnd
  LeftStart
  LeftCenter
  LeftEnd
  RightStart
  RightCenter
  RightEnd
  Center
}

///|
pub extend PresentationPlacementCandidate with Debug::{to_repr}

///|
pub extend PresentationPlacementCandidate with Eq::{not_equal, equal}

///|
/// Placement policy shared by view-level and host presentations. The anchor
/// itself lives on `PresentationSpec`; a placement only describes where around
/// that anchor the surface may land.
#derive(Eq, Debug)
pub(all) struct PresentationPlacement {
  candidates : Array[PresentationPlacementCandidate]
  viewport_insets : @core.Insets
  clamp_to_viewport : Bool
}

///|
pub extend PresentationPlacement with Debug::{to_repr}

///|
pub extend PresentationPlacement with Eq::{not_equal, equal}

///|
/// Whether a presentation blocks background interaction and semantics.
#derive(Eq, Debug)
pub(all) enum PresentationModality {
  NonModal
  Modal
}

///|
pub extend PresentationModality with Debug::{to_repr}

///|
pub extend PresentationModality with Eq::{not_equal, equal}

///|
/// System and pointer dismissal policy. Sending a message is intentionally
/// separate from the modal input barrier: a modal can block input without
/// being dismissible.
pub(all) struct PresentationDismissPolicy[Msg] {
  outside_tap : Bool
  escape : Bool
  system_back : Bool
  host_close : Bool
  message : Msg?
}

///|
/// Host routing preference. Unavailable native hosts must fall back to the
/// view-level surface unless `NativeRequired` is selected.
#derive(Eq, Debug)
pub(all) enum PresentationHostPolicy {
  ViewOnly
  PreferNative
  NativeRequired
}

///|
pub extend PresentationHostPolicy with Debug::{to_repr}

///|
pub extend PresentationHostPolicy with Eq::{not_equal, equal}

///|
/// Whether this policy should issue a host request when the platform reports
/// native modal capability. A failed request must still use the view surface.
pub fn PresentationHostPolicy::requests_native(
  self : PresentationHostPolicy,
  capability_available : Bool,
) -> Bool {
  if !capability_available {
    false
  } else {
    match self {
      ViewOnly => false
      PreferNative => true
      NativeRequired => true
    }
  }
}

///|
/// Pending and rejected host requests retain the view-level surface. Only an
/// accepted request may switch the same presentation to native-only.
pub fn PresentationHostPolicy::shows_view_surface(
  self : PresentationHostPolicy,
  native_accepted : Bool,
) -> Bool {
  match self {
    ViewOnly => true
    PreferNative | NativeRequired => !native_accepted
  }
}

///|
/// Standard presentation transition. Runtime/theme motion may sample this;
/// reduced-motion hosts should complete it immediately.
#derive(Eq, Debug)
pub(all) enum PresentationTransition {
  Fade
  Scale
  Slide
  None
}

///|
pub extend PresentationTransition with Debug::{to_repr}

///|
pub extend PresentationTransition with Eq::{not_equal, equal}

///|
/// Convert the presentation-level vocabulary to the shared motion primitive.
/// Runtime hosts sample this with their frame clock and reduced-motion
/// preference. Scale and slide also fade: a surface that only shrinks or
/// moves would pop out at the end of the exit transition.
pub fn PresentationTransition::spec(
  self : PresentationTransition,
) -> @core.TransitionSpec {
  match self {
    Fade => @core.TransitionSpec::fade()
    Scale =>
      @core.TransitionSpec::new(
        from=@core.TransitionStyle::identity()
          .with_opacity(0.0)
          .with_scale(sx=0.96, sy=0.96),
      )
    Slide =>
      @core.TransitionSpec::new(
        from=@core.TransitionStyle::identity()
          .with_opacity(0.0)
          .with_offset(dx=0.0, dy=12.0),
      )
    None => @core.TransitionSpec::new(duration_ms=0.0)
  }
}

///|
/// A TEA-owned presentation declaration. The list passed to `overlay_host`
/// is ordered from back to front; dismiss and input always operate from the
/// front-most entry.
pub struct PresentationSpec[Msg] {
  id : String
  kind : PresentationKind
  anchor : PresentationAnchor
  placement : PresentationPlacement
  content : @core.View[Msg]
  modality : PresentationModality
  dismiss : PresentationDismissPolicy[Msg]
  host_policy : PresentationHostPolicy
  transition : PresentationTransition
  presented : Bool
  /// Popup content at least as wide as the anchor (picker-style controls).
  match_anchor_width : Bool
}

///|
/// Construct a presentation declaration. App model state owns `presented` and
/// the content; runtime/host state is deliberately not stored here.
pub fn[Msg] PresentationSpec::new(
  id~ : String,
  kind~ : PresentationKind,
  content~ : @core.View[Msg],
  anchor~ : PresentationAnchor = Viewport(@core.Point::new(x=0.0, y=0.0)),
  placement~ : PresentationPlacement? = None,
  modality~ : PresentationModality = NonModal,
  dismiss~ : PresentationDismissPolicy[Msg] = PresentationDismissPolicy::none(),
  host_policy~ : PresentationHostPolicy = ViewOnly,
  transition~ : PresentationTransition = Fade,
  presented~ : Bool = true,
  match_anchor_width~ : Bool = false,
) -> PresentationSpec[Msg] {
  let resolved_placement = placement.unwrap_or(PresentationPlacement::new())
  {
    id,
    kind,
    anchor,
    placement: resolved_placement,
    content,
    modality,
    dismiss,
    host_policy,
    transition,
    presented,
    match_anchor_width,
  }
}

///|
/// Return a non-dismissible policy. This is useful for modal progress and
/// authentication surfaces that must block input until the app closes them.
pub fn[Msg] PresentationDismissPolicy::none() -> PresentationDismissPolicy[Msg] {
  {
    outside_tap: false,
    escape: false,
    system_back: false,
    host_close: false,
    message: None,
  }
}

///|
/// Construct a policy with independent outside/Escape/Back/host switches.
pub fn[Msg] PresentationDismissPolicy::new(
  outside_tap~ : Bool = false,
  escape~ : Bool = true,
  system_back~ : Bool = true,
  host_close~ : Bool = true,
  message~ : Msg? = None,
) -> PresentationDismissPolicy[Msg] {
  { outside_tap, escape, system_back, host_close, message, }
}

///|
pub fn PresentationPlacement::new(
  candidates~ : Array[PresentationPlacementCandidate] = [BelowStart],
  viewport_insets~ : @core.Insets = @core.Insets::all(8.0),
  clamp_to_viewport~ : Bool = true,
) -> PresentationPlacement {
  { candidates: candidates.copy(), viewport_insets, clamp_to_viewport, }
}

///|
pub fn PresentationPlacement::viewport(
  candidates~ : Array[PresentationPlacementCandidate] = [Center],
  viewport_insets~ : @core.Insets = @core.Insets::all(8.0),
) -> PresentationPlacement {
  PresentationPlacement::new(candidates~, viewport_insets~)
}

///|
/// Resolve a placement from an anchor frame and viewport. Candidates are
/// attempted in declaration order; when none fit, the first candidate is
/// clamped to the inset viewport. Candidates are declared in reading order, so
/// right-to-left layout mirrors each one before measuring the fit.
pub fn PresentationPlacement::resolve(
  self : PresentationPlacement,
  anchor_frame : @core.Rect,
  viewport : @core.Rect,
  content_size : @core.Size,
  direction~ : @core.LayoutDirection,
) -> @core.Rect {
  // The margin pair is authored as leading/trailing distances, so under
  // right-to-left the available rect starts at the mirrored inset.
  let insets = self.viewport_insets.mirrored(direction)
  let available = @core.Rect::new(
    x=viewport.origin.x + insets.left,
    y=viewport.origin.y + insets.top,
    width=@common.view_max_double(
      0.0,
      viewport.size.width - insets.left - insets.right,
    ),
    height=@common.view_max_double(
      0.0,
      viewport.size.height - insets.top - insets.bottom,
    ),
  )
  let mut first = @core.Rect::new(
    x=available.origin.x,
    y=available.origin.y,
    width=content_size.width,
    height=content_size.height,
  )
  for candidate in self.candidates {
    let proposed = presentation_candidate_rect(
      candidate, anchor_frame, content_size, direction,
    )
    if first.origin.x == available.origin.x &&
      first.origin.y == available.origin.y {
      first = proposed
    }
    if available.contains(
        @core.Point::new(x=proposed.origin.x, y=proposed.origin.y),
      ) &&
      proposed.max_x() <= available.max_x() &&
      proposed.max_y() <= available.max_y() {
      return proposed
    }
  }
  if self.clamp_to_viewport {
    clamp_presentation_rect(first, available)
  } else {
    first
  }
}

///|
/// Reflect one candidate into the reading direction. `Start`/`End` flip because
/// they name the anchor's leading and trailing edges, `Left`/`Right` flip
/// because they name physical sides, and the Above/Below axis is direction
/// neutral. Centered variants are already symmetric, and for the side
/// candidates `Start`/`Center`/`End` share one rectangle, so the suffix is kept.
fn presentation_mirrored_candidate(
  candidate : PresentationPlacementCandidate,
  direction : @core.LayoutDirection,
) -> PresentationPlacementCandidate {
  match direction {
    LeftToRight => candidate
    RightToLeft =>
      match candidate {
        AboveStart => AboveEnd
        AboveEnd => AboveStart
        BelowStart => BelowEnd
        BelowEnd => BelowStart
        LeftStart => RightStart
        LeftCenter => RightCenter
        LeftEnd => RightEnd
        RightStart => LeftStart
        RightCenter => LeftCenter
        RightEnd => LeftEnd
        AboveCenter | BelowCenter | Center => candidate
      }
  }
}

///|
fn presentation_candidate_rect(
  candidate : PresentationPlacementCandidate,
  anchor : @core.Rect,
  size : @core.Size,
  direction : @core.LayoutDirection,
) -> @core.Rect {
  let candidate = presentation_mirrored_candidate(candidate, direction)
  let x = match candidate {
    AboveStart | BelowStart | LeftStart | RightStart => anchor.origin.x
    AboveCenter | BelowCenter | LeftCenter | RightCenter | Center =>
      anchor.origin.x + (anchor.size.width - size.width) / 2.0
    AboveEnd | BelowEnd | LeftEnd | RightEnd => anchor.max_x() - size.width
  }
  let y = match candidate {
    AboveStart | AboveCenter | AboveEnd => anchor.origin.y - size.height
    BelowStart | BelowCenter | BelowEnd => anchor.max_y()
    LeftStart | LeftCenter | LeftEnd => anchor.origin.y
    RightStart | RightCenter | RightEnd => anchor.origin.y
    Center => anchor.origin.y + (anchor.size.height - size.height) / 2.0
  }
  let adjusted_x = match candidate {
    LeftStart | LeftCenter | LeftEnd => anchor.origin.x - size.width
    RightStart | RightCenter | RightEnd => anchor.max_x()
    _ => x
  }
  @core.Rect::new(x=adjusted_x, y~, width=size.width, height=size.height)
}

///|
fn clamp_presentation_rect(
  rect : @core.Rect,
  bounds : @core.Rect,
) -> @core.Rect {
  let max_x = bounds.max_x() - rect.size.width
  let max_y = bounds.max_y() - rect.size.height
  @core.Rect::new(
    x=rect.origin.x.clamp(
      min=bounds.origin.x,
      max=@common.view_max_double(bounds.origin.x, max_x),
    ),
    y=rect.origin.y.clamp(
      min=bounds.origin.y,
      max=@common.view_max_double(bounds.origin.y, max_y),
    ),
    width=@common.view_min_double(rect.size.width, bounds.size.width),
    height=@common.view_min_double(rect.size.height, bounds.size.height),
  )
}

///|
pub fn PresentationAnchor::stable_key(key : String) -> PresentationAnchor {
  StableKey(key)
}

///|
pub fn PresentationAnchor::viewport_point(
  point : @core.Point,
) -> PresentationAnchor {
  Viewport(point)
}

///|
pub fn[Msg] PresentationSpec::id(self : PresentationSpec[Msg]) -> String {
  self.id
}

///|
pub fn[Msg] PresentationSpec::kind(
  self : PresentationSpec[Msg],
) -> PresentationKind {
  self.kind
}

///|
pub fn[Msg] PresentationSpec::anchor(
  self : PresentationSpec[Msg],
) -> PresentationAnchor {
  self.anchor
}

///|
pub fn[Msg] PresentationSpec::placement(
  self : PresentationSpec[Msg],
) -> PresentationPlacement {
  self.placement
}

///|
pub fn[Msg] PresentationSpec::content(
  self : PresentationSpec[Msg],
) -> @core.View[Msg] {
  self.content
}

///|
pub fn[Msg] PresentationSpec::modality(
  self : PresentationSpec[Msg],
) -> PresentationModality {
  self.modality
}

///|
pub fn[Msg] PresentationSpec::dismiss_policy(
  self : PresentationSpec[Msg],
) -> PresentationDismissPolicy[Msg] {
  self.dismiss
}

///|
pub fn[Msg] PresentationSpec::host_policy(
  self : PresentationSpec[Msg],
) -> PresentationHostPolicy {
  self.host_policy
}

///|
pub fn[Msg] PresentationSpec::transition(
  self : PresentationSpec[Msg],
) -> PresentationTransition {
  self.transition
}

///|
pub fn[Msg] PresentationSpec::presented(self : PresentationSpec[Msg]) -> Bool {
  self.presented
}

///|
pub fn[Msg] PresentationSpec::match_anchor_width(
  self : PresentationSpec[Msg],
) -> Bool {
  self.match_anchor_width
}

///|
pub fn[Msg] PresentationDismissPolicy::allows_outside_tap(
  self : PresentationDismissPolicy[Msg],
) -> Bool {
  self.outside_tap
}

///|
pub fn[Msg] PresentationDismissPolicy::allows_escape(
  self : PresentationDismissPolicy[Msg],
) -> Bool {
  self.escape
}

///|
pub fn[Msg] PresentationDismissPolicy::allows_system_back(
  self : PresentationDismissPolicy[Msg],
) -> Bool {
  self.system_back
}

///|
pub fn[Msg] PresentationDismissPolicy::allows_host_close(
  self : PresentationDismissPolicy[Msg],
) -> Bool {
  self.host_close
}

///|
pub fn[Msg] PresentationDismissPolicy::message(
  self : PresentationDismissPolicy[Msg],
) -> Msg? {
  self.message
}

///|
/// The sole composition entrypoint for app presentations. The order of
/// `presentations` is preserved and the last active presentation is painted
/// top-most. Inactive entries do not add layout or hit-test children.
pub fn[Msg] overlay_host(
  base : @core.View[Msg],
  presentations : Array[PresentationSpec[Msg]],
) -> @core.View[Msg] {
  overlay_host_with_sizing(base, presentations, sizing=ViewportSized)
}

///|
/// Composition entrypoint for control-internal popups. The host sizes to its
/// base child (like an in-place stack) while popup children are placed by the
/// runtime's post-layout placement pass: they escape ancestor clipping, flip
/// and clamp around the host frame (`PresentationAnchor::HostBase`), and take
/// part in presentation semantics and dismissal.
pub fn[Msg] popup_host(
  base : @core.View[Msg],
  popups : Array[PresentationSpec[Msg]],
) -> @core.View[Msg] {
  overlay_host_with_sizing(base, popups, sizing=BaseSized)
}

///|
/// Control popup host whose base fills the parent-allocated frame instead of
/// shrinking to its intrinsic size. Use this for form controls such as a picker
/// that are placed in a `frame(width=..., height=...)`; tooltips and buttons
/// keep `popup_host`'s base-sized behavior.
pub fn[Msg] popup_host_fill(
  base : @core.View[Msg],
  popups : Array[PresentationSpec[Msg]],
) -> @core.View[Msg] {
  overlay_host_with_sizing(base, popups, sizing=BaseFill)
}

///|
/// 这个浮层**要不要挂一层屏障子节点**。
///
/// 屏障的职责有两件，任一成立就要挂：
/// - **模态输入遮蔽**（`Modal`）：背景不可点，且画一层压暗；
/// - **点别处关闭**（`outside_tap`）：接住菜单之外的按下并回关闭消息。
///
/// **三处必须用同一个判据**（`overlay_host_with_sizing` 建子节点、
/// `OverlayHostNode::layout` 排帧、`place_overlays` 数下标）。早先只有
/// 「建子节点」那一处判 `Modal`，而 `layout` / `place_overlays` 也各自
/// 判一次——三份条件一旦不一致，子节点数与帧数就对不上，浮层会整层错位
/// 或消失（改这一处时实测到了：菜单直接不渲染）。
fn[Msg] presentation_needs_barrier(
  presentation : PresentationSpec[Msg],
) -> Bool {
  presentation.modality is Modal || presentation.dismiss.outside_tap
}

///|
/// Map an overlay host child position back to its presentation so the runtime
/// receives the declared transition instead of a fade-only flag. A modal
/// barrier shares the presentation's transition so its scrim fades with the
/// surface; an invisible outside-tap barrier opts out of motion. The mapping
/// mirrors `overlay_host_with_sizing` child order, `OverlayHostNode::layout`,
/// and `place_overlays`: base at 0, then for each presented spec its optional
/// barrier and content.
fn[Msg] overlay_host_child_transition(
  presentations : Array[PresentationSpec[Msg]],
  child_index : Int32,
) -> @core.TransitionSpec? {
  let mut index = 1
  for presentation in presentations {
    if presentation.presented {
      if presentation_needs_barrier(presentation) {
        if index == child_index {
          return if presentation.modality is Modal {
            Some(presentation.transition.spec())
          } else {
            Some(@core.TransitionSpec::new(duration_ms=0.0))
          }
        }
        index = index + 1
      }
      if index == child_index {
        return Some(presentation.transition.spec())
      }
      index = index + 1
    }
  }
  None
}

///|
fn[Msg] overlay_host_with_sizing(
  base : @core.View[Msg],
  presentations : Array[PresentationSpec[Msg]],
  sizing~ : OverlayHostSizing,
) -> @core.View[Msg] {
  let deepest_modal = deepest_modal_index(presentations)
  let base_child = if deepest_modal >= 0 { base.hide_semantics() } else { base }
  let children : Array[@core.View[Msg]] = [base_child]
  for index, presentation in presentations {
    if presentation.presented {
      // 判据单点定义在 `presentation_needs_barrier`：`outside_tap` 属于
      // **关闭策略**而不是模态性（`PresentationDismissPolicy` 的注释也说
      // 「发送消息与模态输入屏障是刻意分开的」），所以非模态浮层同样要挂
      // ——否则上下文菜单传了 `outside_tap=true` 也永远收不到关闭消息。
      if presentation_needs_barrier(presentation) {
        children.push(presentation_barrier(presentation))
      }
      children.push(
        presentation_surface(
          presentation,
          visible_semantics=deepest_modal < 0 || index >= deepest_modal,
        ),
      )
    }
  }
  let host_presentations = presentations.copy()
  let host = @core.View::from_node(
    OverlayHostNode::{ presentations: host_presentations, sizing, },
    children=_node => children,
    event=(node, context) => node.event_result(context),
  )
  host.with_overlay_child_transitions(transitions=child_index => {
    overlay_host_child_transition(host_presentations, child_index)
  })
}

///|
fn[Msg] deepest_modal_index(
  presentations : Array[PresentationSpec[Msg]],
) -> Int32 {
  let mut result = -1
  for index, presentation in presentations {
    if presentation.presented && presentation.modality is Modal {
      result = index
    }
  }
  result
}

///|
/// Sizing mode of an overlay host. `ViewportSized` hosts fill their
/// constraints (app presentations); `BaseSized` hosts size to their base
/// child (control popups) and anchor popups to their own frame.
priv enum OverlayHostSizing {
  ViewportSized
  BaseSized
  /// Base-owned popup whose trigger fills the parent-allocated space.
  BaseFill
}

///|
priv struct OverlayHostNode[Msg] {
  presentations : Array[PresentationSpec[Msg]]
  sizing : OverlayHostSizing
}

///|
impl[Msg] @core.ViewNode for OverlayHostNode[Msg] with fn identity(_self) {
  @core.ViewIdentity::new(kind="OverlayHost")
}

///|
impl[Msg] @core.ViewNode for OverlayHostNode[Msg] with fn child_constraints(
  self,
  constraints,
) {
  if self.sizing is BaseSized || self.sizing is BaseFill {
    // Control popups (tooltip / dropdown / context menu) size to their own
    // content. The host often sits in a narrow control column (e.g. the
    // 34pt Studio icon bar); inheriting that column's tight constraints
    // would clamp the popup itself, collapsing a tooltip to a 2pt sliver.
    // Relax here - not on a content wrapper - because the runtime clamps
    // every node's measured size back into its parent's child constraints.
    @core.Constraints::unbounded()
  } else {
    // A viewport-sized host fills the viewport; the base child keeps the
    // size it measured for itself. Relaxing the minimum lets a base that
    // wants to be content-sized (a toolbar, an anchored anchor) stay that
    // size — the host still places it at the origin of the viewport.
    constraints.loosen()
  }
}

///|

///|
fn[Msg] presentation_content_size(
  presentation : PresentationSpec[Msg],
  measured : @core.Size,
  anchor_width : Double,
) -> @core.Size {
  if presentation.match_anchor_width {
    @core.Size::new(
      width=@common.view_max_double(measured.width, anchor_width),
      height=measured.height,
    )
  } else {
    measured
  }
}

///|
impl[Msg] @core.ViewNode for OverlayHostNode[Msg] with fn layout(self, ctx) {
  let viewport = ctx.constraints.constrain(ctx.constraints.max)
  let host_size = match self.sizing {
    ViewportSized => viewport
    BaseSized =>
      // Base-sized hosts (tooltips, buttons) size to their base child. The
      // base's measured size is authoritative even when a parent frame is
      // larger.
      if ctx.child_sizes.length() > 0 {
        ctx.child_sizes[0]
      } else {
        @core.Size::new(width=0.0, height=0.0)
      }
    BaseFill => {
      // Controls such as a picker fill the space their parent allocated. The
      // base child is still measured intrinsically; its placed frame below is
      // the host frame, so paint/hit-testing span the same box.
      let max = ctx.constraints.max
      if max.width > 0.0 &&
        max.width < 1.0e9 &&
        max.height > 0.0 &&
        max.height < 1.0e9 {
        max
      } else if ctx.child_sizes.length() > 0 {
        ctx.child_sizes[0]
      } else {
        @core.Size::new(width=0.0, height=0.0)
      }
    }
  }
  let anchor_width = match self.sizing {
    BaseFill => host_size.width
    BaseSized =>
      if ctx.child_sizes.length() > 0 {
        ctx.child_sizes[0].width
      } else {
        0.0
      }
    ViewportSized => viewport.width
  }
  let frames : Array[@core.Rect] = [
    @core.Rect::new(
      x=0.0,
      y=0.0,
      width=host_size.width,
      height=host_size.height,
    ),
  ]
  let mut child_index = 1
  for presentation in self.presentations {
    if presentation.presented {
      if presentation_needs_barrier(presentation) {
        frames.push(
          @core.Rect::new(
            x=0.0,
            y=0.0,
            width=viewport.width,
            height=viewport.height,
          ),
        )
        child_index = child_index + 1
      }
      let measured = if child_index < ctx.child_sizes.length() {
        ctx.child_sizes[child_index]
      } else {
        @core.Size::new(width=0.0, height=0.0)
      }
      // Placement is provisional: sizes are final, origins are placeholders.
      // The runtime's post-layout placement pass resolves anchors and assigns
      // the absolute frame via `place_overlays`.
      let content_size = presentation_content_size(
        presentation, measured, anchor_width,
      )
      frames.push(
        @core.Rect::new(
          x=0.0,
          y=0.0,
          width=content_size.width,
          height=content_size.height,
        ),
      )
      child_index = child_index + 1
    }
  }
  @core.ViewLayoutResult::new(size=host_size, child_frames=frames)
}

///|
impl[Msg] @core.ViewNode for OverlayHostNode[Msg] with fn place_overlays(
  self,
  context,
) {
  let viewport_rect = context.viewport
  // `HostBase` anchors to the base child's frame: the host's placed frame may
  // be stretched by its parent, but the control the popup belongs to is the
  // base child at the host origin.
  let host_base_frame = match self.sizing {
    BaseFill =>
      // The placed base is the host frame (the trigger filled its frame).
      @core.Rect::new(
        x=context.host_frame.origin.x,
        y=context.host_frame.origin.y,
        width=context.host_frame.size.width,
        height=context.host_frame.size.height,
      )
    _ =>
      // Base-sized hosts anchor to the base child, not a stretched host frame.
      @core.Rect::new(
        x=context.host_frame.origin.x,
        y=context.host_frame.origin.y,
        width=if context.child_sizes.length() > 0 {
          context.child_sizes[0].width
        } else {
          0.0
        },
        height=if context.child_sizes.length() > 0 {
          context.child_sizes[0].height
        } else {
          0.0
        },
      )
  }
  let pairs : Array[(Int32, @core.Rect)] = []
  let mut child_index = 1
  for presentation in self.presentations {
    if presentation.presented {
      if presentation_needs_barrier(presentation) {
        // The barrier covers the viewport, not the base-sized host. Mark it as
        // an overlay child so hit-testing sees it outside the host frame;
        // otherwise a control popup's outside-tap area is clipped to the
        // trigger and clicks beside it fall through to the background.
        //
        // A viewport-sized host already spans the viewport, so its barrier
        // stays in-flow. Hoisting it there is not free: the runtime treats
        // in-flow siblings under a reached overlay child as covered even when
        // the overlay passed the event through (non-modal barriers only
        // consume `Down`), so a toast would kill hover under the whole app.
        if self.sizing is BaseSized || self.sizing is BaseFill {
          pairs.push(
            (
              child_index,
              @core.Rect::new(
                x=viewport_rect.origin.x,
                y=viewport_rect.origin.y,
                width=viewport_rect.size.width,
                height=viewport_rect.size.height,
              ),
            ),
          )
        }
        child_index = child_index + 1
      }
      let measured = if child_index < context.child_sizes.length() {
        context.child_sizes[child_index]
      } else {
        @core.Size::new(width=0.0, height=0.0)
      }
      let measured = presentation_content_size(
        presentation,
        measured,
        host_base_frame.size.width,
      )
      let anchor_frame = presentation_anchor_frame(
        presentation.anchor,
        viewport_rect,
        host_base_frame,
        context.anchor_frames,
      )
      let frame = match presentation.kind {
        Toast if self.sizing is ViewportSized =>
          @core.Rect::new(
            x=(viewport_rect.size.width - measured.width) / 2.0,
            y=viewport_rect.size.height -
              measured.height -
              presentation.placement.viewport_insets.bottom,
            width=measured.width,
            height=measured.height,
          )
        Dialog if self.sizing is ViewportSized =>
          @core.Rect::new(
            x=(viewport_rect.size.width - measured.width) / 2.0,
            y=(viewport_rect.size.height - measured.height) / 2.0,
            width=measured.width,
            height=measured.height,
          )
        Sheet if self.sizing is ViewportSized =>
          @core.Rect::new(
            x=(viewport_rect.size.width - measured.width) / 2.0,
            y=viewport_rect.size.height - measured.height,
            width=measured.width,
            height=measured.height,
          )
        _ =>
          presentation.placement.resolve(
            anchor_frame,
            viewport_rect,
            measured,
            direction=context.layout_direction,
          )
      }
      pairs.push((child_index, frame))
      child_index = child_index + 1
    }
  }
  if pairs.is_empty() {
    None
  } else {
    Some(pairs)
  }
}

///|
impl[Msg] @core.ViewNode for OverlayHostNode[Msg] with fn keyboard_policy(_self) {
  TopMostDismissal
}

///|
impl[Msg] @core.ViewNode for OverlayHostNode[Msg] with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}

///|
fn presentation_anchor_frame(
  anchor : PresentationAnchor,
  viewport : @core.Rect,
  host_frame : @core.Rect,
  anchor_frames : Array[(String, @core.Rect)],
) -> @core.Rect {
  match anchor {
    Viewport(point) =>
      @core.Rect::new(x=point.x, y=point.y, width=0.0, height=0.0)
    HostBase => host_frame
    StableKey(key) => {
      for entry in anchor_frames {
        if entry.0 == key {
          return entry.1
        }
      }
      // The anchor snapshot may lag one frame behind a just-mounted key; the
      // placement pass runs every frame, so this converges without a second
      // layout pass. Fall back to the viewport center meanwhile.
      @core.Rect::new(
        x=viewport.origin.x + viewport.size.width / 2.0,
        y=viewport.origin.y + viewport.size.height / 2.0,
        width=0.0,
        height=0.0,
      )
    }
  }
}

///|
fn[Msg] OverlayHostNode::event_result(
  self : OverlayHostNode[Msg],
  context : @core.ViewEventContext,
) -> @core.ViewEventResult[Msg] {
  match context.event {
    Keyboard(event) =>
      if event.pressed &&
        (
          event.key == "Escape" ||
          event.key == "Back" ||
          event.key == "HostClose"
        ) {
        let mut index = self.presentations.length() - 1
        while index >= 0 {
          let presentation = self.presentations[index]
          let allowed = if event.key == "Escape" {
            presentation.dismiss.escape
          } else if event.key == "Back" {
            presentation.dismiss.system_back
          } else {
            presentation.dismiss.host_close
          }
          if presentation.presented && allowed {
            match presentation.dismiss.message {
              Some(message) => return @core.ViewEventResult::message(message)
              None =>
                return {
                  ..@core.ViewEventResult::ignored(),
                  changed: true,
                  captured: true,
                }
            }
          }
          index = index - 1
        }
        @core.ViewEventResult::ignored()
      } else {
        @core.ViewEventResult::ignored()
      }
    _ => @core.ViewEventResult::ignored()
  }
}

///|
fn[Msg] presentation_barrier(
  presentation : PresentationSpec[Msg],
) -> @core.View[Msg] {
  @core.View::from_node(
    PresentationBarrier::{
      id: presentation.id,
      message: if presentation.dismiss.outside_tap {
        presentation.dismiss.message
      } else {
        None
      },
      scrim: presentation.modality is Modal,
    },
    event=(node, context) => {
      match context.event {
        Pointer(event) =>
          if event.phase == Down {
            match node.message {
              Some(message) => @core.ViewEventResult::message(message)
              None =>
                {
                  ..@core.ViewEventResult::ignored(),
                  changed: true,
                  captured: true,
                  dirty: ViewPaintDirty,
                }
            }
          } else if !node.scrim && event.phase != Down {
            // 非模态屏障（toast / 上下文菜单：只为「点别处关闭」而挂的）
            // **只**消费 `Down`，其余相位一律放行。
            //
            // 放行 `Move` 是为了 **hover**：悬停是 `Move` 驱动的转移沿回调，
            // 而屏障一旦「消费」事件，运行时就会把覆盖点之下的在流子节点
            // 整帧跳过。屏上只要有一条 toast（导入/保存/编译成功都会发），
            // **整个 app 的悬停就全部失效**——包括顶栏那些早就存在的图标
            // 按钮。行内动作只在悬停出现的控件会因此变成死 UI。
            //
            // 放行 `Up` 是为了**点击**：`Down` 被屏障接住并派发关闭消息之后，
            // 同一次点击的 `Up` 不该继续占着「已覆盖」标记。
            //
            // 这里原先只为**滚轮**开特例（`wheel_delta != 0` 的 `Move`），
            // 于是「能滚但悬停/点击不灵」同时成立，把同一个根因拆成了两个
            // 看起来无关的症状。判据现在统一成「非模态 = 只吃 Down」。
            @core.ViewEventResult::ignored()
          } else {
            // A modal barrier consumes every pointer phase, even when it has no
            // dismiss message, so background content cannot observe the event.
            {
              ..@core.ViewEventResult::ignored(),
              changed: true,
              captured: true,
            }
          }
        _ => @core.ViewEventResult::ignored()
      }
    },
  )
}

///|
fn[Msg] presentation_surface(
  presentation : PresentationSpec[Msg],
  visible_semantics~ : Bool,
) -> @core.View[Msg] {
  let mut content = presentation.content
  match presentation.kind {
    Dialog | Sheet =>
      content = content
        .semantics_role(Dialog)
        .semantics_state(modal=presentation.modality is Modal)
        .focus_trap()
    _ => ()
  }
  if !visible_semantics {
    content = content.hide_semantics()
  }
  @core.View::from_node(
    PresentationSurfaceGuard::{
      id: presentation.id,
      dismiss: presentation.dismiss.message,
    },
    children=_node => [content],
    event=(node, context) => node.event_result(context),
    semantics_actions=node => {
      match node.dismiss {
        Some(message) =>
          [
            @core.ViewSemanticsActionHandler::dismiss(_ctx => {
              @core.ViewSemanticsActionResult::message(message)
            }),
          ]
        None => []
      }
    },
  )
}

///|
priv struct PresentationSurfaceGuard[Msg] {
  id : String
  dismiss : Msg?
}

///|
impl[Msg] @core.ViewNode for PresentationSurfaceGuard[Msg] with fn identity(
  self,
) {
  @core.ViewIdentity::new(kind="PresentationSurface", key=Some(self.id))
}

///|
impl[Msg] @core.ViewNode for PresentationSurfaceGuard[Msg] with fn layout(
  _self,
  ctx,
) {
  let child_size = match ctx.child_sizes.get(0) {
    Some(size) => size
    None => @core.Size::new(width=0.0, height=0.0)
  }
  // The surface is the content box: when the host expands it (anchor-width
  // matching), the content fills the expanded width rather than staying at its
  // intrinsic measure.
  let size = ctx.constraints.constrain(child_size)
  @core.ViewLayoutResult::new(size~, child_frames=[
    @core.Rect::new(x=0.0, y=0.0, width=size.width, height=size.height),
  ])
}

///|
impl[Msg] @core.ViewNode for PresentationSurfaceGuard[Msg] with fn semantics(
  _self,
) {
  @core.ViewSemanticsInfo::transparent()
}

///|
fn[Msg] PresentationSurfaceGuard::event_result(
  _self : PresentationSurfaceGuard[Msg],
  context : @core.ViewEventContext,
) -> @core.ViewEventResult[Msg] {
  match context.event {
    Pointer(event) =>
      if context.frame.contains(event.position) {
        { ..@core.ViewEventResult::ignored(), changed: true, captured: true, }
      } else {
        @core.ViewEventResult::ignored()
      }
    _ => @core.ViewEventResult::ignored()
  }
}

///|
priv struct PresentationBarrier[Msg] {
  id : String
  message : Msg?
  /// 是否画压暗层。**模态才压暗**；只为「点别处关闭」而挂的屏障是
  /// **透明**的——上下文菜单不该把整个界面压暗（那会读成模态对话框，
  /// 而菜单不是模态的）。
  scrim : Bool
}

///|
impl[Msg] @core.ViewNode for PresentationBarrier[Msg] with fn identity(self) {
  @core.ViewIdentity::new(kind="PresentationBarrier", key=Some(self.id))
}

///|
impl[Msg] @core.ViewNode for PresentationBarrier[Msg] with fn layout(_self, ctx) {
  let size = ctx.constraints.constrain(ctx.constraints.max)
  @core.ViewLayoutResult::new(size~)
}

///|
impl[Msg] @core.ViewNode for PresentationBarrier[Msg] with fn paint(_self, _ctx) {
  {
    ..@core.ViewPaintPlan::empty(),
    commands: if _self.scrim {
      [FillRect(_ctx.frame, @core.Color::rgba(r=0.0, g=0.0, b=0.0, a=0.22))]
    } else {
      []
    },
    overlay_commands: [
      FillRect(_ctx.frame, @core.Color::rgba(r=0.0, g=0.0, b=0.0, a=0.0)),
    ],
  }
}

///|
impl[Msg] @core.ViewNode for PresentationBarrier[Msg] with fn semantics(_self) {
  @core.ViewSemanticsInfo::hidden()
}
