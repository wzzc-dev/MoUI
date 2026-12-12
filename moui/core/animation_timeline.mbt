///|
/// One normalized keyframe on a property track.
///
/// `offset` is clamped into `[0, 1]` at construction. Tracks sort keyframes by
/// offset, so authors may pass them in any order. The segment that ends at a
/// keyframe uses that keyframe's easing; the first keyframe's easing is
/// therefore unused. Values at or outside the first/last offset hold the
/// endpoint value instead of extrapolating.
#derive(Eq, Debug, ToJson)
pub(all) struct Keyframe[T] {
  offset : Double
  value : T
  easing : EasingCurve
}

///|
pub fn[T] Keyframe::new(
  offset~ : Double,
  value~ : T,
  easing~ : EasingCurve = Linear,
) -> Keyframe[T] {
  { offset: normalize_keyframe_offset(offset), value, easing, }
}

///|
fn normalize_keyframe_offset(offset : Double) -> Double {
  // A NaN offset has no meaningful order and would poison every comparison.
  if offset != offset {
    0.0
  } else {
    clamp_double(offset, 0.0, 1.0)
  }
}

///|
fn[T] normalize_keyframes(keyframes : Array[Keyframe[T]]) -> Array[Keyframe[T]] {
  // Insertion sort keeps equal-offset keyframes in author order. The later
  // entry then wins during the duplicate-offset fold below; keyframe counts
  // are small enough that the stable O(n²) sort is not worth avoiding.
  let sorted : Array[Keyframe[T]] = []
  for frame in keyframes {
    let mut index = sorted.length()
    while index > 0 && sorted[index - 1].offset > frame.offset {
      index = index - 1
    }
    sorted.insert(index, frame)
  }
  let normalized : Array[Keyframe[T]] = []
  for frame in sorted {
    if normalized.length() > 0 &&
      normalized[normalized.length() - 1].offset == frame.offset {
      normalized[normalized.length() - 1] = frame
    } else {
      normalized.push(frame)
    }
  }
  normalized
}

///|
fn[T] keyframe_segment(
  keyframes : Array[Keyframe[T]],
  progress : Double,
) -> (Keyframe[T], Keyframe[T], Double)? {
  if keyframes.length() == 0 {
    return None
  }
  let t = clamp_double(progress, 0.0, 1.0)
  if t <= keyframes[0].offset {
    let first = keyframes[0]
    return Some((first, first, 0.0))
  }
  let mut index = 1
  while index < keyframes.length() {
    let to = keyframes[index]
    if t <= to.offset {
      let from = keyframes[index - 1]
      let span = to.offset - from.offset
      let segment_progress = if span <= 0.0 {
        1.0
      } else {
        clamp_double((t - from.offset) / span, 0.0, 1.0)
      }
      return Some((from, to, segment_progress))
    }
    index = index + 1
  }
  let last = keyframes[keyframes.length() - 1]
  Some((last, last, 0.0))
}

///|
/// A scalar property track (opacity, size, radius, rotation, ...).
#derive(Eq, Debug, ToJson)
pub(all) struct ScalarTrack {
  key : String
  keyframes : Array[Keyframe[Double]]
}

///|
pub fn ScalarTrack::new(
  key~ : String,
  keyframes~ : Array[Keyframe[Double]],
) -> ScalarTrack {
  { key, keyframes: normalize_keyframes(keyframes), }
}

///|
pub fn ScalarTrack::sample(
  self : ScalarTrack,
  progress : Double,
  reduced_motion~ : Bool = false,
) -> Double? {
  let t = if reduced_motion { 1.0 } else { progress }
  match keyframe_segment(self.keyframes, t) {
    Some((from, to, segment_progress)) => {
      let shaped = to.easing.sample(segment_progress)
      Some(
        animated_value(
          from=from.value,
          to=to.value,
          progress=shaped,
          easing=Linear,
        ),
      )
    }
    None => None
  }
}

///|
/// A point property track (offset, translation, anchor, ...).
#derive(Eq, Debug, ToJson)
pub(all) struct PointTrack {
  key : String
  keyframes : Array[Keyframe[Point]]
}

///|
pub fn PointTrack::new(
  key~ : String,
  keyframes~ : Array[Keyframe[Point]],
) -> PointTrack {
  { key, keyframes: normalize_keyframes(keyframes), }
}

///|
pub fn PointTrack::sample(
  self : PointTrack,
  progress : Double,
  reduced_motion~ : Bool = false,
) -> Point? {
  let t = if reduced_motion { 1.0 } else { progress }
  match keyframe_segment(self.keyframes, t) {
    Some((from, to, segment_progress)) => {
      let shaped = to.easing.sample(segment_progress)
      Some(
        animated_point(
          from=from.value,
          to=to.value,
          progress=shaped,
          easing=Linear,
        ),
      )
    }
    None => None
  }
}

///|
/// A color property track (background, foreground, border, ...).
#derive(Eq, Debug, ToJson)
pub(all) struct ColorTrack {
  key : String
  keyframes : Array[Keyframe[Color]]
}

///|
pub fn ColorTrack::new(
  key~ : String,
  keyframes~ : Array[Keyframe[Color]],
) -> ColorTrack {
  { key, keyframes: normalize_keyframes(keyframes), }
}

///|
pub fn ColorTrack::sample(
  self : ColorTrack,
  progress : Double,
  reduced_motion~ : Bool = false,
) -> Color? {
  let t = if reduced_motion { 1.0 } else { progress }
  match keyframe_segment(self.keyframes, t) {
    Some((from, to, segment_progress)) => {
      let shaped = to.easing.sample(segment_progress)
      Some(
        animated_color(
          from=from.value,
          to=to.value,
          progress=shaped,
          easing=Linear,
        ),
      )
    }
    None => None
  }
}

///|
/// A typed sample value. The three variants reuse the existing
/// `animated_value` / `animated_point` / `animated_color` interpolation
/// semantics; no parallel value type is introduced.
#derive(Eq, Debug, ToJson)
pub(all) enum TrackValue {
  Scalar(Double)
  Point(Point)
  Color(Color)
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct TrackSample {
  key : String
  value : TrackValue
}

///|
/// A timeline track is one typed scalar/point/color channel. Composition
/// merges samples by `key`, with later-starting tracks overriding earlier ones.
#derive(Eq, Debug, ToJson)
pub(all) enum Track {
  Scalar(ScalarTrack)
  Point(PointTrack)
  Color(ColorTrack)
}

///|
pub fn Track::scalar(track~ : ScalarTrack) -> Track {
  Scalar(track)
}

///|
pub fn Track::point(track~ : PointTrack) -> Track {
  Point(track)
}

///|
pub fn Track::color(track~ : ColorTrack) -> Track {
  Color(track)
}

///|
pub fn Track::key(self : Track) -> String {
  match self {
    Scalar(track) => track.key
    Point(track) => track.key
    Color(track) => track.key
  }
}

///|
pub fn Track::sample(
  self : Track,
  progress : Double,
  reduced_motion~ : Bool = false,
) -> TrackSample? {
  match self {
    Scalar(track) =>
      match track.sample(progress, reduced_motion~) {
        Some(value) =>
          Some(TrackSample::{ key: track.key, value: Scalar(value), })
        None => None
      }
    Point(track) =>
      match track.sample(progress, reduced_motion~) {
        Some(value) =>
          Some(TrackSample::{ key: track.key, value: Point(value), })
        None => None
      }
    Color(track) =>
      match track.sample(progress, reduced_motion~) {
        Some(value) =>
          Some(TrackSample::{ key: track.key, value: Color(value), })
        None => None
      }
  }
}

///|
/// A sampled timeline frame. `tracks` carry the latest value per key after
/// composition merging.
#derive(Eq, Debug, ToJson)
pub(all) struct TimelineSample {
  progress : Double
  tracks : Array[TrackSample]
}

///|
pub fn TimelineSample::scalar(self : TimelineSample, key : String) -> Double? {
  for track in self.tracks {
    if track.key == key {
      match track.value {
        Scalar(value) => return Some(value)
        _ => return None
      }
    }
  }
  None
}

///|
pub fn TimelineSample::point(self : TimelineSample, key : String) -> Point? {
  for track in self.tracks {
    if track.key == key {
      match track.value {
        Point(value) => return Some(value)
        _ => return None
      }
    }
  }
  None
}

///|
pub fn TimelineSample::color(self : TimelineSample, key : String) -> Color? {
  for track in self.tracks {
    if track.key == key {
      match track.value {
        Color(value) => return Some(value)
        _ => return None
      }
    }
  }
  None
}

///|
fn empty_timeline_sample(progress : Double) -> TimelineSample {
  { progress, tracks: [], }
}

///|
fn merge_track_sample(
  target : Array[TrackSample],
  sample : TrackSample,
) -> Unit {
  let mut index = 0
  while index < target.length() {
    if target[index].key == sample.key {
      target[index] = sample
      return
    }
    index = index + 1
  }
  target.push(sample)
}

///|
fn merge_timeline_samples(
  target : Array[TrackSample],
  source : TimelineSample,
) -> Unit {
  for sample in source.tracks {
    merge_track_sample(target, sample)
  }
}

///|
/// One keyframe clip: a fixed duration plus any number of property tracks.
/// Track offsets are normalized against the clip duration.
#derive(Eq, Debug, ToJson)
pub(all) struct TimelineClip {
  duration_ms : Double
  tracks : Array[Track]
}

///|
pub fn TimelineClip::new(
  duration_ms~ : Double,
  tracks~ : Array[Track],
) -> TimelineClip {
  { duration_ms: max_double(duration_ms, 0.0), tracks, }
}

///|
pub fn TimelineClip::sample(
  self : TimelineClip,
  progress : Double,
  reduced_motion~ : Bool = false,
) -> TimelineSample {
  let resolved = if reduced_motion || self.duration_ms <= 0.0 {
    1.0
  } else {
    clamp_double(progress, 0.0, 1.0)
  }
  let tracks : Array[TrackSample] = []
  for track in self.tracks {
    match track.sample(resolved, reduced_motion=false) {
      Some(sample) => merge_track_sample(tracks, sample)
      None => ()
    }
  }
  { progress: resolved, tracks, }
}

///|
/// A timeline is either one keyframe clip or a composition of timelines.
///
/// Durations are derived from the children, never stored twice:
/// - `Sequence` runs children back-to-back; total = sum of durations.
/// - `Parallel` runs children together; total = max duration.
/// - `Stagger` starts child `i` at `i * stagger_ms`; total = max end time.
///
/// A non-positive total duration is immediately complete: sampling at any
/// progress paints the final child values. Negative child durations clamp to
/// zero at clip construction.
#derive(Eq, Debug, ToJson)
pub(all) enum Timeline {
  Clip(TimelineClip)
  Sequence(Array[Timeline])
  Parallel(Array[Timeline])
  Stagger(Array[Timeline], Double)
}

///|
pub fn Timeline::clip(
  duration_ms~ : Double,
  tracks~ : Array[Track],
) -> Timeline {
  Clip(TimelineClip::new(duration_ms~, tracks~))
}

///|
pub fn Timeline::sequence(timelines~ : Array[Timeline]) -> Timeline {
  Sequence(timelines)
}

///|
pub fn Timeline::parallel(timelines~ : Array[Timeline]) -> Timeline {
  Parallel(timelines)
}

///|
pub fn Timeline::stagger(
  timelines~ : Array[Timeline],
  stagger_ms~ : Double = 0.0,
) -> Timeline {
  Stagger(timelines, max_double(stagger_ms, 0.0))
}

///|
pub fn Timeline::duration_ms(self : Timeline) -> Double {
  match self {
    Clip(clip) => clip.duration_ms
    Sequence(children) => {
      let mut total = 0.0
      for child in children {
        total = total + child.duration_ms()
      }
      total
    }
    Parallel(children) => {
      let mut total = 0.0
      for child in children {
        total = max_double(total, child.duration_ms())
      }
      total
    }
    Stagger(children, stagger_ms) => {
      let mut total = 0.0
      for index, child in children {
        let start = index.to_double() * stagger_ms
        total = max_double(total, start + child.duration_ms())
      }
      total
    }
  }
}

///|
pub fn Timeline::progress_at(self : Timeline, elapsed_ms : Double) -> Double {
  timeline_progress(elapsed_ms, self.duration_ms())
}

///|
pub fn Timeline::sample(
  self : Timeline,
  progress : Double,
  reduced_motion~ : Bool = false,
) -> TimelineSample {
  let resolved = if reduced_motion {
    1.0
  } else {
    clamp_double(progress, 0.0, 1.0)
  }
  match self {
    Clip(clip) => clip.sample(resolved, reduced_motion=false)
    Sequence(children) =>
      sample_sequence(children, resolved, reduced_motion=false)
    Parallel(children) =>
      sample_parallel(children, resolved, reduced_motion=false)
    Stagger(children, stagger_ms) =>
      sample_stagger(children, stagger_ms, resolved, reduced_motion=false)
  }
}

///|
pub fn Timeline::sample_elapsed(
  self : Timeline,
  elapsed_ms : Double,
  reduced_motion~ : Bool = false,
) -> TimelineSample {
  self.sample(self.progress_at(elapsed_ms), reduced_motion~)
}

///|
fn timeline_progress(elapsed_ms : Double, duration_ms : Double) -> Double {
  if duration_ms <= 0.0 {
    1.0
  } else {
    clamp_double(elapsed_ms / duration_ms, 0.0, 1.0)
  }
}

///|
fn sample_sequence(
  children : Array[Timeline],
  progress : Double,
  reduced_motion~ : Bool,
) -> TimelineSample {
  let sample = empty_timeline_sample(progress)
  if children.length() == 0 {
    return sample
  }
  if progress >= 1.0 {
    for child in children {
      merge_timeline_samples(sample.tracks, child.sample(1.0, reduced_motion~))
    }
    return sample
  }
  let total = sequence_duration(children)
  if total <= 0.0 {
    for child in children {
      merge_timeline_samples(sample.tracks, child.sample(1.0, reduced_motion~))
    }
    return sample
  }
  let elapsed = progress * total
  let mut start = 0.0
  let mut active = children.length() - 1
  let mut active_local = 1.0
  let mut found = false
  for index, child in children {
    let duration = child.duration_ms()
    let end = start + duration
    if elapsed < end {
      active = index
      active_local = clamp_double((elapsed - start) / duration, 0.0, 1.0)
      found = true
      break
    }
    start = end
  }
  if !found {
    active_local = 1.0
  }
  for index, child in children {
    if index < active {
      merge_timeline_samples(sample.tracks, child.sample(1.0, reduced_motion~))
    } else if index == active {
      merge_timeline_samples(
        sample.tracks,
        child.sample(active_local, reduced_motion~),
      )
      break
    }
  }
  sample
}

///|
fn sequence_duration(children : Array[Timeline]) -> Double {
  let mut total = 0.0
  for child in children {
    total = total + child.duration_ms()
  }
  total
}

///|
fn sample_parallel(
  children : Array[Timeline],
  progress : Double,
  reduced_motion~ : Bool,
) -> TimelineSample {
  let sample = empty_timeline_sample(progress)
  let total = parallel_duration(children)
  if total <= 0.0 || progress >= 1.0 {
    for child in children {
      merge_timeline_samples(sample.tracks, child.sample(1.0, reduced_motion~))
    }
    return sample
  }
  let elapsed = progress * total
  for child in children {
    let duration = child.duration_ms()
    let segment_progress = if duration <= 0.0 {
      1.0
    } else {
      clamp_double(elapsed / duration, 0.0, 1.0)
    }
    merge_timeline_samples(
      sample.tracks,
      child.sample(segment_progress, reduced_motion~),
    )
  }
  sample
}

///|
fn parallel_duration(children : Array[Timeline]) -> Double {
  let mut total = 0.0
  for child in children {
    total = max_double(total, child.duration_ms())
  }
  total
}

///|
fn sample_stagger(
  children : Array[Timeline],
  stagger_ms : Double,
  progress : Double,
  reduced_motion~ : Bool,
) -> TimelineSample {
  let sample = empty_timeline_sample(progress)
  if children.length() == 0 {
    return sample
  }
  let total = stagger_duration(children, stagger_ms)
  if total <= 0.0 || progress >= 1.0 {
    for child in children {
      merge_timeline_samples(sample.tracks, child.sample(1.0, reduced_motion~))
    }
    return sample
  }
  let elapsed = progress * total
  for index, child in children {
    let start = index.to_double() * stagger_ms
    if elapsed < start {
      continue
    }
    let duration = child.duration_ms()
    let segment_progress = if duration <= 0.0 {
      1.0
    } else {
      clamp_double((elapsed - start) / duration, 0.0, 1.0)
    }
    merge_timeline_samples(
      sample.tracks,
      child.sample(segment_progress, reduced_motion~),
    )
  }
  sample
}

///|
fn stagger_duration(children : Array[Timeline], stagger_ms : Double) -> Double {
  let mut total = 0.0
  for index, child in children {
    let start = index.to_double() * stagger_ms
    total = max_double(total, start + child.duration_ms())
  }
  total
}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum TimelineStatus {
  Idle
  Playing
  Paused
  Completed
  Cancelled
}

///|
/// Stateful playback over an immutable timeline. The player is caller-owned
/// (store it in app state), so animation state never becomes a global mutable
/// singleton.
///
/// - `advance` only moves time while `Playing`; pause, cancel, and completion
///   make it a no-op.
/// - `cancel` freezes the current sample and releases frame ownership.
/// - `seek` moves the sample without starting playback; seeking to the end
///   marks the player complete, and any other position leaves it `Paused`.
#derive(Eq, Debug, ToJson)
pub(all) struct TimelinePlayer {
  priv timeline : Timeline
  priv mut elapsed_ms : Double
  priv mut status : TimelineStatus
}

///|
pub fn TimelinePlayer::new(timeline~ : Timeline) -> TimelinePlayer {
  { timeline, elapsed_ms: 0.0, status: Idle, }
}

///|
pub fn TimelinePlayer::play(self : TimelinePlayer) -> Unit {
  match self.status {
    Playing => ()
    Paused => self.status = Playing
    Idle => self.start()
    Completed | Cancelled => {
      self.elapsed_ms = 0.0
      self.start()
    }
  }
}

///|
fn TimelinePlayer::start(self : TimelinePlayer) -> Unit {
  if self.timeline.duration_ms() <= 0.0 {
    self.elapsed_ms = 0.0
    self.status = Completed
  } else {
    self.status = Playing
  }
}

///|
pub fn TimelinePlayer::pause(self : TimelinePlayer) -> Unit {
  if self.status == Playing {
    self.status = Paused
  }
}

///|
pub fn TimelinePlayer::resume(self : TimelinePlayer) -> Unit {
  if self.status == Paused {
    if self.timeline.duration_ms() <= 0.0 {
      self.status = Completed
    } else {
      self.status = Playing
    }
  }
}

///|
pub fn TimelinePlayer::cancel(self : TimelinePlayer) -> Unit {
  match self.status {
    Playing | Paused => self.status = Cancelled
    _ => ()
  }
}

///|
pub fn TimelinePlayer::seek(self : TimelinePlayer, progress~ : Double) -> Unit {
  let resolved = clamp_double(progress, 0.0, 1.0)
  self.elapsed_ms = self.timeline.duration_ms() * resolved
  if resolved >= 1.0 {
    self.status = Completed
  } else {
    self.status = Paused
  }
}

///|
pub fn TimelinePlayer::advance(self : TimelinePlayer, frame~ : Frame) -> Unit {
  if self.status != Playing {
    return
  }
  let duration = self.timeline.duration_ms()
  self.elapsed_ms = self.elapsed_ms + max_double(frame.delta_ms, 0.0)
  if duration <= 0.0 || self.elapsed_ms >= duration {
    self.elapsed_ms = duration
    self.status = Completed
  }
}

///|
pub fn TimelinePlayer::status(self : TimelinePlayer) -> TimelineStatus {
  self.status
}

///|
pub fn TimelinePlayer::is_active(self : TimelinePlayer) -> Bool {
  self.status == Playing
}

///|
pub fn TimelinePlayer::elapsed_ms(self : TimelinePlayer) -> Double {
  self.elapsed_ms
}

///|
pub fn TimelinePlayer::progress(self : TimelinePlayer) -> Double {
  timeline_progress(self.elapsed_ms, self.timeline.duration_ms())
}

///|
pub fn TimelinePlayer::sample(
  self : TimelinePlayer,
  reduced_motion~ : Bool = false,
) -> TimelineSample {
  self.timeline.sample(self.progress(), reduced_motion~)
}
