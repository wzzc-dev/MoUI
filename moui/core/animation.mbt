///|
#derive(Eq, Debug, ToJson)
pub(all) struct Frame {
  time_ms : Double
  delta_ms : Double
}

///|
pub extend Frame with Debug::{to_repr}

///|
pub extend Frame with Eq::{not_equal, equal}

///|
pub extend Frame with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum AnimationStatus {
  Idle
  Running
  Completed
}

///|
pub extend AnimationStatus with Debug::{to_repr}

///|
pub extend AnimationStatus with Eq::{not_equal, equal}

///|
pub extend AnimationStatus with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum Easing {
  Linear
  EaseIn
  EaseOut
  EaseInOut
}

///|
pub extend Easing with Debug::{to_repr}

///|
pub extend Easing with Eq::{not_equal, equal}

///|
pub extend Easing with ToJson::{to_json}

///|
priv struct Tween {
  from : Double
  to : Double
  easing : Easing
}

///|
#derive(Eq, Debug, ToJson)
pub struct TransitionStyle {
  opacity : Double
  offset : Point
  scale : Point
  foreground : Color?
}

///|
pub extend TransitionStyle with Debug::{to_repr}

///|
pub extend TransitionStyle with Eq::{not_equal, equal}

///|
pub extend TransitionStyle with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub struct TransitionSpec {
  from : TransitionStyle
  to : TransitionStyle
  duration_ms : Double
  easing : Easing
  spring : SpringSpec?
}

///|
pub extend TransitionSpec with Debug::{to_repr}

///|
pub extend TransitionSpec with Eq::{not_equal, equal}

///|
pub extend TransitionSpec with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub struct TransitionSample {
  progress : Double
  style : TransitionStyle
  present : Bool
}

///|
pub extend TransitionSample with Debug::{to_repr}

///|
pub extend TransitionSample with Eq::{not_equal, equal}

///|
pub extend TransitionSample with ToJson::{to_json}

///|
pub fn Frame::new(time_ms~ : Double, delta_ms~ : Double) -> Frame {
  { time_ms, delta_ms, }
}

///|
pub fn Easing::sample(self : Easing, progress : Double) -> Double {
  let t = clamp_double(progress, 0.0, 1.0)
  match self {
    Linear => t
    EaseIn => t * t
    EaseOut => 1.0 - (1.0 - t) * (1.0 - t)
    EaseInOut =>
      if t < 0.5 {
        2.0 * t * t
      } else {
        1.0 - (-2.0 * t + 2.0) * (-2.0 * t + 2.0) / 2.0
      }
  }
}

///|
/// Timing curve used by timeline keyframes. It mirrors the four transition
/// easings and adds the two curves motion specs most often need next:
/// a CSS-style cubic bezier and a back-out overshoot.
///
/// `CubicBezier` takes control points `(x1, y1)` and `(x2, y2)` with x in
/// `[0, 1]`, exactly like CSS `cubic-bezier()`. `Back(overshoot)` is an
/// ease-out-back curve; `0` degrades to a smooth cubic and the conventional
/// UI overshoot is `1.70158`. Curves are sampled in `[0, 1]` and pinned at
/// both endpoints. `Back` and cubic beziers with y outside `[0, 1]` may
/// overshoot; callers animating a bounded quantity (opacity, alpha) must
/// clamp the sampled property themselves.
#derive(Eq, Debug, ToJson)
pub(all) enum EasingCurve {
  Linear
  EaseIn
  EaseOut
  EaseInOut
  CubicBezier(Point, Point)
  Back(Double)
}

///|
pub extend EasingCurve with Debug::{to_repr}

///|
pub extend EasingCurve with Eq::{not_equal, equal}

///|
pub extend EasingCurve with ToJson::{to_json}

///|
/// Adapt the four transition easings to the timeline curve type.
pub fn EasingCurve::from_easing(easing : Easing) -> EasingCurve {
  match easing {
    Linear => Linear
    EaseIn => EaseIn
    EaseOut => EaseOut
    EaseInOut => EaseInOut
  }
}

///|
pub fn Easing::to_curve(self : Easing) -> EasingCurve {
  EasingCurve::from_easing(self)
}

///|
/// Build a CSS-style cubic bezier. Control-point x coordinates are clamped to
/// `[0, 1]` when sampled, which keeps the x mapping monotonic.
pub fn EasingCurve::cubic_bezier(
  x1~ : Double = 0.42,
  y1~ : Double = 0.0,
  x2~ : Double = 0.58,
  y2~ : Double = 1.0,
) -> EasingCurve {
  CubicBezier(Point::new(x=x1, y=y1), Point::new(x=x2, y=y2))
}

///|
/// Build an ease-out-back curve. `overshoot` is clamped to `[0, 5]`.
pub fn EasingCurve::back(overshoot~ : Double = 1.70158) -> EasingCurve {
  Back(clamp_double(overshoot, 0.0, 5.0))
}

///|
pub fn EasingCurve::sample(self : EasingCurve, progress : Double) -> Double {
  let t = clamp_double(progress, 0.0, 1.0)
  match self {
    Linear => t
    EaseIn => t * t
    EaseOut => 1.0 - (1.0 - t) * (1.0 - t)
    EaseInOut =>
      if t < 0.5 {
        2.0 * t * t
      } else {
        1.0 - (-2.0 * t + 2.0) * (-2.0 * t + 2.0) / 2.0
      }
    CubicBezier(start, end) => cubic_bezier_sample(start, end, t)
    Back(overshoot) => back_out_sample(t, clamp_double(overshoot, 0.0, 5.0))
  }
}

///|
fn cubic_bezier_coordinate(
  control1 : Double,
  control2 : Double,
  u : Double,
) -> Double {
  let inverse = 1.0 - u
  3.0 * inverse * inverse * u * control1 +
  3.0 * inverse * u * u * control2 +
  u * u * u
}

///|
fn cubic_bezier_sample(start : Point, end : Point, progress : Double) -> Double {
  if progress <= 0.0 {
    return 0.0
  }
  if progress >= 1.0 {
    return 1.0
  }
  let x1 = clamp_double(start.x, 0.0, 1.0)
  let x2 = clamp_double(end.x, 0.0, 1.0)
  // Bisection is slower than Newton but cannot diverge on degenerate control
  // points where the x derivative approaches zero. 24 steps put the
  // parameter error below 1e-7, which is far below a display pixel.
  let mut low = 0.0
  let mut high = 1.0
  for _ in 0..<24 {
    let middle = (low + high) / 2.0
    if cubic_bezier_coordinate(x1, x2, middle) < progress {
      low = middle
    } else {
      high = middle
    }
  }
  let u = (low + high) / 2.0
  cubic_bezier_coordinate(start.y, end.y, u)
}

///|
fn back_out_sample(progress : Double, overshoot : Double) -> Double {
  if progress <= 0.0 {
    return 0.0
  }
  if progress >= 1.0 {
    return 1.0
  }
  let shifted = progress - 1.0
  let coefficient = overshoot + 1.0
  1.0 +
  coefficient * shifted * shifted * shifted +
  overshoot * shifted * shifted
}

///|
fn Tween::new(from~ : Double, to~ : Double, easing~ : Easing = Linear) -> Tween {
  { from, to, easing, }
}

///|
fn Tween::value(self : Tween, progress : Double) -> Double {
  self.from + (self.to - self.from) * self.easing.sample(progress)
}

///|
pub fn animated_value(
  from~ : Double,
  to~ : Double,
  progress~ : Double,
  easing~ : Easing = EaseInOut,
  reduced_motion~ : Bool = false,
) -> Double {
  Tween::new(from~, to~, easing~).value(
    if reduced_motion {
      1.0
    } else {
      progress
    },
  )
}

///|
pub fn animated_point(
  from~ : Point,
  to~ : Point,
  progress~ : Double,
  easing~ : Easing = EaseInOut,
  reduced_motion~ : Bool = false,
) -> Point {
  let sampled = easing.sample(if reduced_motion { 1.0 } else { progress })
  Point::new(
    x=from.x + (to.x - from.x) * sampled,
    y=from.y + (to.y - from.y) * sampled,
  )
}

///|
pub fn animated_color(
  from~ : Color,
  to~ : Color,
  progress~ : Double,
  easing~ : Easing = EaseInOut,
  reduced_motion~ : Bool = false,
) -> Color {
  let sampled = easing.sample(if reduced_motion { 1.0 } else { progress })
  // Interpolate in premultiplied-alpha space. Straight RGBA lerp between a
  // transparent color (e.g. `rgba(0,0,0,0)`) and an opaque light tint (e.g.
  // `surface_variant`) walks the RGB toward the tint at half alpha, producing
  // a mid-transition dark gray that flashes against the surface — "light →
  // dark → light". Premultiplying keeps the visible hue at the destination
  // throughout and only ramps coverage, so a transparent→opaque-tint fade
  // stays the tint's color the whole way. When both endpoints are opaque this
  // reduces to the same lerp as before, so opaque→opaque transitions are
  // unchanged.
  let from_pa = from.r * from.a
  let from_pg = from.g * from.a
  let from_pb = from.b * from.a
  let to_pa = to.r * to.a
  let to_pg = to.g * to.a
  let to_pb = to.b * to.a
  let pa = from_pa + (to_pa - from_pa) * sampled
  let pg = from_pg + (to_pg - from_pg) * sampled
  let pb = from_pb + (to_pb - from_pb) * sampled
  let a = from.a + (to.a - from.a) * sampled
  // Un-premultiply back to straight RGBA for the renderer. A fully transparent
  // result has no defined hue; carry the destination RGB so a later increase
  // in alpha doesn't resurrect a stray color.
  if a <= 0.0 {
    Color::rgba(r=to.r, g=to.g, b=to.b, a=0.0)
  } else {
    Color::rgba(r=pa / a, g=pg / a, b=pb / a, a~)
  }
}

///|
pub fn TransitionStyle::identity() -> TransitionStyle {
  {
    opacity: 1.0,
    offset: Point::new(x=0.0, y=0.0),
    scale: Point::new(x=1.0, y=1.0),
    foreground: None,
  }
}

///|
pub fn TransitionStyle::new(
  opacity~ : Double = 1.0,
  offset~ : Point = Point::new(x=0.0, y=0.0),
  scale~ : Point = Point::new(x=1.0, y=1.0),
  foreground~ : Color? = None,
) -> TransitionStyle {
  { opacity, offset, scale, foreground, }
}

///|
pub fn TransitionStyle::with_opacity(
  self : TransitionStyle,
  opacity : Double,
) -> TransitionStyle {
  { ..self, opacity, }
}

///|
pub fn TransitionStyle::with_offset(
  self : TransitionStyle,
  dx~ : Double = self.offset.x,
  dy~ : Double = self.offset.y,
) -> TransitionStyle {
  { ..self, offset: Point::new(x=dx, y=dy), }
}

///|
pub fn TransitionStyle::with_scale(
  self : TransitionStyle,
  sx~ : Double = self.scale.x,
  sy~ : Double = self.scale.y,
) -> TransitionStyle {
  { ..self, scale: Point::new(x=sx, y=sy), }
}

///|
pub fn TransitionStyle::with_foreground(
  self : TransitionStyle,
  color : Color,
) -> TransitionStyle {
  { ..self, foreground: Some(color), }
}

///|
pub fn TransitionStyle::interpolate(
  self : TransitionStyle,
  to : TransitionStyle,
  progress~ : Double,
  easing~ : Easing = EaseInOut,
  reduced_motion~ : Bool = false,
) -> TransitionStyle {
  {
    opacity: animated_value(
      from=self.opacity,
      to=to.opacity,
      progress~,
      easing~,
      reduced_motion~,
    ),
    offset: animated_point(
      from=self.offset,
      to=to.offset,
      progress~,
      easing~,
      reduced_motion~,
    ),
    scale: animated_point(
      from=self.scale,
      to=to.scale,
      progress~,
      easing~,
      reduced_motion~,
    ),
    foreground: option_interpolate_color(
      self.foreground,
      to.foreground,
      progress~,
      easing~,
      reduced_motion~,
    ),
  }
}

///|
/// Interpolate with an already-shaped progress (spring). Unlike
/// `interpolate`, this does not re-apply easing, and it leaves offset/scale
/// unclamped so underdamped springs can overshoot. Opacity stays in [0, 1].
fn TransitionStyle::interpolate_spring(
  self : TransitionStyle,
  to : TransitionStyle,
  progress : Double,
  reduced_motion~ : Bool,
) -> TransitionStyle {
  let p = if reduced_motion { 1.0 } else { progress }
  {
    opacity: clamp_double(
      self.opacity + (to.opacity - self.opacity) * p,
      0.0,
      1.0,
    ),
    offset: Point::new(
      x=self.offset.x + (to.offset.x - self.offset.x) * p,
      y=self.offset.y + (to.offset.y - self.offset.y) * p,
    ),
    scale: Point::new(
      x=self.scale.x + (to.scale.x - self.scale.x) * p,
      y=self.scale.y + (to.scale.y - self.scale.y) * p,
    ),
    foreground: option_interpolate_color(
      self.foreground,
      to.foreground,
      progress=p,
      easing=Linear,
      reduced_motion=false,
    ),
  }
}

///|
pub fn TransitionSpec::new(
  from~ : TransitionStyle = TransitionStyle::identity(),
  to~ : TransitionStyle = TransitionStyle::identity(),
  duration_ms~ : Double = 180.0,
  easing~ : Easing = EaseInOut,
) -> TransitionSpec {
  { from, to, duration_ms: max_double(0.0, duration_ms), easing, spring: None, }
}

///|
/// Drive the transition's progress with spring physics instead of the fixed
/// duration + easing curve. `duration_ms` / `easing` stay as the fallback for
/// progress-based callers; the spring's settle estimate governs
/// `sample_elapsed` / `presence_elapsed` timing. Spring-driven styles are not
/// re-eased, so underdamped presets can visibly overshoot.
pub fn TransitionSpec::with_spring(
  self : TransitionSpec,
  spring~ : SpringSpec,
) -> TransitionSpec {
  { ..self, spring: Some(spring), }
}

///|
pub fn TransitionSpec::fade(
  from_opacity~ : Double = 0.0,
  to_opacity~ : Double = 1.0,
  duration_ms~ : Double = 180.0,
  easing~ : Easing = EaseInOut,
) -> TransitionSpec {
  TransitionSpec::new(
    from=TransitionStyle::identity().with_opacity(from_opacity),
    to=TransitionStyle::identity().with_opacity(to_opacity),
    duration_ms~,
    easing~,
  )
}

///|
pub fn TransitionSpec::slide(
  from_offset~ : Point,
  to_offset~ : Point = Point::new(x=0.0, y=0.0),
  duration_ms~ : Double = 180.0,
  easing~ : Easing = EaseInOut,
) -> TransitionSpec {
  TransitionSpec::new(
    from=TransitionStyle::identity().with_offset(
      dx=from_offset.x,
      dy=from_offset.y,
    ),
    to=TransitionStyle::identity().with_offset(dx=to_offset.x, dy=to_offset.y),
    duration_ms~,
    easing~,
  )
}

///|
pub fn TransitionSpec::scale(
  from_scale~ : Double = 0.96,
  to_scale~ : Double = 1.0,
  duration_ms~ : Double = 180.0,
  easing~ : Easing = EaseInOut,
) -> TransitionSpec {
  TransitionSpec::new(
    from=TransitionStyle::identity().with_scale(sx=from_scale, sy=from_scale),
    to=TransitionStyle::identity().with_scale(sx=to_scale, sy=to_scale),
    duration_ms~,
    easing~,
  )
}

///|
pub fn TransitionSpec::sample(
  self : TransitionSpec,
  progress : Double,
  reduced_motion~ : Bool = false,
) -> TransitionSample {
  let resolved = transition_resolved_progress(progress, reduced_motion~)
  {
    progress: resolved,
    style: self.from.interpolate(
      self.to,
      progress=resolved,
      easing=self.easing,
      reduced_motion=false,
    ),
    present: true,
  }
}

///|
pub fn TransitionSpec::sample_elapsed(
  self : TransitionSpec,
  elapsed_ms : Double,
  reduced_motion~ : Bool = false,
) -> TransitionSample {
  match self.spring {
    Some(spring) => {
      let progress = if reduced_motion {
        1.0
      } else {
        spring_progress(spring, elapsed_ms)
      }
      {
        progress,
        style: self.from.interpolate_spring(
          self.to,
          progress,
          reduced_motion=false,
        ),
        present: true,
      }
    }
    None => {
      let progress = animation_progress(elapsed_ms, self.duration_ms)
      self.sample(progress, reduced_motion~)
    }
  }
}

///|
/// Elapsed-time counterpart of `presence`. A spring-driven exit keeps the
/// content mounted until the spring settles; underdamped springs can overshoot
/// the destination style instead of being clamped back to a fixed easing
/// curve.
pub fn TransitionSpec::presence_elapsed(
  self : TransitionSpec,
  present~ : Bool,
  elapsed_ms : Double,
  reduced_motion~ : Bool = false,
) -> TransitionSample {
  match self.spring {
    Some(spring) => {
      let progress = if reduced_motion {
        1.0
      } else {
        spring_progress(spring, elapsed_ms)
      }
      let style = if present {
        self.from.interpolate_spring(self.to, progress, reduced_motion=false)
      } else {
        self.to.interpolate_spring(self.from, progress, reduced_motion=false)
      }
      { progress, style, present: present || progress < 1.0, }
    }
    None => {
      let progress = animation_progress(elapsed_ms, self.duration_ms)
      self.presence(present~, progress~, reduced_motion~)
    }
  }
}

///|
pub fn TransitionSpec::presence(
  self : TransitionSpec,
  present~ : Bool,
  progress~ : Double,
  reduced_motion~ : Bool = false,
) -> TransitionSample {
  let resolved = transition_resolved_progress(progress, reduced_motion~)
  let style = if present {
    self.from.interpolate(
      self.to,
      progress=resolved,
      easing=self.easing,
      reduced_motion=false,
    )
  } else {
    self.to.interpolate(
      self.from,
      progress=resolved,
      easing=self.easing,
      reduced_motion=false,
    )
  }
  { progress: resolved, style, present: present || resolved < 1.0, }
}

///|
/// Replace the duration while preserving the endpoints, easing, and spring.
/// Presentation presets use this to keep one transition vocabulary while
/// giving tooltips and popovers a faster tier than dialogs.
pub fn TransitionSpec::with_duration_ms(
  self : TransitionSpec,
  duration_ms~ : Double,
) -> TransitionSpec {
  { ..self, duration_ms: max_double(0.0, duration_ms), }
}

///|
/// Sample an exit transition starting from an arbitrary in-flight enter
/// style. A surface interrupted mid-enter closes from the value currently on
/// screen instead of jumping to the fully-entered style first.
pub fn TransitionSpec::sample_exit(
  self : TransitionSpec,
  from_style~ : TransitionStyle,
  progress~ : Double,
  reduced_motion~ : Bool = false,
) -> TransitionStyle {
  from_style.interpolate(
    self.from,
    progress~,
    easing=self.easing,
    reduced_motion~,
  )
}

///|
fn option_interpolate_color(
  from : Color?,
  to : Color?,
  progress~ : Double,
  easing~ : Easing,
  reduced_motion~ : Bool,
) -> Color? {
  match (from, to) {
    (Some(start), Some(end)) =>
      Some(
        animated_color(from=start, to=end, progress~, easing~, reduced_motion~),
      )
    (None, Some(end)) => Some(end)
    (Some(start), None) => Some(start)
    (None, None) => None
  }
}

///|
fn transition_resolved_progress(
  progress : Double,
  reduced_motion~ : Bool,
) -> Double {
  if reduced_motion {
    1.0
  } else {
    clamp_double(progress, 0.0, 1.0)
  }
}

///|
fn animation_progress(elapsed_ms : Double, duration_ms : Double) -> Double {
  if duration_ms <= 0.0 {
    1.0
  } else {
    clamp_double(elapsed_ms / duration_ms, 0.0, 1.0)
  }
}

///|
/// Physical spring parameterization: `damping_ratio` (ζ; below 1 bounces,
/// 1 is critically damped, above 1 eases without overshoot) and `duration_ms`
/// as the nominal settle estimate that fixes the natural frequency. Immutable;
/// the closed-form curve and the stateful solver both read from it.
#derive(Eq, Debug, ToJson)
pub(all) struct SpringSpec {
  damping_ratio : Double
  duration_ms : Double
}

///|
pub extend SpringSpec with Debug::{to_repr}

///|
pub extend SpringSpec with Eq::{not_equal, equal}

///|
pub extend SpringSpec with ToJson::{to_json}

///|
pub fn SpringSpec::new(
  damping_ratio~ : Double = 1.0,
  duration_ms~ : Double = 220.0,
) -> SpringSpec {
  {
    damping_ratio: max_double(damping_ratio, 0.05),
    duration_ms: max_double(duration_ms, 1.0),
  }
}

///|
/// Soft settle with a light bounce; good for presence and card motion.
pub fn SpringSpec::gentle() -> SpringSpec {
  SpringSpec::new(damping_ratio=0.85, duration_ms=260.0)
}

///|
/// Critically damped and fast; no overshoot, quick settle.
pub fn SpringSpec::snappy() -> SpringSpec {
  SpringSpec::new(damping_ratio=1.0, duration_ms=200.0)
}

///|
/// Playful underdamped motion with a visible overshoot.
pub fn SpringSpec::bouncy() -> SpringSpec {
  SpringSpec::new(damping_ratio=0.6, duration_ms=320.0)
}

///|
/// Envelope settle factor: the reference spring is ~99.9% settled after
/// `6.6 / ω` seconds, which fixes ω from the requested duration.
fn spring_settle_factor() -> Double {
  6.6
}

///|
fn SpringSpec::omega(self : SpringSpec) -> Double {
  spring_settle_factor() / max_double(self.duration_ms / 1000.0, 0.01)
}

///|
/// Closed-form normalized unit-displacement spring from rest toward 1.
/// ζ ≥ 1 curves are monotone; ζ < 1 overshoots past 1 and returns. Samples
/// inside the settle threshold snap to exactly 1.0 so callers can stop
/// requesting frames at a deterministic time.
pub fn spring_progress(spec : SpringSpec, elapsed_ms : Double) -> Double {
  let t = max_double(elapsed_ms, 0.0) / 1000.0
  let omega = spec.omega()
  let zeta = spec.damping_ratio
  let value = if zeta < 1.0 {
    let damped = omega * (1.0 - zeta * zeta).sqrt()
    1.0 -
    @math.exp(-zeta * omega * t) *
    (@math.cos(damped * t) + zeta * omega / damped * @math.sin(damped * t))
  } else if zeta == 1.0 {
    1.0 - (1.0 + omega * t) * @math.exp(-omega * t)
  } else {
    let spread = (zeta * zeta - 1.0).sqrt()
    let slow_root = -omega * (zeta - spread)
    let fast_root = -omega * (zeta + spread)
    1.0 -
    (
      fast_root * @math.exp(slow_root * t) -
      slow_root * @math.exp(fast_root * t)
    ) /
    (fast_root - slow_root)
  }
  if (1.0 - value).abs() < 0.001 {
    1.0
  } else {
    value
  }
}

///|
/// Stateful, interruptible spring for app-driven motion. `velocity` carries
/// across `advance` calls, so retargeting mid-flight hands the current speed
/// to the new approach instead of restarting from rest.
#derive(Eq, Debug, ToJson)
pub(all) struct SpringState {
  priv value : Double
  priv velocity : Double
}

///|
pub extend SpringState with Debug::{to_repr}

///|
pub extend SpringState with Eq::{not_equal, equal}

///|
pub extend SpringState with ToJson::{to_json}

///|
pub fn SpringState::new(value~ : Double = 0.0) -> SpringState {
  { value, velocity: 0.0, }
}

///|
/// Construct a spring state from a value and its current velocity. Slot
/// codecs use this to restore an in-flight spring exactly; ordinary motion
/// starts from rest through `SpringState::new`.
pub fn SpringState::with_velocity(
  value~ : Double,
  velocity~ : Double,
) -> SpringState {
  { value, velocity, }
}

///|
pub fn SpringState::value(self : SpringState) -> Double {
  self.value
}

///|
pub fn SpringState::velocity(self : SpringState) -> Double {
  self.velocity
}

///|
/// Advance one paint frame toward `target` with semi-implicit Euler, fixed
/// 1/120 s sub-steps so a given delta integrates identically regardless of
/// display refresh rate.
pub fn SpringState::advance(
  self : SpringState,
  target~ : Double,
  frame~ : Frame,
  spec~ : SpringSpec,
) -> SpringState {
  let mut remaining = max_double(frame.delta_ms, 0.0) / 1000.0
  let mut value = self.value
  let mut velocity = self.velocity
  let omega = spec.omega()
  let zeta = spec.damping_ratio
  let substep = 1.0 / 120.0
  while remaining > 0.0 {
    let dt = if remaining < substep { remaining } else { substep }
    let acceleration = omega * omega * (target - value) -
      2.0 * zeta * omega * velocity
    velocity += acceleration * dt
    value += velocity * dt
    remaining -= dt
  }
  if (target - value).abs() < 0.001 && velocity.abs() < 0.01 {
    { value: target, velocity: 0.0, }
  } else {
    { value, velocity, }
  }
}

///|
pub fn SpringState::settled(self : SpringState, target~ : Double) -> Bool {
  (target - self.value).abs() < 0.001 && self.velocity.abs() < 0.01
}
