///|
priv struct AvatarImage {
  source : String
  size : Double
}

///|
impl @core.ViewNode for AvatarImage with fn identity(_self) {
  @core.ViewIdentity::new(kind="Image")
}

///|
impl @core.ViewNode for AvatarImage with fn layout(self, context) {
  @core.ViewLayoutResult::new(
    size=context.constraints.constrain(
      @core.Size::new(width=self.size, height=self.size),
    ),
  )
}

///|
impl @core.ViewNode for AvatarImage with fn paint(self, context) {
  let frame = context.frame
  @core.ViewPaintPlan::commands([
    PushRoundedClip(
      @core.RoundedRect::new(rect=frame, radius=frame.size.width / 2.0),
    ),
    DrawImage({
      source: self.source,
      frame,
      opacity: 1.0,
      fit: Contain,
      src_rect: None,
    }),
    PopRoundedClip,
  ])
}

///|
impl @core.ViewNode for AvatarImage with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}
