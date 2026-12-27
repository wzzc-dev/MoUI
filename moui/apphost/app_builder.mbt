///|
/// The renderer/backend composition request handed to a platform entry.
pub struct AppLaunchRequest {
  title : String
  runtime : AppRuntime
  renderer_providers : Array[@render.RendererProvider]
  window_requests : @backend_host.WindowRequests
  capability_policy : @render_common.RendererCapabilityPolicy?
}

///|
pub fn AppLaunchRequest::title(self : AppLaunchRequest) -> String {
  self.title
}

///|
pub fn AppLaunchRequest::runtime(self : AppLaunchRequest) -> AppRuntime {
  self.runtime
}

///|
pub fn AppLaunchRequest::renderer_providers(
  self : AppLaunchRequest,
) -> Array[@render.RendererProvider] {
  self.renderer_providers.copy()
}

///|
pub fn AppLaunchRequest::window_requests(
  self : AppLaunchRequest,
) -> @backend_host.WindowRequests {
  self.window_requests
}

///|
pub fn AppLaunchRequest::capability_policy(
  self : AppLaunchRequest,
) -> @render_common.RendererCapabilityPolicy? {
  self.capability_policy
}

///|
/// A platform launch closure. The platform package captures its concrete
/// window options and erases the window type at this boundary.
pub struct PlatformEntry {
  id : String
  launch_fn : (AppLaunchRequest) -> Unit
  launch_async_fn : (async (AppLaunchRequest, Int32) -> Unit)?
  install_external_event_loop_fn : (() -> Bool)?
}

///|
pub fn PlatformEntry::new(
  id~ : String,
  launch~ : (AppLaunchRequest) -> Unit,
  launch_async~ : (async (AppLaunchRequest, Int32) -> Unit)? = None,
  install_external_event_loop~ : (() -> Bool)? = None,
) -> PlatformEntry {
  {
    id,
    launch_fn: launch,
    launch_async_fn: launch_async,
    install_external_event_loop_fn: install_external_event_loop,
  }
}

///|
pub fn PlatformEntry::id(self : PlatformEntry) -> String {
  self.id
}

///|
/// Make the platform's native event loop the MoonBit async runtime's external
/// loop, so input, timers, display ticks and background I/O all end the same
/// wait and no source waits for a polling quantum.
///
/// Call once per process, before the async runtime starts: at the top of
/// `async fn main`, ahead of the first await. `run_async_pump` then drives
/// the native loop from the runtime instead of polling it on
/// `frame_interval_ms`. Returns `false` on a platform without this support;
/// `run_async_pump` keeps its cooperative pump there.
pub fn PlatformEntry::install_external_event_loop(self : PlatformEntry) -> Bool {
  match self.install_external_event_loop_fn {
    Some(install) => install()
    None => false
  }
}

///|
pub fn PlatformEntry::launch(
  self : PlatformEntry,
  request : AppLaunchRequest,
) -> Unit {
  (self.launch_fn)(request)
}

///|
pub async fn PlatformEntry::launch_async_pump(
  self : PlatformEntry,
  request : AppLaunchRequest,
  frame_interval_ms : Int32,
) -> Unit {
  match self.launch_async_fn {
    Some(launch) => launch(request, frame_interval_ms)
    None => self.launch(request)
  }
}

///|
pub struct AppBuilder {
  title : String
  runtime : AppRuntime
  renderer_providers : Array[@render.RendererProvider]
  backend : PlatformEntry?
  window_requests : @backend_host.WindowRequests
  capability_policy : @render_common.RendererCapabilityPolicy?
}

///|
/// A validated launch request plus the platform entry that owns the native
/// event loop. `AppBuilder::prepare` produces this before any host resources
/// are touched, so configuration failures never reach platform code.
priv struct AppLaunchPlan {
  request : AppLaunchRequest
  backend : PlatformEntry
}

///|
pub fn run_app(title : String, runtime : AppRuntime) -> AppBuilder {
  {
    title,
    runtime,
    renderer_providers: [],
    backend: None,
    window_requests: @backend_host.WindowRequests::unavailable(),
    capability_policy: None,
  }
}

///|
pub fn AppBuilder::render(
  self : AppBuilder,
  provider : @render.RendererProvider,
) -> AppBuilder {
  let providers = self.renderer_providers.copy()
  providers.push(provider)
  { ..self, renderer_providers: providers, }
}

///|
pub fn AppBuilder::render_all(
  self : AppBuilder,
  providers : Array[@render.RendererProvider],
) -> AppBuilder {
  let next = self.renderer_providers.copy()
  for provider in providers {
    next.push(provider)
  }
  { ..self, renderer_providers: next, }
}

///|
pub fn AppBuilder::backend(
  self : AppBuilder,
  backend : PlatformEntry,
) -> AppBuilder {
  { ..self, backend: Some(backend), }
}

///|
pub fn AppBuilder::window_requests(
  self : AppBuilder,
  window_requests : @backend_host.WindowRequests,
) -> AppBuilder {
  { ..self, window_requests, }
}

///|
pub fn AppBuilder::capability_policy(
  self : AppBuilder,
  policy : @render_common.RendererCapabilityPolicy,
) -> AppBuilder {
  { ..self, capability_policy: Some(policy), }
}

///|
pub fn AppBuilder::run(self : AppBuilder) -> Unit {
  ignore(self.run_exit_code())
}

///|
/// Validate and launch, propagating a typed `AppHostError` instead of using a
/// process abort. CLI and host session boundaries should use this entry when
/// they need to map the failure to a non-zero exit code.
pub fn AppBuilder::run_checked(self : AppBuilder) -> Unit raise AppHostError {
  let plan = self.prepare()
  plan.backend.launch(plan.request)
}

///|
/// Launch and return the process-style status for the session: `0` when the
/// launch closure ran, `1` when apphost rejected the composition. The failure
/// is always reported; it is never swallowed.
pub fn AppBuilder::run_exit_code(self : AppBuilder) -> Int32 {
  let plan = try self.prepare() catch {
    err => {
      err.report()
      return 1
    }
  } noraise {
    plan => plan
  }
  plan.backend.launch(plan.request)
  0
}

///|
fn AppBuilder::prepare(self : AppBuilder) -> AppLaunchPlan raise AppHostError {
  if self.renderer_providers.is_empty() {
    raise AppHostRendererProviderMissing(
      AppHostFailure::new(
        stage="validate",
        message="at least one renderer provider is required",
        recoverable=true,
      ),
    )
  }
  validate_renderer_provider_ids(self.renderer_providers)
  validate_app_builder_capability_policy(self)
  let backend = match self.backend {
    Some(backend) => backend
    None =>
      raise AppHostPlatformBackendMissing(
        AppHostFailure::new(
          stage="validate",
          message="a platform backend is required",
          recoverable=true,
        ),
      )
  }
  {
    request: {
      title: self.title,
      runtime: self.runtime,
      renderer_providers: self.renderer_providers,
      window_requests: self.window_requests,
      capability_policy: self.capability_policy,
    },
    backend,
  }
}

///|
fn validate_app_builder_capability_policy(
  builder : AppBuilder,
) -> Unit raise AppHostError {
  match builder.capability_policy {
    None => ()
    Some(policy) => {
      let plan = @render_common.RendererCapabilityPlan::from_providers(
        builder.renderer_providers,
      )
      let problems = plan.policy_problems(policy)
      if !problems.is_empty() {
        if policy.fail_on_missing {
          raise AppHostRendererCapabilitiesMissing(
            AppHostFailure::new(
              stage="capability-preflight",
              message=problems.join("; "),
              recoverable=true,
            ),
          )
        } else {
          for problem in problems {
            println("apphost capability: " + problem)
          }
        }
      }
    }
  }
}

///|
fn validate_renderer_provider_ids(
  providers : Array[@render.RendererProvider],
) -> Unit raise AppHostError {
  let seen : Map[String, Unit] = Map([])
  for provider in providers {
    let id = provider.id()
    if seen.contains(id) {
      raise AppHostRendererProviderDuplicate(
        AppHostFailure::new(
          stage="validate",
          message="duplicate renderer provider id: " + id,
          recoverable=true,
        ),
      )
    }
    seen[id] = ()
  }
}

///|
/// Run through a platform's cooperative async event pump. Platforms without
/// a dedicated pump fall back to their normal synchronous launch closure.
///
/// On a platform whose external event loop is installed
/// (`PlatformEntry::install_external_event_loop`), the async runtime drives
/// the native loop directly and `frame_interval_ms` is unused: the window
/// sleeps inside the native loop until input, a timer, a display tick or
/// background I/O wakes it.
pub async fn AppBuilder::run_async_pump(
  self : AppBuilder,
  frame_interval_ms~ : Int32 = 8,
) -> Unit {
  let plan = try self.prepare() catch {
    err => {
      err.report()
      return
    }
  } noraise {
    plan => plan
  }
  plan.backend.launch_async_pump(plan.request, frame_interval_ms)
}
