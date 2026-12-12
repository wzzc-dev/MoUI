///|
/// Result of advancing caller-owned timelines for one `FrameTick`.
///
/// - `Idle`: nothing advanced and no timeline needs future frames.
/// - `Active`: at least one timeline still needs frames; the runtime keeps
///   the redraw latch and schedules the next frame.
/// - `Completed`: work advanced this tick and the terminal sample must be
///   painted, but no timeline needs another frame. The runtime paints once
///   and releases the scheduler without a follow-up request.
#derive(Eq, Debug, ToJson)
pub(all) enum TimelineTick {
  Idle
  Active
  Completed
}

///|
pub extend TimelineTick with Debug::{to_repr}

///|
pub extend TimelineTick with Eq::{not_equal, equal}

///|
pub extend TimelineTick with ToJson::{to_json}
