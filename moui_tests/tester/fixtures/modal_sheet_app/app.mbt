///|
using @views {button, column, text}

///|
pub struct ModalSheetSmokeModel {
  clicks : Int32
}

///|
pub(all) enum ModalSheetSmokeMsg {
  ProbeClick
}

///|
pub fn ModalSheetSmokeModel::new() -> ModalSheetSmokeModel {
  { clicks: 0, }
}

///|
pub fn update(
  model : ModalSheetSmokeModel,
  msg : ModalSheetSmokeMsg,
) -> ModalSheetSmokeModel {
  match msg {
    ProbeClick => { clicks: model.clicks + 1, }
  }
}

///|
pub fn view(model : ModalSheetSmokeModel) -> @core.View[ModalSheetSmokeMsg] {
  let theme = @views.default_theme()
  column(
    [
      text(
        "MoUI Native Modal Sheet Probe",
        role=Title,
        theme~,
        width=440.0,
        height=34.0,
      ),
      text(
        "A real NSWindow sheet is ordered over this window by the matching-host smoke.",
        theme~,
        width=440.0,
        height=44.0,
      ),
      text("Main-window probe clicks: \{model.clicks}", theme~, width=440.0),
      button("Probe", on_click=ProbeClick, theme~),
    ],
    spacing=12.0,
  )
}

///|
pub fn runtime(
  width~ : Double = 520.0,
  height~ : Double = 240.0,
) -> @runtime.AppRuntime {
  @runtime.AppRuntime::new_program(
    program=@core.Program::simple(
      init=ModalSheetSmokeModel::new(),
      update~,
      view~,
    ),
    size=@core.Size::new(width~, height~),
  )
}

///|
test "modal sheet fixture renders its visible window surface" {
  let runtime = runtime()
  ignore(runtime.draw_commands())
  assert_true(runtime.draw_commands().length() > 0)
}
