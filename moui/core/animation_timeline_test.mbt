///|
fn timeline_approx_eq(left : Double, right : Double) -> Bool {
  (left - right).abs() < 0.0001
}

///|
fn timeline_scalar_clip(
  key~ : String,
  from~ : Double,
  to~ : Double,
  duration_ms~ : Double,
) -> @core.Timeline {
  @core.Timeline::clip(duration_ms~, tracks=[
    @core.Track::scalar(
      track=@core.ScalarTrack::new(key~, keyframes=[
        @core.Keyframe::new(offset=0.0, value=from),
        @core.Keyframe::new(offset=1.0, value=to),
      ]),
    ),
  ])
}

///|
fn timeline_scalar(sample : @core.TimelineSample, key : String) -> Double {
  match sample.scalar(key) {
    Some(value) => value
    None => abort("missing scalar track \{key}")
  }
}

///|
test "keyframes interpolate, sort, hold endpoints, and clamp offsets" {
  let track = @core.ScalarTrack::new(key="opacity", keyframes=[
    @core.Keyframe::new(offset=1.0, value=10.0),
    @core.Keyframe::new(offset=0.25, value=2.0),
    @core.Keyframe::new(offset=0.0, value=0.0),
  ])
  assert_true(timeline_approx_eq(track.sample(-2.0).unwrap(), 0.0))
  assert_true(timeline_approx_eq(track.sample(0.0).unwrap(), 0.0))
  assert_true(timeline_approx_eq(track.sample(0.125).unwrap(), 1.0))
  assert_true(timeline_approx_eq(track.sample(0.25).unwrap(), 2.0))
  // Between 0.25 and 1.0 the segment eases from 2 to 10.
  assert_true(timeline_approx_eq(track.sample(0.625).unwrap(), 6.0))
  assert_true(timeline_approx_eq(track.sample(1.0).unwrap(), 10.0))
  assert_true(timeline_approx_eq(track.sample(3.0).unwrap(), 10.0))

  let duplicates = @core.ScalarTrack::new(key="x", keyframes=[
    @core.Keyframe::new(offset=0.5, value=6.0),
    @core.Keyframe::new(offset=0.5, value=4.0),
    @core.Keyframe::new(offset=0.0, value=0.0),
    @core.Keyframe::new(offset=1.0, value=10.0),
  ])
  // Duplicate offsets keep the later author value; unsorted input is fine.
  assert_true(timeline_approx_eq(duplicates.sample(0.5).unwrap(), 4.0))
  assert_true(timeline_approx_eq(duplicates.sample(0.25).unwrap(), 2.0))

  let clamped = @core.ScalarTrack::new(key="x", keyframes=[
    @core.Keyframe::new(offset=-1.0, value=2.0),
    @core.Keyframe::new(offset=2.0, value=8.0),
  ])
  assert_true(timeline_approx_eq(clamped.sample(0.0).unwrap(), 2.0))
  assert_true(timeline_approx_eq(clamped.sample(1.0).unwrap(), 8.0))
  assert_true(clamped.keyframes[0].offset == 0.0)
  assert_true(clamped.keyframes[1].offset == 1.0)

  let nan = 0.0 / 0.0
  let nan_track = @core.ScalarTrack::new(key="x", keyframes=[
    @core.Keyframe::new(offset=nan, value=7.0),
  ])
  assert_true(nan_track.keyframes[0].offset == 0.0)
  assert_true(timeline_approx_eq(nan_track.sample(0.5).unwrap(), 7.0))
}

///|
test "point and color tracks reuse existing property interpolation" {
  let point_track = @core.PointTrack::new(key="offset", keyframes=[
    @core.Keyframe::new(offset=0.0, value=@core.Point::new(x=0.0, y=0.0)),
    @core.Keyframe::new(offset=1.0, value=@core.Point::new(x=10.0, y=20.0)),
  ])
  let mid_point = point_track.sample(0.5).unwrap()
  assert_true(timeline_approx_eq(mid_point.x, 5.0))
  assert_true(timeline_approx_eq(mid_point.y, 10.0))

  let color_track = @core.ColorTrack::new(key="background", keyframes=[
    @core.Keyframe::new(
      offset=0.0,
      value=@core.Color::rgba(r=0.0, g=0.0, b=0.0, a=0.0),
    ),
    @core.Keyframe::new(
      offset=1.0,
      value=@core.Color::rgba(r=1.0, g=1.0, b=1.0, a=1.0),
    ),
  ])
  let mid_color = color_track.sample(0.5).unwrap()
  assert_true(timeline_approx_eq(mid_color.a, 0.5))
  // Premultiplied interpolation keeps the visible hue at the opaque endpoint.
  assert_true(mid_color.r > 0.999)
  assert_true(mid_color.g > 0.999)
  assert_true(mid_color.b > 0.999)

  let scalar_track = @core.ScalarTrack::new(key="opacity", keyframes=[
    @core.Keyframe::new(offset=0.0, value=0.0),
    @core.Keyframe::new(offset=1.0, value=1.0),
  ])
  let scalar_sample = @core.Track::scalar(track=scalar_track)
    .sample(0.5)
    .unwrap()
  assert_true(scalar_sample.key == "opacity")
  match scalar_sample.value {
    @core.Scalar(value) => assert_true(timeline_approx_eq(value, 0.5))
    _ => fail("expected a scalar track sample")
  }
}

///|
test "cubic bezier and back easings pin endpoints and overshoot" {
  let cubic = @core.EasingCurve::cubic_bezier()
  assert_true(cubic.sample(-1.0) == 0.0)
  assert_true(cubic.sample(0.0) == 0.0)
  assert_true(timeline_approx_eq(cubic.sample(0.5), 0.5))
  assert_true(cubic.sample(1.0) == 1.0)
  assert_true(cubic.sample(2.0) == 1.0)

  let identity = @core.EasingCurve::cubic_bezier(x1=0.0, y1=0.0, x2=1.0, y2=1.0)
  for step in 0..<21 {
    let t = step.to_double() / 20.0
    assert_true(timeline_approx_eq(identity.sample(t), t))
  }

  let back = @core.EasingCurve::back()
  assert_true(back.sample(0.0) == 0.0)
  assert_true(back.sample(1.0) == 1.0)
  assert_true(back.sample(0.8) > 1.0)
  assert_true(
    timeline_approx_eq(
      back.sample(0.5),
      1.0 + 2.70158 * -0.125 + 1.70158 * 0.25,
    ),
  )

  assert_true(
    @core.EasingCurve::from_easing(@core.EaseInOut) == @core.EaseInOut,
  )
  assert_true(@core.Easing::to_curve(@core.EaseOut) == @core.EaseOut)
}

///|
test "sequence runs back-to-back and reports the summed duration" {
  let timeline = @core.Timeline::sequence(timelines=[
    timeline_scalar_clip(key="x", from=0.0, to=10.0, duration_ms=100.0),
    timeline_scalar_clip(key="x", from=10.0, to=30.0, duration_ms=200.0),
  ])
  assert_true(timeline.duration_ms() == 300.0)
  assert_true(
    timeline_approx_eq(timeline_scalar(timeline.sample_elapsed(0.0), "x"), 0.0),
  )
  assert_true(
    timeline_approx_eq(timeline_scalar(timeline.sample_elapsed(50.0), "x"), 5.0),
  )
  assert_true(
    timeline_approx_eq(
      timeline_scalar(timeline.sample_elapsed(100.0), "x"),
      10.0,
    ),
  )
  assert_true(
    timeline_approx_eq(
      timeline_scalar(timeline.sample_elapsed(150.0), "x"),
      15.0,
    ),
  )
  assert_true(
    timeline_approx_eq(
      timeline_scalar(timeline.sample_elapsed(250.0), "x"),
      25.0,
    ),
  )
  assert_true(
    timeline_approx_eq(
      timeline_scalar(timeline.sample_elapsed(300.0), "x"),
      30.0,
    ),
  )
  assert_true(
    timeline_approx_eq(
      timeline_scalar(timeline.sample_elapsed(900.0), "x"),
      30.0,
    ),
  )
}

///|
test "parallel samples children together and uses the longest duration" {
  let timeline = @core.Timeline::parallel(timelines=[
    timeline_scalar_clip(key="a", from=0.0, to=10.0, duration_ms=100.0),
    timeline_scalar_clip(key="b", from=0.0, to=20.0, duration_ms=200.0),
  ])
  assert_true(timeline.duration_ms() == 200.0)
  let early = timeline.sample_elapsed(50.0)
  assert_true(timeline_approx_eq(timeline_scalar(early, "a"), 5.0))
  assert_true(timeline_approx_eq(timeline_scalar(early, "b"), 5.0))
  let middle = timeline.sample_elapsed(100.0)
  assert_true(timeline_approx_eq(timeline_scalar(middle, "a"), 10.0))
  assert_true(timeline_approx_eq(timeline_scalar(middle, "b"), 10.0))
  let end = timeline.sample_elapsed(200.0)
  assert_true(timeline_approx_eq(timeline_scalar(end, "a"), 10.0))
  assert_true(timeline_approx_eq(timeline_scalar(end, "b"), 20.0))
}

///|
test "stagger starts children in order and waits for the last one" {
  let timeline = @core.Timeline::stagger(
    timelines=[
      timeline_scalar_clip(key="a", from=0.0, to=10.0, duration_ms=100.0),
      timeline_scalar_clip(key="b", from=0.0, to=20.0, duration_ms=100.0),
    ],
    stagger_ms=50.0,
  )
  assert_true(timeline.duration_ms() == 150.0)
  let first = timeline.sample_elapsed(25.0)
  assert_true(timeline_approx_eq(timeline_scalar(first, "a"), 2.5))
  assert_true(first.scalar("b") is None)
  let second_starts = timeline.sample_elapsed(50.0)
  assert_true(timeline_approx_eq(timeline_scalar(second_starts, "a"), 5.0))
  assert_true(timeline_approx_eq(timeline_scalar(second_starts, "b"), 0.0))
  let middle = timeline.sample_elapsed(100.0)
  assert_true(timeline_approx_eq(timeline_scalar(middle, "a"), 10.0))
  assert_true(timeline_approx_eq(timeline_scalar(middle, "b"), 10.0))
  let last = timeline.sample_elapsed(150.0)
  assert_true(timeline_approx_eq(timeline_scalar(last, "a"), 10.0))
  assert_true(timeline_approx_eq(timeline_scalar(last, "b"), 20.0))
}

///|
test "zero and negative durations are immediately complete" {
  let zero = @core.TimelineClip::new(duration_ms=0.0, tracks=[
    @core.Track::scalar(
      track=@core.ScalarTrack::new(key="x", keyframes=[
        @core.Keyframe::new(offset=0.0, value=0.0),
        @core.Keyframe::new(offset=1.0, value=10.0),
      ]),
    ),
  ])
  assert_true(zero.duration_ms == 0.0)
  assert_true(timeline_approx_eq(zero.sample(0.0).scalar("x").unwrap(), 10.0))
  assert_true(timeline_approx_eq(zero.sample(1.0).scalar("x").unwrap(), 10.0))

  let negative = @core.TimelineClip::new(duration_ms=-50.0, tracks=[])
  assert_true(negative.duration_ms == 0.0)
  let zero_sequence = @core.Timeline::sequence(timelines=[
    @core.Timeline::clip(duration_ms=0.0, tracks=[]),
    @core.Timeline::clip(duration_ms=-20.0, tracks=[]),
  ])
  assert_true(zero_sequence.duration_ms() == 0.0)
  assert_true(zero_sequence.progress_at(12.0) == 1.0)
  assert_true(zero_sequence.sample_elapsed(12.0).progress == 1.0)

  let player = @core.TimelinePlayer::new(
    timeline=@core.Timeline::clip(duration_ms=0.0, tracks=[]),
  )
  player.play()
  assert_true(player.status() == @core.Completed)
  assert_true(player.progress() == 1.0)
}

///|
test "timeline playback pause, resume, cancel, and seek are deterministic" {
  let timeline = @core.Timeline::sequence(timelines=[
    timeline_scalar_clip(key="x", from=0.0, to=10.0, duration_ms=100.0),
    timeline_scalar_clip(key="x", from=10.0, to=30.0, duration_ms=200.0),
  ])
  let player = @core.TimelinePlayer::new(timeline~)
  assert_true(player.status() == @core.Idle)
  player.advance(frame=@core.Frame::new(time_ms=0.0, delta_ms=40.0))
  assert_true(player.elapsed_ms() == 0.0)

  player.play()
  assert_true(player.status() == @core.Playing)
  player.advance(frame=@core.Frame::new(time_ms=40.0, delta_ms=50.0))
  assert_true(timeline_approx_eq(player.elapsed_ms(), 50.0))
  player.pause()
  assert_true(player.status() == @core.Paused)
  player.advance(frame=@core.Frame::new(time_ms=90.0, delta_ms=100.0))
  assert_true(timeline_approx_eq(player.elapsed_ms(), 50.0))
  assert_true(timeline_approx_eq(timeline_scalar(player.sample(), "x"), 5.0))

  player.resume()
  assert_true(player.status() == @core.Playing)
  player.advance(frame=@core.Frame::new(time_ms=140.0, delta_ms=50.0))
  assert_true(timeline_approx_eq(player.elapsed_ms(), 100.0))
  assert_true(timeline_approx_eq(timeline_scalar(player.sample(), "x"), 10.0))

  player.seek(progress=0.75)
  assert_true(player.status() == @core.Paused)
  assert_true(timeline_approx_eq(player.elapsed_ms(), 225.0))
  assert_true(timeline_approx_eq(timeline_scalar(player.sample(), "x"), 22.5))
  player.advance(frame=@core.Frame::new(time_ms=190.0, delta_ms=50.0))
  assert_true(timeline_approx_eq(player.elapsed_ms(), 225.0))

  player.seek(progress=1.0)
  assert_true(player.status() == @core.Completed)
  assert_true(timeline_approx_eq(timeline_scalar(player.sample(), "x"), 30.0))
  player.pause()
  assert_true(player.status() == @core.Completed)

  player.play()
  assert_true(player.status() == @core.Playing)
  assert_true(player.elapsed_ms() == 0.0)
  player.advance(frame=@core.Frame::new(time_ms=240.0, delta_ms=100.0))
  player.cancel()
  assert_true(player.status() == @core.Cancelled)
  assert_true(timeline_approx_eq(player.elapsed_ms(), 100.0))
  let frozen = timeline_scalar(player.sample(), "x")
  player.advance(frame=@core.Frame::new(time_ms=340.0, delta_ms=100.0))
  assert_true(timeline_approx_eq(player.elapsed_ms(), 100.0))
  assert_true(timeline_approx_eq(timeline_scalar(player.sample(), "x"), frozen))
  player.resume()
  assert_true(player.status() == @core.Cancelled)
  player.play()
  assert_true(player.status() == @core.Playing)
  assert_true(player.elapsed_ms() == 0.0)
}

///|
test "reduced motion samples keyframe and timeline endpoints" {
  let timeline = timeline_scalar_clip(
    key="x",
    from=0.0,
    to=10.0,
    duration_ms=100.0,
  )
  assert_true(
    timeline_approx_eq(
      timeline_scalar(timeline.sample(0.0, reduced_motion=true), "x"),
      10.0,
    ),
  )

  let track = @core.ScalarTrack::new(key="x", keyframes=[
    @core.Keyframe::new(offset=0.0, value=0.0),
    @core.Keyframe::new(offset=1.0, value=10.0),
  ])
  assert_true(
    timeline_approx_eq(track.sample(0.0, reduced_motion=true).unwrap(), 10.0),
  )
}
