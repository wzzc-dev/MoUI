///|
/// Fixture leaf with a distinct semantics declaration, label, and key. The
/// Exact semantics declaration means a label change reconciles into semantics
/// dirtiness exactly like a real text control.
fn dirty_mark_leaf(label : String) -> @core.View[Unit] {
  runtime_wb_fixture_view(
    identity=() => {
      @core.ViewIdentity::new(kind="DirtyMarkLeaf", key=Some(label))
    },
    declaration=() => {
      @core.ViewDeclaration::channels(
        layout=Constant,
        paint=Constant,
        semantics=Exact(@core.DeclarationKey::string(label)),
        platform=Constant,
      )
    },
    layout=context => {
      @core.ViewLayoutResult::new(
        size=context.constraints.constrain(
          @core.Size::new(width=100.0, height=10.0),
        ),
      )
    },
    semantics=() => {
      @core.ViewSemanticsInfo::new(composition=Boundary, role=Text, label~)
    },
  )
}

///|
fn dirty_mark_column(children : Array[@core.View[Unit]]) -> @core.View[Unit] {
  runtime_wb_fixture_view(
    identity=() => @core.ViewIdentity::new(kind="DirtyMarkColumn"),
    children=() => children,
    layout=context => {
      let child_frames : Array[@core.Rect] = []
      let mut y = 0.0
      for size in context.child_sizes {
        child_frames.push(
          @core.Rect::new(x=0.0, y~, width=size.width, height=size.height),
        )
        y = y + size.height
      }
      @core.ViewLayoutResult::new(
        size=context.constraints.constrain(
          @core.Size::new(width=100.0, height=y),
        ),
        child_frames~,
      )
    },
  )
}

///|
fn dirty_mark_leaves(count : Int32) -> Array[@core.View[Unit]] {
  let leaves : Array[@core.View[Unit]] = []
  for index in 0..<count {
    leaves.push(dirty_mark_leaf("leaf" + index.to_string()))
  }
  leaves
}

///|
fn ElementNode::dirty_mark_element_count(self : ElementNode) -> Int32 {
  let mut count = 1
  for child in self.children {
    count = count + child.dirty_mark_element_count()
  }
  count
}

///|
fn ElementNode::dirty_mark_find_key(
  self : ElementNode,
  key : String,
) -> ElementNode? {
  match self.key {
    Some(node_key) => if node_key.value() == key { return Some(self) }
    None => ()
  }
  for child in self.children {
    match child.dirty_mark_find_key(key) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
/// Model a freshly mounted subtree for the platform channel: `new_view` ends
/// with a full render pass, which has already settled the platform tree (and
/// cleared its flags), while a real mount frame marks every element platform
/// dirty before the first platform refresh.
fn ElementNode::dirty_mark_mark_platform_subtree(self : ElementNode) -> Unit {
  self.dirty.mark_platform()
  for child in self.children {
    child.dirty_mark_mark_platform_subtree()
  }
}

///|
test "dirty marking lifts semantics and platform flags in one pass" {
  let leaf1 = dirty_mark_leaf("leaf1")
  let leaf2 = dirty_mark_leaf("leaf2")
  let leaf3 = dirty_mark_leaf("leaf3")
  let tree = dirty_mark_column([
    dirty_mark_column([leaf1, leaf2]),
    dirty_mark_column([leaf3]),
  ])
  let runtime = RuntimeState::new_view(
    root=tree,
    size=@core.Size::new(width=100.0, height=40.0),
  )
  // Commit once so every mounted element starts clean, then dirty exactly one
  // semantics leaf and two platform leaves by hand. Before the single-pass
  // collect, only the per-id root-to-node searches lifted these flags onto the
  // ancestors.
  ignore(runtime.cached_semantics())
  let root = runtime.element_tree.root
  assert_false(root.dirty.has_semantics())
  assert_false(root.dirty.has_platform())
  let leaf1_node = match root.dirty_mark_find_key("leaf1") {
    Some(node) => node
    None => abort("missing leaf1 element")
  }
  let leaf2_node = match root.dirty_mark_find_key("leaf2") {
    Some(node) => node
    None => abort("missing leaf2 element")
  }
  let leaf3_node = match root.dirty_mark_find_key("leaf3") {
    Some(node) => node
    None => abort("missing leaf3 element")
  }
  leaf1_node.dirty.mark_semantics()
  leaf2_node.dirty.mark_platform()
  leaf3_node.dirty.mark_platform()
  let visits_before = runtime.stats.dirty_mark_visit_count
  runtime.mark_current_dirty_elements(fallback=NoFallback)
  // One pass over the whole tree regardless of how many ids are dirty.
  assert_eq(
    runtime.stats.dirty_mark_visit_count - visits_before,
    root.dirty_mark_element_count(),
  )
  // Semantics dirtiness reaches every ancestor of leaf1 and nowhere else.
  assert_true(root.dirty.descendant_semantics)
  assert_true(root.children[0].dirty.descendant_semantics)
  assert_false(root.children[1].dirty.descendant_semantics)
  // Platform dirtiness reaches the ancestors of leaf2 and leaf3.
  assert_true(root.dirty.descendant_platform)
  assert_true(root.children[0].dirty.descendant_platform)
  assert_true(root.children[1].dirty.descendant_platform)
  inspect(runtime.dirty.dirty_semantics_elements.length(), content="1")
  assert_true(runtime.dirty.dirty_semantics_elements.contains(leaf1_node.id))
  inspect(runtime.dirty.dirty_platform_elements.length(), content="2")
  assert_true(runtime.dirty.dirty_platform_elements.contains(leaf2_node.id))
  assert_true(runtime.dirty.dirty_platform_elements.contains(leaf3_node.id))
  assert_true(runtime.dirty.needs_semantics)
  assert_true(runtime.dirty.needs_platform)
  // Re-marking without a commit stays deduplicated and still pays one pass.
  let visits_before_again = runtime.stats.dirty_mark_visit_count
  runtime.mark_current_dirty_elements(fallback=NoFallback)
  assert_eq(
    runtime.stats.dirty_mark_visit_count - visits_before_again,
    root.dirty_mark_element_count(),
  )
  inspect(runtime.dirty.dirty_semantics_elements.length(), content="1")
  inspect(runtime.dirty.dirty_platform_elements.length(), content="2")
  // Dropping the flags on the way would lose accessibility content: the
  // commit after marking must still publish all three labels.
  let snapshot = runtime.cached_semantics()
  let labels = snapshot.nodes().map(node => node.label)
  assert_true(labels.contains("leaf1"))
  assert_true(labels.contains("leaf2"))
  assert_true(labels.contains("leaf3"))
  inspect(runtime.dirty.dirty_semantics_elements.length(), content="0")
  // The platform marks are still pending (nothing consumed them yet); one
  // frame settles the platform tree and leaves no queued work behind.
  ignore(runtime.build_draw_frame())
  inspect(runtime.dirty_count(), content="0")
}

///|
test "dirty marking stays one pass with thousands of dirty elements" {
  let leaf_count = 4000
  let tree = dirty_mark_column(dirty_mark_leaves(leaf_count))
  let runtime = RuntimeState::new_view(
    root=tree,
    size=@core.Size::new(width=100.0, height=600.0),
  )
  let root = runtime.element_tree.root
  // Mount dirtied semantics on every element; re-arm the platform channel the
  // way a mount frame sees it.
  root.dirty_mark_mark_platform_subtree()
  let node_count = root.dirty_mark_element_count()
  assert_eq(node_count, leaf_count + 1)
  // Every marking call visits each element exactly once. The old per-id
  // searches visited O(N) nodes per dirty id — O(N²) for this tree.
  for _ in 0..<3 {
    let visits_before = runtime.stats.dirty_mark_visit_count
    runtime.mark_current_dirty_elements()
    assert_eq(runtime.stats.dirty_mark_visit_count - visits_before, node_count)
  }
  // A mount frame keeps every element dirty in both channels until the
  // respective commits run; the queues stay deduplicated at N, not N².
  assert_eq(runtime.dirty.dirty_semantics_elements.length(), node_count)
  assert_eq(runtime.dirty.dirty_platform_elements.length(), node_count)
  assert_eq(runtime.dirty_count(), node_count)
}

///|
test "dirty marking publishes a changed deep label after a rebuild" {
  let label = Ref("before")
  let build = () => {
    let column = dirty_mark_column([
      dirty_mark_leaf(label.val),
      dirty_mark_leaf("stable"),
    ])
    column
  }
  let runtime = RuntimeState::new_view(
    root=build(),
    size=@core.Size::new(width=100.0, height=20.0),
  )
  runtime.set_root_builder(() => adapt_view_for_runtime(build(), _message => ()))
  let before = runtime.cached_semantics()
  let labels_before = before.nodes().map(node => node.label)
  assert_true(labels_before.contains("before"))
  assert_true(labels_before.contains("stable"))
  // Reconcile marks the changed leaf plus its ancestor spine; the marking
  // pass must keep that chain intact so the commit recomputes the right
  // subtree instead of replaying a stale semantics cache.
  label.val = "after"
  runtime.request_root_rebuild(reason="test model changed")
  ignore(runtime.build_draw_frame())
  let after = runtime.cached_semantics()
  let labels_after = after.nodes().map(node => node.label)
  assert_true(labels_after.contains("after"))
  assert_true(labels_after.contains("stable"))
  assert_false(labels_after.contains("before"))
  inspect(runtime.dirty_count(), content="0")
}
