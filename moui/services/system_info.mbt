///|
/// Bounded desktop system information. Every field is required: a host that
/// cannot report one field must fail the whole read instead of returning a
/// guessed or partial value.
#derive(Eq, Debug)
pub(all) struct SystemInfo {
  platform : DesktopHostPlatform
  os_name : String
  os_version : String
  architecture : String
  locale : String
}

///|
pub extend SystemInfo with Debug::{to_repr}

///|
pub extend SystemInfo with Eq::{not_equal, equal}

///|
pub impl ToJson for SystemInfo with fn to_json(self) -> @json.Json {
  @json.Json::object({
    "platform": @json.Json::string(self.platform.key()),
    "os_name": @json.Json::string(self.os_name),
    "os_version": @json.Json::string(self.os_version),
    "architecture": @json.Json::string(self.architecture),
    "locale": @json.Json::string(self.locale),
  })
}

///|
pub extend SystemInfo with ToJson::{to_json}

///|
pub fn SystemInfo::new(
  platform~ : DesktopHostPlatform,
  os_name~ : String,
  os_version~ : String,
  architecture~ : String,
  locale~ : String,
) -> SystemInfo {
  { platform, os_name, os_version, architecture, locale, }
}

///|
/// Stable validation shared by the app-facing DTO and the platform response
/// decoder. The platform and product name must agree so contradictory backend
/// output cannot be accepted as success.
pub fn SystemInfo::is_valid(self : SystemInfo) -> Bool {
  if self.os_version.trim().to_owned() == "" ||
    self.architecture.trim().to_owned() == "" ||
    self.locale.trim().to_owned() == "" {
    return false
  }
  match self.platform {
    Macos => self.os_name == "macOS"
    Windows => self.os_name == "Windows"
    Linux => self.os_name == "Linux"
  }
}

///|
pub struct SystemInfoServices {
  read_fn : () -> ServiceTask[SystemInfo]
}

///|
pub fn SystemInfoServices::new(
  read~ : () -> ServiceTask[SystemInfo] = () => {
    unavailable_task("system-info:read", "system information")
  },
) -> SystemInfoServices {
  { read_fn: read, }
}

///|
pub fn SystemInfoServices::read(
  self : SystemInfoServices,
) -> ServiceTask[SystemInfo] {
  (self.read_fn)()
}
