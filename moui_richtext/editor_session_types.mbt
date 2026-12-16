// Markdown document session data model (types and identity), split 2026-12-16 from a 4,351-line editor_session.mbt.

///|
#derive(Eq, Debug, ToJson)
pub(all) enum MarkdownEditReason {
  LoadDocument
  TextInput
  CommandEdit
  ReplaceEdit
  ToggleTaskEdit
  MediaEdit
}

///|
pub extend MarkdownEditReason with Debug::{to_repr}

///|
pub extend MarkdownEditReason with Eq::{not_equal, equal}

///|
pub extend MarkdownEditReason with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownEditTransaction {
  previous_source : String
  source : String
  edit_range : MarkdownSourceRange
  replacement : String
  // The text the edit removed, carried since the keystroke path (the
  // control's committed edit record) already knows it; deriving it from
  // `previous_source` would slice the whole document per keystroke.
  deleted : String
  caret : Int32
  selection : @core.TextRange?
  reason : MarkdownEditReason
}

///|
pub extend MarkdownEditTransaction with Debug::{to_repr}

///|
pub extend MarkdownEditTransaction with Eq::{not_equal, equal}

///|
pub extend MarkdownEditTransaction with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentDirtyRange {
  start_block : Int32
  end_block : Int32
  source_start : Int32
  source_end : Int32
}

///|
pub extend MarkdownDocumentDirtyRange with Debug::{to_repr}

///|
pub extend MarkdownDocumentDirtyRange with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentDirtyRange with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentBlock {
  id : Int32
  // The dirty ±1 edge re-stamps its revision in place on the shared
  // record; absolute offsets shift in place with the incremental apply
  // (shared mutable core, same contract as the text store).
  mut revision : Int32
  mut source_range : MarkdownSourceRange
  mut content_range : MarkdownSourceRange
  kind : MarkdownBlockKind
  text : String
  // Content identity of the block, only ever compared for equality. A
  // 64-bit kind tag + content hash replaces the previous kind-key:string
  // concatenation, which allocated two small strings per block — on the
  // stress fixture that was ~200k allocations per document open.
  fingerprint : UInt64
  inline_count : Int32
}

///|
pub extend MarkdownDocumentBlock with Debug::{to_repr}

///|
pub extend MarkdownDocumentBlock with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentBlock with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentLayoutBlock {
  block_id : Int32
  block_index : Int32
  revision : Int32
  top : Double
  height : Double
  source_range : MarkdownSourceRange
}

///|
pub extend MarkdownDocumentLayoutBlock with Debug::{to_repr}

///|
pub extend MarkdownDocumentLayoutBlock with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentLayoutBlock with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentBlockHeightMetric {
  // Identity re-stamps in place when a dirty edge bumps the block's
  // revision; position/offset/top fields shift with the incremental apply.
  mut block_id : Int32
  mut block_index : Int32
  mut revision : Int32
  mut source_range : MarkdownSourceRange
  mut visual_top_units : Double
  visual_height_units : Double
  mut source_top_units : Double
  source_height_units : Double
}

///|
pub extend MarkdownDocumentBlockHeightMetric with Debug::{to_repr}

///|
pub extend MarkdownDocumentBlockHeightMetric with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentBlockHeightMetric with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentHeightIndex {
  visual_content_units : Double
  source_content_units : Double
  blocks : Array[MarkdownDocumentBlockHeightMetric]
}

///|
pub extend MarkdownDocumentHeightIndex with Debug::{to_repr}

///|
pub extend MarkdownDocumentHeightIndex with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentHeightIndex with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentLayoutCache {
  revision : Int32
  width : Double
  scroll_y : Double
  viewport_height : Double
  overscan : Double
  content_height : Double
  visible_start : Int32
  visible_end : Int32
  blocks : Array[MarkdownDocumentLayoutBlock]
}

///|
pub extend MarkdownDocumentLayoutCache with Debug::{to_repr}

///|
pub extend MarkdownDocumentLayoutCache with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentLayoutCache with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentRichTextWindow {
  document : RichTextDocument
  content_height : Double
  top_padding : Double
  scroll_y : Double
  viewport_height : Double
  overscan : Double
  visible_start : Int32
  visible_end : Int32
  block_count : Int32
  rendered_block_count : Int32
  // Visual lines clipped off the top of `visible_start`'s block. The document
  // below starts at that line, and `top_padding` already accounts for the
  // height above it, so consumers place content correctly without reading
  // this. It is exposed for assertions and diagnostics.
  clip_lines : Int32
}

///|
pub extend MarkdownDocumentRichTextWindow with Debug::{to_repr}

///|
pub extend MarkdownDocumentRichTextWindow with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentRichTextWindow with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct MarkdownDocumentSession {
  // The document text: per-block segments with a lazily materialized
  // whole-source view (`source`). Edits mutate the store in place; every
  // session value derived from an edit shares it.
  text_store : MarkdownDocumentTextStore
  source_length : Int32
  source_digest : UInt64
  // Stable identity for the lifetime of one open document. Unlike
  // `source_digest`, this survives incremental edits so measured block
  // heights remain valid for blocks whose content did not change.
  document_identity : Int32
  blocks : Array[MarkdownDocumentBlock]
  editor_blocks : Array[MarkdownEditorBlock]
  line_count : Int32
  word_count : Int32
  reading_minutes : Int32
  active_heading : String
  metadata_title : String
  metadata_tags : Array[String]
  outline : Array[MarkdownEditorOutlineItem]
  revision : Int32
  parse_count : Int32
  next_block_id : Int32
  dirty_range : MarkdownDocumentDirtyRange?
  height_index : MarkdownDocumentHeightIndex
  layout_cache : MarkdownDocumentLayoutCache?
  // Presentation palette baked into rich-text blocks. Kept on the session so
  // every editor/preview call site sees the same colors without threading a
  // palette through the whole event/paint chain; the conversion cache key
  // includes its digest, so changing it re-projects blocks.
  rich_text_palette : MarkdownRichTextPalette?
  // Opt-in wiki link syntax. Kept on the session for the same reason as the
  // palette: the parse entry points are shared by every read and edit path.
  wiki_links : MarkdownWikiLinkOptions?
}

///|
pub extend MarkdownDocumentSession with Debug::{to_repr}

///|
pub extend MarkdownDocumentSession with Eq::{not_equal, equal}

///|
pub extend MarkdownDocumentSession with ToJson::{to_json}

///|
/// Process-local identity allocator for document-scoped layout caches.
let markdown_document_next_identity : Ref[Int32] = Ref(1)

///|
fn markdown_document_fresh_identity() -> Int32 {
  let identity = markdown_document_next_identity.val
  markdown_document_next_identity.val = identity + 1
  identity
}
