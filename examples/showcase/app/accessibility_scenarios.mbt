///|
/// Native menu command used by the macOS AX + VoiceOver scenario matrix.
/// It dispatches through the same typed Program command queue as a user
/// menu selection and increments the Accessibility Probe's live status.
pub fn accessibility_probe_action_command() -> @views.ActionCommand {
  @views.ActionCommand::new(
    intent=@views.CommandIntent::Activate,
    label="Probe menu action",
    group="Accessibility Probe",
    description="Exercise the native macOS application-menu command path",
  )
}

///|
pub fn accessibility_probe_menu() -> @services.ApplicationMenu {
  @services.ApplicationMenu::new(
    title="Accessibility Probe",
    items=[MenuCommand(accessibility_probe_action_command())],
  )
}

///|
pub fn accessibility_probe_menus() -> Array[@services.ApplicationMenu] {
  [accessibility_probe_menu()]
}
