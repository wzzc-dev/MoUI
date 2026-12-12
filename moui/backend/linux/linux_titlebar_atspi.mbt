///|
/// Synthetic AT-SPI identity for the Linux client-side-decoration titlebar.
///
/// The CSD band is painted by the host, not built from runtime `ViewNode`s, so
/// its buttons never reach committed semantics. These IDs reserve a stable,
/// clearly separated high range for the host-published accessibility objects.
/// `0xFFFF_FFFF_FFFF_FF00` through `0xFFFF_FFFF_FFFF_FFFF` (2^64 - 256
/// through 2^64 - 1); runtime node identity starts at 1 and increments, so a
/// session that reaches this range has exhausted its practical identity space.
const LINUX_TITLEBAR_ATSPI_RESERVED_FIRST : UInt64 = 18446744073709551360UL

///|
const LINUX_TITLEBAR_ATSPI_CONTAINER_ID : UInt64 = 18446744073709551360UL

///|
const LINUX_TITLEBAR_ATSPI_CLOSE_ID : UInt64 = 18446744073709551361UL

///|
const LINUX_TITLEBAR_ATSPI_MINIMIZE_ID : UInt64 = 18446744073709551362UL

///|
const LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID : UInt64 = 18446744073709551363UL

///|
const LINUX_TITLEBAR_ATSPI_RESERVED_LAST : UInt64 = 18446744073709551615UL

///|

///|
priv struct LinuxTitlebarSemanticsPolicy {
  /// Production anchors controls to the right; `false` flips them left while
  /// preserving the same slot size, gap, and child order.
  right_side : Bool
  show_close : Bool
  show_minimize : Bool
  show_maximize : Bool
  enabled : Bool
}

///|
fn LinuxTitlebarSemanticsPolicy::default() -> LinuxTitlebarSemanticsPolicy {
  {
    right_side: true,
    show_close: true,
    show_minimize: true,
    show_maximize: true,
    enabled: true,
  }
}

///|
priv struct LinuxTitlebarAtspiNodePlan {
  node_id : UInt64
  semantic_id : String
  role : String
  name : String
  frame : @core.Rect
  enabled : Bool
  action : LinuxTitlebarButton?
  children : Array[UInt64]
}

///|
priv struct LinuxTitlebarAtspiPlan {
  container : LinuxTitlebarAtspiNodePlan
  buttons : Array[LinuxTitlebarAtspiNodePlan]
}

///|
priv struct LinuxTitlebarAtspiCleanupPlan {
  /// A committed runtime node owns the container ID; leave its parent
  /// relationship untouched as well as the node itself.
  unlink_container : Bool
  /// Synthetic IDs that are safe to remove because no committed runtime node
  /// currently owns them.
  remove_ids : Array[UInt64]
}

///|
fn linux_titlebar_atspi_button_id(button : LinuxTitlebarButton) -> UInt64 {
  match button {
    Close => LINUX_TITLEBAR_ATSPI_CLOSE_ID
    Minimize => LINUX_TITLEBAR_ATSPI_MINIMIZE_ID
    Maximize => LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID
  }
}

///|
fn linux_titlebar_atspi_button_for_id(node_id : UInt64) -> LinuxTitlebarButton? {
  if node_id == LINUX_TITLEBAR_ATSPI_CLOSE_ID {
    Some(Close)
  } else if node_id == LINUX_TITLEBAR_ATSPI_MINIMIZE_ID {
    Some(Minimize)
  } else if node_id == LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID {
    Some(Maximize)
  } else {
    None
  }
}

///|
fn linux_titlebar_atspi_reserved_id(node_id : UInt64) -> Bool {
  node_id >= LINUX_TITLEBAR_ATSPI_RESERVED_FIRST &&
  node_id <= LINUX_TITLEBAR_ATSPI_RESERVED_LAST
}

///|
/// All IDs the host owns for the synthetic subtree, including the container.
/// Cleanup removes every one so a later policy cannot resurrect a stale node.
fn linux_titlebar_atspi_cleanup_ids() -> Array[UInt64] {
  [
    LINUX_TITLEBAR_ATSPI_CONTAINER_ID,
    LINUX_TITLEBAR_ATSPI_CLOSE_ID,
    LINUX_TITLEBAR_ATSPI_MINIMIZE_ID,
    LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID,
  ]
}

///|
/// Filter a committed snapshot or delta to the IDs that collide with the
/// reserved synthetic range.
fn linux_titlebar_atspi_reserved_committed_ids(
  committed_node_ids : Array[UInt64],
) -> Array[UInt64] {
  linux_titlebar_atspi_merge_reserved_committed_ids([], [], committed_node_ids)
}

///|
/// Maintain the set of committed runtime nodes that occupy the reserved range
/// across full snapshots and deltas. The set must survive unchanged reads so a
/// collision discovered in an earlier delta still protects that node from
/// synthetic cleanup.
fn linux_titlebar_atspi_merge_reserved_committed_ids(
  current : Array[UInt64],
  removed : Array[UInt64],
  upserted : Array[UInt64],
) -> Array[UInt64] {
  let next = current.filter(id => !removed.contains(id))
  for id in upserted {
    if linux_titlebar_atspi_reserved_id(id) && !next.contains(id) {
      next.push(id)
    }
  }
  next
}

///|
/// Plan a fail-closed cleanup of the synthetic subtree. Committed runtime
/// nodes are never removed, and a committed container keeps its relationship
/// to the window root.
fn linux_titlebar_atspi_cleanup_plan(
  reserved_committed_ids : Array[UInt64],
) -> LinuxTitlebarAtspiCleanupPlan {
  {
    unlink_container: !reserved_committed_ids.contains(
      LINUX_TITLEBAR_ATSPI_CONTAINER_ID,
    ),
    remove_ids: linux_titlebar_atspi_cleanup_ids().filter(id => {
      !reserved_committed_ids.contains(id)
    }),
  }
}

///|
fn linux_titlebar_atspi_button_name(
  button : LinuxTitlebarButton,
  maximized : Bool,
) -> String {
  match button {
    Close => "Close"
    Minimize => "Minimize"
    Maximize => if maximized { "Restore" } else { "Maximize" }
  }
}

///|
fn linux_titlebar_atspi_slot_rect(
  window_width : Double,
  titlebar_height : Double,
  index_from_edge : Int32,
  right_side : Bool,
  policy~ : LinuxTitlebarPolicy = LinuxTitlebarPolicy::default(),
) -> @core.Rect {
  if right_side {
    linux_titlebar_button_slot_rect(
      window_width,
      titlebar_height,
      index_from_edge,
      policy~,
    )
  } else {
    let x = policy.edge_margin +
      index_from_edge.to_double() * (policy.slot_size + policy.gap)
    @core.Rect::new(x~, y=0.0, width=policy.slot_size, height=titlebar_height)
  }
}

///|
/// Build the synthetic AT-SPI node plan for one CSD window.
///
/// Returns `None` when the policy exposes no visible buttons. Frames come from
/// the same slot geometry used by painting and pointer hit testing, so an
/// assistive technology sees exactly the rectangle a pointer can activate.
fn linux_titlebar_atspi_plan(
  window_width : Double,
  titlebar_height : Double,
  maximized : Bool,
  semantics_policy~ : LinuxTitlebarSemanticsPolicy = LinuxTitlebarSemanticsPolicy::default(),
  policy~ : LinuxTitlebarPolicy = LinuxTitlebarPolicy::default(),
) -> LinuxTitlebarAtspiPlan? {
  let candidates : Array[(Int32, LinuxTitlebarButton, Bool)] = [
    (0, Close, semantics_policy.show_close),
    (1, Maximize, semantics_policy.show_maximize),
    (2, Minimize, semantics_policy.show_minimize),
  ]
  let buttons : Array[LinuxTitlebarAtspiNodePlan] = []
  let children : Array[UInt64] = []
  for candidate in candidates {
    let (index, button, visible) = candidate
    if visible {
      let node_id = linux_titlebar_atspi_button_id(button)
      let semantic_id = match button {
        Close => "moui.linux.titlebar.close"
        Minimize => "moui.linux.titlebar.minimize"
        Maximize => "moui.linux.titlebar.maximize"
      }
      buttons.push({
        node_id,
        semantic_id,
        role: "push button",
        name: linux_titlebar_atspi_button_name(button, maximized),
        frame: linux_titlebar_atspi_slot_rect(
          window_width,
          titlebar_height,
          index,
          semantics_policy.right_side,
          policy~,
        ),
        enabled: semantics_policy.enabled,
        action: Some(button),
        children: [],
      })
      children.push(node_id)
    }
  }
  if buttons.length() == 0 {
    return None
  }
  Some({
    container: {
      node_id: LINUX_TITLEBAR_ATSPI_CONTAINER_ID,
      semantic_id: "moui.linux.titlebar.controls",
      role: "panel",
      name: "Window controls",
      frame: @core.Rect::new(
        x=0.0,
        y=0.0,
        width=window_width,
        height=titlebar_height,
      ),
      enabled: semantics_policy.enabled,
      action: None,
      children,
    },
    buttons,
  })
}

///|
/// Window-level publish gate. A window that is not attached, still uses
/// server-side decorations, or exposes no buttons must not publish the
/// synthetic host-chrome subtree.
fn linux_titlebar_atspi_window_plan(
  attached : Bool,
  client_side_active : Bool,
  window_width : Double,
  titlebar_height : Double,
  maximized : Bool,
  semantics_policy~ : LinuxTitlebarSemanticsPolicy = LinuxTitlebarSemanticsPolicy::default(),
  policy~ : LinuxTitlebarPolicy = LinuxTitlebarPolicy::default(),
) -> LinuxTitlebarAtspiPlan? {
  if !attached || !client_side_active {
    return None
  }
  linux_titlebar_atspi_plan(
    window_width,
    titlebar_height,
    maximized,
    semantics_policy~,
    policy~,
  )
}

///|
/// Stable cache key for "the synthetic tree already matches this window".
/// It includes names, frames, enabled state, and child order so maximize,
/// resize, hidden-button, and side changes all force a republish.
fn linux_titlebar_atspi_plan_fingerprint(
  plan : LinuxTitlebarAtspiPlan,
) -> String {
  let parts : Array[String] = [
    plan.container.node_id.to_string(),
    plan.container.name,
    plan.container.frame.origin.x.to_string(),
    plan.container.frame.origin.y.to_string(),
    plan.container.frame.size.width.to_string(),
    plan.container.frame.size.height.to_string(),
    if plan.container.enabled {
      "1"
    } else {
      "0"
    },
    plan.container.children.map(id => id.to_string()).join(","),
  ]
  for button in plan.buttons {
    parts.push(button.node_id.to_string())
    parts.push(button.name)
    parts.push(button.frame.origin.x.to_string())
    parts.push(button.frame.origin.y.to_string())
    parts.push(button.frame.size.width.to_string())
    parts.push(button.frame.size.height.to_string())
    parts.push(if button.enabled { "1" } else { "0" })
  }
  parts.join("|")
}
