///|
/// A codepoint range used by terminal double-click selection.
#derive(Eq, Debug)
pub(all) struct TermTextRange {
  start : Int32
  end : Int32
}

///|
pub extend TermTextRange with Debug::{to_repr}

///|
pub extend TermTextRange with Eq::{not_equal, equal}

///|
priv enum TermWordClass {
  TermJoinWord
  TermJoinBlank
  TermAlone
}

///|
/// Codepoints that stand alone for terminal selection: Han, kana, Hangul,
/// punctuation/symbol blocks and pictographs. This mirrors the bounded block
/// list used by MoUI text editing without making this module depend on it.
fn term_word_alone_char(ch : Char) -> Bool {
  ch
  is ('\u4E00'..<='\u9FFF'
  | '\u3400'..<='\u4DBF'
  | '\uF900'..<='\uFAFF'
  | '\u3041'..<='\u309F'
  | '\u30A0'..<='\u30FF'
  | '\uAC00'..<='\uD7A3'
  | '\u1100'..<='\u11FF'
  | '\u2010'..<='\u2027'
  | '\u202A'..<='\u205E'
  | '\u2060'..<='\u206F'
  | '\u2E00'..<='\u2E7F'
  | '\u3001'..<='\u303F'
  | '\uFE10'..<='\uFE19'
  | '\uFE30'..<='\uFE6F'
  | '\uFF01'..<='\uFF20'
  | '\uFF3B'..<='\uFF40'
  | '\uFF5B'..<='\uFF65'
  | '\u00A1'
  | '\u00A7'
  | '\u00AB'
  | '\u00AD'
  | '\u00B6'
  | '\u00B7'
  | '\u00BB'
  | '\u00BF'
  | '\u200B'..<='\u200F'
  | '\u{1F000}'..<='\u{1FAFF}')
}

///|
fn term_word_char_class(ch : Char) -> TermWordClass {
  if ch.is_whitespace() {
    TermJoinBlank
  } else if ch.is_ascii() {
    if ch.is_ascii_alphabetic() || ch.is_ascii_digit() || ch == '_' {
      TermJoinWord
    } else {
      TermAlone
    }
  } else if term_word_alone_char(ch) || ch.is_control() {
    TermAlone
  } else {
    TermJoinWord
  }
}

///|
fn term_word_classes_join(
  before : TermWordClass,
  after : TermWordClass,
) -> Bool {
  match (before, after) {
    (TermJoinWord, TermJoinWord) | (TermJoinBlank, TermJoinBlank) => true
    _ => false
  }
}

///|
/// `[start, end)` of the word run containing codepoint index `target`.
fn term_word_run_bounds(text : String, target : Int32) -> (Int32, Int32) {
  let length = text.char_length()
  let mut index : Int32 = 0
  let mut previous : TermWordClass? = None
  let mut start : Int32 = 0
  let mut end : Int32 = -1
  let mut inside = false
  for ch in text {
    let class = term_word_char_class(ch)
    let opens_run = match previous {
      None => true
      Some(previous) => !term_word_classes_join(previous, class)
    }
    if opens_run {
      if inside {
        end = index
        break
      } else {
        start = index
      }
    }
    if index == target {
      inside = true
    }
    previous = Some(class)
    index = index + 1
  }
  (start, if end < 0 { length } else { end })
}

///|
/// The word a terminal double-click selects at codepoint index `index`.
/// `index` is clamped; only empty text returns an empty range.
pub fn text_word_range_at(text : String, index : Int32) -> TermTextRange {
  let length = text.char_length()
  if length == 0 {
    return { start: 0, end: 0, }
  }
  let target = index.clamp(min=0, max=length - 1)
  let (start, end) = term_word_run_bounds(text, target)
  { start, end, }
}
