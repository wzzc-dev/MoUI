# App Templates

## Product path: `moui new`

For a new independent multiplatform app, use the CLI (not hand-copied monorepo
trees):

```sh
moon install wzzc-dev/moui_cli/cmd/moui
moui new my_app
# Optional minimal skeleton:
# moui new my_app --template hello
# Optional experimental Sun native renderer:
# moui new my_app --renderer sun --platform linux
cd my_app
moon update
moon check
moui run macos .   # or windows / linux / web
```

`moui new` generates:

```text
app/                 # shared TEA app
web_wasm/            # browser entrypoint
macos_<renderer>|windows_<renderer>|linux_<renderer>/   # host desktop
# optional mobile with --platform + --bundle-id
```

`<renderer>` is `skia` by default or `sun` when the project opts in:

```sh
moui new my_app --renderer sun --platform linux
```

Skia generates `wzzc-dev/moui_skia_renderer` and `.render_all(...)` startup;
Sun generates only `wzzc-dev/moui_sun_renderer@0.11.0` and
`.render(@render_sun.raster())`. A generated project never imports both native
providers. Sun entrypoints are currently desktop-only, so `--renderer sun` with
a mobile platform fails during scaffold validation.

The generated `moui.project.json` records
`"renderer": "skia" | "sun"`. The field defaults to `skia`; projects created
before it existed remain compatible and resolve as Skia. Renderer precedence is
`--renderer` > `MOUI_RENDERER` > `moui.project.json.renderer` > `skia` for
`new`, `screenshot`, and agent capture commands. Desktop `run`, `build`, and
`package` use the same precedence for manifests, but retain their legacy `auto`
mode for bare entrypoints without a `moui.project.json`. An explicit Sun
selection with a missing dependency exits nonzero with an explicit error and
does not silently fall back to Skia.

The generated `moui.project.json` also accepts optional `fileAssociations` and
`urlSchemes` arrays; each entry's `handler` defaults to `bundleId`, then `id`.
`moui run macos` and `moui package macos` emit the corresponding plist
declarations, while Windows and Linux register at runtime.

See [Getting started](getting-started.md) section B and `moui_cli/README.md`.

## Docs-backed skeletons

The skeletons below remain useful when extending the monorepo
`examples/<name>/app` packages or explaining TEA shape. Prefer the CLI for
standalone projects. Each template keeps platform entrypoints separate: start
with a shared app package, add package-local tests, then add Web/native
entrypoints only when the shared model is already covered.

## Shared App Package

```text
examples/<name>/app/
  moon.pkg
  app.mbt
  <name>_app_test.mbt
  pkg.generated.mbti
```

Minimal `moon.pkg`:

```moonbit
import {
  "wzzc-dev/moui",
  "wzzc-dev/moui/views",
}

options(
  targets: { },
)
```

Default shared app imports should stay at `moui + views`. Add
`"wzzc-dev/moui/backend"` only when the app calls host services, keep
`runtime` in platform entrypoints or test-only imports when a runtime smoke
needs it, add `core` only for low-level diagnostics or advanced framework
contracts, and add the package to `moon.work` when it is part of this
repository.

## Counter

Use this for the smallest TEA-first app: one model, one message enum, pure
`update`, declarative `view`, and a `Program` factory for platform entrypoints.

`app.mbt`:

```moonbit
///|
using @views {button, card, center, column, row, text}

///|
pub struct Model {
  count : Int
}

///|
pub(all) enum Msg {
  Increment
  Decrement
  Reset
}

///|
pub fn Model::new() -> Model {
  { count: 0 }
}

///|
pub fn update(model : Model, msg : Msg) -> Model {
  match msg {
    Increment => { count: model.count + 1 }
    Decrement => { count: model.count - 1 }
    Reset => { count: 0 }
  }
}

///|
pub fn view(model : Model) -> @moui.View[Msg] {
  center(
    card(
      column([
        text("Counter").title(),
        text("Count: \{model.count}").title(),
        row([
          button("-", on_click=Decrement),
          button("Reset", on_click=Reset),
          button("+", on_click=Increment),
        ]),
      ]),
    ),
  )
}

///|
pub fn program() -> @moui.Program[Model, Msg] {
  @moui.Program::simple(init=Model::new(), update~, view~)
}
```

`counter_app_test.mbt`:

```moonbit
///|
test "counter update changes model" {
  let model = update(Model::new(), Increment)
  inspect(model.count, content="1")
  inspect(update(model, Reset).count, content="0")
}
```

Platform entrypoints construct the runtime outside the shared app package:

```moonbit
///|
fn main {
  let runtime = @runtime.new_program_with_dimensions(
    program=@counter_app.program(),
    width=520.0,
    height=360.0,
  )
  @apphost.run_app("MoUI Counter", runtime)
    .render_all(@webgpu_adapter.from_env())
    .backend(@web.entry())
    .run()
}
```

## Dashboard

Use this for operational tools that need navigation, filters, data display, and
workflow states without custom rendering.

Recommended imports:

```moonbit
///|
using @views {
  action_item,
  banner,
  button,
  column,
  column_visibility_panel,
  data_filter,
  data_filter_bar,
  empty_state,
  error_state,
  pagination,
  row,
  selection_toolbar,
  sidebar,
  sidebar_item,
  split_view,
  stat_card,
  table,
  table_column,
  text,
  tree_item,
  tree_view,
}
```

Model shape:

```moonbit
///|
pub(all) enum LoadState {
  Loading
  Ready
  Empty
  Failed(String)
}

///|
pub(all) struct DashboardModel {
  route : String
  query : String
  visible_columns : Array[String]
  selected_row : Int?
  selected_count : Int
  page : Int
  page_count : Int
  load_state : LoadState
  rows : Array[Array[String]]
}

///|
pub(all) enum DashboardMsg {
  SelectRoute(String)
  QueryChanged(String)
  ClearFilters
  ToggleStatusFilter
  ToggleColumn(String, Bool)
  SelectRow(Int)
  SortBy(String)
  ClearSelection
  ExportRows
  PreviousPage
  NextPage
  RetryLoad
}
```

View shell:

```moonbit
///|
pub fn DashboardModel::view(self : DashboardModel) -> @moui.View[DashboardMsg] {
  let columns = [
    table_column(id="name", label="Name", width=220.0),
    table_column(id="status", label="Status", width=140.0),
  ]
  split_view(
    primary=sidebar(
      "Dashboard",
      [
        sidebar_item(id="overview", label="Overview", message=SelectRoute("overview")),
        sidebar_item(id="reports", label="Reports", message=SelectRoute("reports")),
      ],
      selected=self.route,
    ),
    detail=column([
      row([
        stat_card("Open", "24"),
        stat_card("Blocked", "3", tone=@views.FeedbackTone::Warning),
      ]),
      data_filter_bar(
        query=self.query,
        on_query=QueryChanged,
        filters=[
          data_filter(id="blocked", label="Blocked", selected=false, message=ToggleStatusFilter),
        ],
        result_count=self.rows.length(),
        on_clear=Some(ClearFilters),
      ),
      row([
        column_visibility_panel(
          columns,
          visible=self.visible_columns,
          locked=["name"],
          on_toggle=(id, visible) => ToggleColumn(id, visible),
          width=280.0,
        ),
        selection_toolbar(
          selected_count=self.selected_count,
          total_count=self.rows.length(),
          actions=[action_item(id="export", label="Export", message=ExportRows)],
          on_clear=Some(ClearSelection),
        ),
      ], spacing=12.0),
      self.table_body(columns),
      pagination(
        page=self.page,
        page_count=self.page_count,
        on_previous=PreviousPage,
        on_next=NextPage,
      ),
    ], spacing=12.0),
    primary_width=240.0,
    detail_width=640.0,
    height=520.0,
  )
}
```

Table body:

```moonbit
///|
fn DashboardModel::table_body(
  self : DashboardModel,
  columns : Array[@views.TableColumn],
) -> @moui.View[DashboardMsg] {
  match self.load_state {
    Loading => @views.loading_state("Loading rows")
    Empty => empty_state("No rows", "Try another filter.")
    Failed(message) => error_state("Load failed", message~)
    Ready => table(
      columns,
      self.rows,
      selected_row=self.selected_row,
      on_row_select=Some(index => SelectRow(index)),
      sort_column="name",
      on_sort=Some(id => SortBy(id)),
      sortable_columns=["name", "status"],
    )
  }
}
```

Recommended checks:

```sh
moon test moui/views --target native
moon test examples/data_table/app --target native
moon test examples/showcase/app --target native
```

## Document Editor

Use this for apps that need editable document state, commands, menus, and host
services. Keep document parsing and save state in the app package; use host
services only for platform operations such as open/save dialogs, clipboard, URL
opening, and native context menus.

Recommended imports:

```moonbit
///|
using @views {
  action_item,
  button,
  column,
  command_menu_section,
  command_bar,
  command_menu,
  command_palette,
  context_menu_region,
  markdown_editor,
  menu_item,
  menu_bar,
  status_bar,
  text,
}
```

Model and commands:

```moonbit
///|
pub(all) struct EditorModel {
  title : String
  source : String
  dirty : Bool
  command_query : String
  palette_open : Bool
}

///|
pub(all) enum EditorMsg {
  SourceChanged(String)
  TogglePalette
  CommandQueryChanged(String)
  DispatchCommand(@views.CommandIntent)
  BrowseForDocument
  HostCompleted(@host.HostCompletedServiceResponse)
}

///|
pub fn EditorModel::commands(self : EditorModel) -> Array[@views.ActionCommand] {
  [
    @views.ActionCommand::new(
      intent=@views.CommandIntent::Submit,
      label="Save Document",
      group="File",
      description="Persist the current document.",
    ),
    @views.ActionCommand::new(
      intent=@views.CommandIntent::OpenContextMenu,
      label="Open Document",
      group="File",
    ),
  ]
}
```

View shell:

```moonbit
///|
pub fn EditorModel::view(self : EditorModel) -> @moui.View[EditorMsg] {
  let editor = markdown_editor(
    self.source,
    format_markdown,
    on_input=SourceChanged,
    placeholder="Write Markdown...",
  )
  let menu = command_menu(
    [command_menu_section(title="File", commands=self.commands())],
    on_select=DispatchCommand,
  )
  context_menu_region(
    child=column([
      menu_bar([
        menu_item(id="open", label="Open", message=BrowseForDocument),
        menu_item(id="save", label="Save", message=DispatchCommand(@views.CommandIntent::Submit)),
      ]),
      command_bar([
        action_item(id="open", label="Open", message=BrowseForDocument),
        action_item(id="commands", label="Commands", message=TogglePalette),
      ]),
      editor,
      status_bar([if self.dirty { "Unsaved" } else { "Saved" }]),
      if self.palette_open {
        command_palette(
          self.commands(),
          query=self.command_query,
          on_select=DispatchCommand,
        )
      } else {
        text("")
      },
    ], spacing=8.0),
    menu~,
    visible=self.palette_open,
  )
}
```

App service effect pattern:

```moonbit
///|
pub fn EditorModel::update_with_services(
  self : EditorModel,
  msg : EditorMsg,
  services : @services.AppServices,
) -> (EditorModel, @moui.Effect[EditorMsg]) {
  match msg {
    BrowseForDocument =>
      (
        self,
        services
        .files()
        .open_file(
          options=@services.FileDialogOptions::new(
            title="Open document",
            filters=["md", "txt"],
          ),
        )
        .effect(map=result => OpenDocumentCompleted(result)),
      )
    OpenDocumentCompleted(Success(path)) => (self.open(path), @moui.Effect::none())
    OpenDocumentCompleted(Failure(error)) =>
      ({ ..self, error: Some(error.message) }, @moui.Effect::none())
    OpenDocumentCompleted(Cancelled) =>
      ({ ..self, status: "Open cancelled" }, @moui.Effect::none())
    SourceChanged(source) => ({ ..self, source, dirty: true }, @moui.Effect::none())
    _ => (self, @moui.Effect::none())
  }
}

///|
pub fn EditorModel::program(
  self : EditorModel,
  environment : @services.AppEnvironment,
) -> @moui.Program[EditorModel, EditorMsg] {
  let services = environment.services()
  @moui.Program::new(
    init=() => (self, @moui.Effect::none()),
    update=(model, message) => model.update_with_services(message, services),
    view=model => model.view(),
  )
  .with_commands(commands=model => model.program_commands())
}
```

Recommended checks:

```sh
moon test moui/views --target native
moon test moui/backend --target native
moon test examples/command_palette/app --target native
```

## Template Checklist

- Keep `Model`, `Msg`, `update`, `view`, and `program` in the shared app
  package first.
- Add package-local tests for pure update behavior; add a runtime smoke only
  when validating runtime wiring or diagnostics.
- Keep platform entrypoints thin and free of business logic.
- Keep ordinary restoration app-owned; add `wzzc-dev/moui/core` explicitly
  only for low-level restore stores or other advanced framework contracts.
  Use `@services.AppEnvironment` / `AppServices` for platform capabilities.
- Run `moon info` after adding a package and commit the generated
  `pkg.generated.mbti` with the template-derived app.
