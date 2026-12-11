///|
/// Offscreen gallery screenshots for the README and the website.
///
/// Mounts `examples/gallery/app` at its published window size (1080×820), paints
/// it through the Skia raster renderer at 2× scale, and writes raw RGBA frames
/// plus `manifest.json`. `scripts/generate-gallery-screenshots.mjs` encodes the
/// PNGs and verifies committed copies, so the images cannot silently drift from
/// the default theme.
///
/// The runtime's frame clear now follows the environment theme background, so
/// the tool renders exactly what the app presents and does not rewrite commands.

///|
struct ShotFrame {
  name : String
  file : String
  width : Int32
  height : Int32
  row_bytes : Int32
  pixels : Bytes
}

///|
fn arg_value(args : Array[String], flag : String) -> String? {
  let mut index = 0
  while index < args.length() {
    if args[index] == flag && index + 1 < args.length() {
      return Some(args[index + 1])
    }
    index = index + 1
  }
  None
}

///|
fn has_arg(args : Array[String], flag : String) -> Bool {
  let mut index = 0
  while index < args.length() {
    if args[index] == flag {
      return true
    }
    index = index + 1
  }
  false
}

///|
/// The Skia renderer's own text system, so measurement and painting read the
/// same glyph source. The runtime default (`TextSystem::fallback()`) is an
/// estimator; leaving it in place lets layout frames and painted ink disagree,
/// which shows up as ragged horizontal centering in the screenshots.
fn shot_text_system() -> @core.TextSystem {
  @moui_skia_renderer.skia_text_system()
}

///|
fn shot_commands(dark~ : Bool) -> Array[@core.DrawCommand] {
  let model = if dark {
    @gallery.update(@gallery.Model::new(), @gallery.SetDark(true))
  } else {
    @gallery.Model::new()
  }
  // Mirror the macOS entrypoint: the runtime environment stays on the desktop
  // spec/system scheme, and the gallery's own root theme switches dark. That
  // keeps the screenshot path honest about the frame clear following the
  // root-scoped theme.
  let environment = @core.Environment::neutral().with_theme_spec(
    @views.desktop_theme_spec(),
  )
  let runtime = @runtime.new_program_with_dimensions(
    program=@gallery.program_with_model(model),
    width=1080.0,
    height=820.0,
    environment~,
  )
  runtime.set_text_system(shot_text_system())
  runtime.draw_commands()
}

///|
fn preview_shot_commands(
  preset : @gallery.PreviewPreset,
  dark~ : Bool,
  density~ : @gallery.PreviewDensity,
) -> Array[@core.DrawCommand] {
  preview_shot_commands_for_size(
    preset,
    dark~,
    density~,
    width=1080.0,
    height=820.0,
  )
}

///|
fn preview_shot_commands_for_size(
  preset : @gallery.PreviewPreset,
  dark~ : Bool,
  density~ : @gallery.PreviewDensity,
  width~ : Double,
  height~ : Double,
) -> Array[@core.DrawCommand] {
  let model = @gallery.preview_model(preset, dark, density)
  let environment = @core.Environment::neutral().with_theme_spec(
    @views.desktop_theme_spec(),
  )
  let runtime = @runtime.new_program_with_dimensions(
    program=@gallery.preview_program_with_size(model, width, height),
    width~,
    height~,
    environment~,
  )
  runtime.set_text_system(shot_text_system())
  runtime.draw_commands()
}

///|
fn shot_render(
  commands : Array[@core.DrawCommand],
  width : Double,
  height : Double,
) -> ShotFrame {
  let captured : Ref[@moui_skia_renderer.SkiaPixelFrame?] = Ref(None)
  let target = @moui_skia_renderer.SkiaPresentTarget::new(
    description="moui-gallery-screenshot",
    present=frame => {
      captured.val = Some(frame)
      true
    },
  )
  let created = try
    @moui_skia_renderer.create_with_present_target(
      @core.SurfaceMetrics::from_logical(
        size=@core.Size::new(width~, height~),
        scale_factor=2.0,
      ),
      target,
    )
  catch {
    _ => abort("skia renderer unavailable: gallery screenshots need Skia")
  } noraise {
    renderer => renderer
  }
  let rendered = try created.render(commands) catch {
    _ => abort("skia render failed while painting the gallery")
  } noraise {
    _ => ()
  }
  ignore(rendered)
  match captured.val {
    Some(frame) =>
      {
        name: "",
        file: "",
        width: frame.width(),
        height: frame.height(),
        row_bytes: frame.row_bytes(),
        pixels: frame.pixels(),
      }
    None => abort("skia present target did not capture a gallery frame")
  }
}

///|
fn shot_manifest(frames : Array[ShotFrame]) -> String {
  let entries : Array[String] = []
  for frame in frames {
    entries.push(
      "{" +
      "\"name\":\"" +
      frame.name +
      "\"," +
      "\"file\":\"" +
      frame.file +
      "\"," +
      "\"width\":" +
      frame.width.to_string() +
      "," +
      "\"height\":" +
      frame.height.to_string() +
      "," +
      "\"rowBytes\":" +
      frame.row_bytes.to_string() +
      "}",
    )
  }
  "{\"frames\":[" + entries.join(",") + "]}"
}

///|
fn shot_write(out_dir : String, frame : ShotFrame) -> Unit raise {
  @fs.write_bytes_to_file(out_dir + "/" + frame.file, frame.pixels)
}

///|
fn shot_named(
  out_dir : String,
  name : String,
  commands : Array[@core.DrawCommand],
) -> ShotFrame raise {
  shot_named_sized(out_dir, name, commands, width=1080.0, height=820.0)
}

///|
fn shot_named_sized(
  out_dir : String,
  name : String,
  commands : Array[@core.DrawCommand],
  width~ : Double,
  height~ : Double,
) -> ShotFrame raise {
  let raw = shot_render(commands, width, height)
  let frame : ShotFrame = { ..raw, name, file: name + ".rgba", }
  shot_write(out_dir, frame)
  frame
}

///|
fn run() -> Unit raise {
  let args = @env.args()
  let out_dir = match arg_value(args, "--out") {
    Some(value) => value
    None => abort("usage: gallery_screenshots --out DIR")
  }
  let frames : Array[ShotFrame] = if has_arg(args, "--preview") {
    [
      shot_named(
        out_dir,
        "desktop-light",
        preview_shot_commands(
          @gallery.PreviewPreset::Desktop,
          dark=false,
          density=@gallery.PreviewDensity::Standard,
        ),
      ),
      shot_named(
        out_dir,
        "desktop-dark",
        preview_shot_commands(
          @gallery.PreviewPreset::Desktop,
          dark=true,
          density=@gallery.PreviewDensity::Standard,
        ),
      ),
      shot_named(
        out_dir,
        "modern-light",
        preview_shot_commands(
          @gallery.PreviewPreset::Modern,
          dark=false,
          density=@gallery.PreviewDensity::Standard,
        ),
      ),
      shot_named(
        out_dir,
        "modern-dark",
        preview_shot_commands(
          @gallery.PreviewPreset::Modern,
          dark=true,
          density=@gallery.PreviewDensity::Standard,
        ),
      ),
      shot_named(
        out_dir,
        "modern-compact-light",
        preview_shot_commands(
          @gallery.PreviewPreset::Modern,
          dark=false,
          density=@gallery.PreviewDensity::Compact,
        ),
      ),
      shot_named(
        out_dir,
        "modern-comfortable-light",
        preview_shot_commands(
          @gallery.PreviewPreset::Modern,
          dark=false,
          density=@gallery.PreviewDensity::Comfortable,
        ),
      ),
      shot_named_sized(
        out_dir,
        "modern-catalog-light",
        preview_shot_commands_for_size(
          @gallery.PreviewPreset::Modern,
          dark=false,
          density=@gallery.PreviewDensity::Standard,
          width=1080.0,
          height=3200.0,
        ),
        width=1080.0,
        height=3200.0,
      ),
    ]
  } else {
    [
      shot_named(out_dir, "gallery-light", shot_commands(dark=false)),
      shot_named(out_dir, "gallery-dark", shot_commands(dark=true)),
    ]
  }
  @fs.write_string_to_file(out_dir + "/manifest.json", shot_manifest(frames))
}

///|
fn main {
  run() catch {
    error => {
      println("gallery screenshots failed: \{error}")
      abort("gallery screenshots failed")
    }
  }
}
