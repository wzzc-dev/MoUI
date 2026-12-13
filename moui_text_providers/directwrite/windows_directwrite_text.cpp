#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <dwrite.h>
#include <dwrite_2.h>
#endif

#define MOUI_NATIVE_FONT_SPEC_VERSION 1
#define MOUI_NATIVE_FONT_REGISTRATION_VERSION 1
#define MOUI_NATIVE_MEASURE_VERSION 1
#define MOUI_NATIVE_RUN_VERSION 1
#define MOUI_NATIVE_RASTER_VERSION 1
#define MOUI_DIRECTWRITE_GLYPH_PAYLOAD_VERSION 1
#define MOUI_DIRECTWRITE_GLYPH_SCALE_UNITS 1024
#define MOUI_FFI_EXPORT extern "C" MOONBIT_FFI_EXPORT

template <typename T>
struct MouiScratchPtr {
  T *value = nullptr;

  ~MouiScratchPtr() {
    free(value);
  }

  T **out() {
    free(value);
    value = nullptr;
    return &value;
  }

  T *get() const {
    return value;
  }
};

typedef struct {
  int32_t size_key;
  int32_t weight;
  int32_t style;
  int32_t family_count;
  const uint8_t *families;
  int32_t families_len;
} MouiNativeFontSpec;

typedef struct {
  int32_t family_name_len;
  int32_t data_len;
} MouiNativeFontRegistration;

static int32_t moui_read_i32_le(const uint8_t *p) {
  return (int32_t)(((uint32_t)p[0]) | ((uint32_t)p[1] << 8) |
                   ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24));
}

static void moui_write_i32_le(uint8_t *p, int32_t value) {
  uint32_t u = (uint32_t)value;
  p[0] = (uint8_t)(u & 0xffu);
  p[1] = (uint8_t)((u >> 8) & 0xffu);
  p[2] = (uint8_t)((u >> 16) & 0xffu);
  p[3] = (uint8_t)((u >> 24) & 0xffu);
}

static void moui_write_double_le(uint8_t *p, double value) {
  uint64_t u = 0;
  const uint8_t *src = (const uint8_t *)&value;
  uint8_t *dst = (uint8_t *)&u;
  for (size_t i = 0; i < sizeof(double); i++) {
    dst[i] = src[i];
  }
  for (int i = 0; i < 8; i++) {
    p[i] = (uint8_t)((u >> (8 * i)) & 0xffu);
  }
}

static uint32_t moui_hash_bytes(const uint8_t *bytes, int32_t len) {
  uint32_t hash = 2166136261u;
  for (int32_t i = 0; i < len; i++) {
    hash ^= (uint32_t)bytes[i];
    hash *= 16777619u;
  }
  return hash;
}

static int32_t moui_directwrite_scale_key(double scale_factor) {
  double scale = scale_factor > 0.0 ? scale_factor : 1.0;
  double key = scale * (double)MOUI_DIRECTWRITE_GLYPH_SCALE_UNITS;
  if (key < 1.0) {
    key = 1.0;
  }
  if (key > 2147483647.0) {
    return 2147483647;
  }
  return (int32_t)(key + 0.5);
}

static int32_t moui_windows_parse_font_spec(
  moonbit_bytes_t bytes,
  MouiNativeFontSpec *out
) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len < 20) {
    return 0;
  }
  const uint8_t *src = (const uint8_t *)bytes;
  int32_t version = moui_read_i32_le(src);
  int32_t size_key = moui_read_i32_le(src + 4);
  int32_t weight = moui_read_i32_le(src + 8);
  int32_t style = moui_read_i32_le(src + 12);
  int32_t family_count = moui_read_i32_le(src + 16);
  if (version != MOUI_NATIVE_FONT_SPEC_VERSION || size_key <= 0 ||
      (style != 0 && style != 1) || family_count <= 0) {
    return 0;
  }
  int32_t offset = 20;
  for (int32_t i = 0; i < family_count; i++) {
    if (offset > len - 4) {
      return 0;
    }
    int32_t name_len = moui_read_i32_le(src + offset);
    offset += 4;
    if (name_len <= 0 || name_len > len - offset) {
      return 0;
    }
    offset += name_len;
  }
  if (offset != len) {
    return 0;
  }
  if (out != NULL) {
    out->size_key = size_key;
    out->weight = weight;
    out->style = style;
    out->family_count = family_count;
    out->families = src + 20;
    out->families_len = len - 20;
  }
  return 1;
}

static int32_t moui_windows_parse_font_registration(
  moonbit_bytes_t bytes,
  MouiNativeFontRegistration *out
) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len < 12) {
    return 0;
  }
  const uint8_t *src = (const uint8_t *)bytes;
  int32_t version = moui_read_i32_le(src);
  int32_t family_name_len = moui_read_i32_le(src + 4);
  int32_t data_len = moui_read_i32_le(src + 8);
  if (version != MOUI_NATIVE_FONT_REGISTRATION_VERSION ||
      family_name_len <= 0 || data_len <= 0 ||
      family_name_len > len - 12 ||
      data_len > len - 12 - family_name_len ||
      len != 12 + family_name_len + data_len) {
    return 0;
  }
  if (out != NULL) {
    out->family_name_len = family_name_len;
    out->data_len = data_len;
  }
  return 1;
}

MOUI_FFI_EXPORT
int32_t moui_windows_directwrite_debug_font_spec_family_count(
  moonbit_bytes_t font_spec
) {
  MouiNativeFontSpec spec = {};
  if (!moui_windows_parse_font_spec(font_spec, &spec)) {
    return -1;
  }
  return spec.family_count;
}

MOUI_FFI_EXPORT
int32_t moui_windows_directwrite_debug_font_registration_data_len(
  moonbit_bytes_t payload
) {
  MouiNativeFontRegistration registration = {};
  if (!moui_windows_parse_font_registration(payload, &registration)) {
    return -1;
  }
  return registration.data_len;
}

MOUI_FFI_EXPORT
int32_t moui_windows_directwrite_debug_font_spec_protocol_version(void) {
  return MOUI_NATIVE_FONT_SPEC_VERSION;
}

MOUI_FFI_EXPORT
int32_t moui_windows_directwrite_debug_font_registration_protocol_version(void) {
  return MOUI_NATIVE_FONT_REGISTRATION_VERSION;
}

#if defined(_WIN32)

template <typename T>
class MouiComPtr {
 public:
  MouiComPtr() = default;
  ~MouiComPtr() {
    reset();
  }

  MouiComPtr(const MouiComPtr &) = delete;
  MouiComPtr &operator=(const MouiComPtr &) = delete;

  T *get() const {
    return value_;
  }

  T *operator->() const {
    return value_;
  }

  T **put() {
    reset();
    return &value_;
  }

  T *detach() {
    T *value = value_;
    value_ = nullptr;
    return value;
  }

  void attach(T *value) {
    reset();
    value_ = value;
  }

  void reset() {
    if (value_ != nullptr) {
      value_->Release();
      value_ = nullptr;
    }
  }

 private:
  T *value_ = nullptr;
};

struct MouiDWriteLibrary {
  HMODULE handle = nullptr;

  ~MouiDWriteLibrary() {
    if (handle != nullptr) {
      FreeLibrary(handle);
    }
  }
};

typedef HRESULT (WINAPI *MouiDWriteCreateFactoryFn)(
  DWRITE_FACTORY_TYPE factory_type,
  REFIID iid,
  IUnknown **factory
);

// A local copy of IID_IDWriteFactory keeps the runtime-loaded factory free of
// a dwrite.lib/uuid.lib link dependency.
static const GUID moui_windows_iid_idwrite_factory = {
  0xb859ee5a,
  0xd838,
  0x4b5b,
  { 0xa2, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48 }
};

static const GUID moui_windows_iid_idwrite_font_face2 = {
  0xd8b768ff,
  0x64bc,
  0x4e66,
  { 0x98, 0x2b, 0xec, 0x8e, 0x87, 0xf6, 0x93, 0xf7 }
};

static int32_t moui_windows_is_color_font(IDWriteFontFace *face) {
  if (face == nullptr) {
    return 0;
  }
  MouiComPtr<IDWriteFontFace2> face2;
  HRESULT hr = face->QueryInterface(
    moui_windows_iid_idwrite_font_face2,
    reinterpret_cast<void **>(face2.put())
  );
  if (FAILED(hr) || face2.get() == nullptr) {
    return 0;
  }
  return face2->IsColorFont() ? 1 : 0;
}

static int32_t moui_windows_utf32_to_utf16(
  moonbit_bytes_t utf32,
  WCHAR **out_text,
  uint32_t *out_len,
  uint32_t **out_scalar_starts,
  int32_t *out_char_count
) {
  int32_t byte_len = (int32_t)Moonbit_array_length(utf32);
  if (byte_len < 0 || (byte_len % 4) != 0) {
    return 0;
  }
  int32_t char_count = byte_len / 4;
  const uint8_t *src = (const uint8_t *)utf32;
  uint32_t utf16_len = 0;
  for (int32_t i = 0; i < char_count; i++) {
    uint32_t codepoint = ((uint32_t)src[i * 4]) |
                         ((uint32_t)src[i * 4 + 1] << 8) |
                         ((uint32_t)src[i * 4 + 2] << 16) |
                         ((uint32_t)src[i * 4 + 3] << 24);
    if (codepoint > 0x10ffffu ||
        (codepoint >= 0xd800u && codepoint <= 0xdfffu)) {
      return 0;
    }
    utf16_len += codepoint > 0xffffu ? 2u : 1u;
  }
  uint32_t *starts =
    (uint32_t *)calloc((size_t)char_count + 1u, sizeof(uint32_t));
  WCHAR *text = (WCHAR *)calloc((size_t)utf16_len + 1u, sizeof(WCHAR));
  if (starts == NULL || text == NULL) {
    free(starts);
    free(text);
    return 0;
  }
  uint32_t offset = 0;
  for (int32_t i = 0; i < char_count; i++) {
    uint32_t codepoint = ((uint32_t)src[i * 4]) |
                         ((uint32_t)src[i * 4 + 1] << 8) |
                         ((uint32_t)src[i * 4 + 2] << 16) |
                         ((uint32_t)src[i * 4 + 3] << 24);
    starts[i] = offset;
    if (codepoint <= 0xffffu) {
      text[offset++] = (WCHAR)codepoint;
    } else {
      codepoint -= 0x10000u;
      text[offset++] = (WCHAR)(0xd800u + (codepoint >> 10));
      text[offset++] = (WCHAR)(0xdc00u + (codepoint & 0x3ffu));
    }
  }
  starts[char_count] = offset;
  *out_text = text;
  *out_len = utf16_len;
  *out_scalar_starts = starts;
  *out_char_count = char_count;
  return 1;
}

static int32_t moui_windows_name_equals(
  const uint8_t *name,
  int32_t name_len,
  const char *candidate
) {
  int32_t index = 0;
  while (candidate[index] != '\0') {
    if (index >= name_len ||
        name[index] != (uint8_t)candidate[index]) {
      return 0;
    }
    index++;
  }
  return index == name_len;
}

static const WCHAR *moui_windows_family_alias(
  const uint8_t *name,
  int32_t name_len
) {
  if (moui_windows_name_equals(name, name_len, "system-ui") ||
      moui_windows_name_equals(name, name_len, "ui-sans-serif") ||
      moui_windows_name_equals(name, name_len, "sans-serif")) {
    return L"Segoe UI";
  }
  if (moui_windows_name_equals(name, name_len, "ui-serif") ||
      moui_windows_name_equals(name, name_len, "serif")) {
    return L"Times New Roman";
  }
  if (moui_windows_name_equals(name, name_len, "ui-monospace") ||
      moui_windows_name_equals(name, name_len, "monospace")) {
    return L"Consolas";
  }
  if (moui_windows_name_equals(name, name_len, "emoji")) {
    return L"Segoe UI Emoji";
  }
  if (moui_windows_name_equals(name, name_len, "math")) {
    return L"Cambria Math";
  }
  if (moui_windows_name_equals(name, name_len, "fangsong")) {
    return L"FangSong";
  }
  return NULL;
}

static WCHAR *moui_windows_utf8_name_to_wide(
  const uint8_t *name,
  int32_t name_len
) {
  if (name_len <= 0) {
    return NULL;
  }
  int wide_len = MultiByteToWideChar(
    CP_UTF8,
    MB_ERR_INVALID_CHARS,
    (const char *)name,
    name_len,
    NULL,
    0
  );
  if (wide_len <= 0) {
    return NULL;
  }
  WCHAR *wide = (WCHAR *)malloc(((size_t)wide_len + 1u) * sizeof(WCHAR));
  if (wide == NULL) {
    return NULL;
  }
  if (MultiByteToWideChar(
        CP_UTF8,
        MB_ERR_INVALID_CHARS,
        (const char *)name,
        name_len,
        wide,
        wide_len
      ) != wide_len) {
    free(wide);
    return NULL;
  }
  wide[wide_len] = 0;
  return wide;
}

static uint8_t *moui_windows_wide_name_to_utf8(
  const WCHAR *name,
  int32_t *out_len
) {
  *out_len = 0;
  if (name == nullptr) {
    return NULL;
  }
  int wide_len = 0;
  while (name[wide_len] != 0) {
    wide_len++;
  }
  if (wide_len <= 0) {
    return NULL;
  }
  int utf8_len = WideCharToMultiByte(
    CP_UTF8,
    0,
    name,
    wide_len,
    NULL,
    0,
    NULL,
    NULL
  );
  if (utf8_len <= 0) {
    return NULL;
  }
  uint8_t *utf8 = (uint8_t *)malloc((size_t)utf8_len);
  if (utf8 == NULL) {
    return NULL;
  }
  if (WideCharToMultiByte(
        CP_UTF8,
        0,
        name,
        wide_len,
        (char *)utf8,
        utf8_len,
        NULL,
        NULL
      ) != utf8_len) {
    free(utf8);
    return NULL;
  }
  *out_len = (int32_t)utf8_len;
  return utf8;
}

static uint8_t *moui_windows_copy_bytes(
  const uint8_t *bytes,
  int32_t len
) {
  if (bytes == nullptr || len <= 0) {
    return NULL;
  }
  uint8_t *copy = (uint8_t *)malloc((size_t)len);
  if (copy == NULL) {
    return NULL;
  }
  for (int32_t i = 0; i < len; i++) {
    copy[i] = bytes[i];
  }
  return copy;
}

static DWRITE_FONT_WEIGHT moui_windows_weight(int32_t weight) {
  if (weight < 1) {
    return (DWRITE_FONT_WEIGHT)1;
  }
  if (weight > 999) {
    return (DWRITE_FONT_WEIGHT)999;
  }
  return (DWRITE_FONT_WEIGHT)weight;
}

static DWRITE_FONT_STYLE moui_windows_style(int32_t style) {
  return style == 1 ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL;
}

static HRESULT moui_windows_resolve_font(
  IDWriteFactory *factory,
  IDWriteFontCollection *collection,
  const MouiNativeFontSpec *spec,
  IDWriteTextFormat **out_format,
  IDWriteFont **out_font,
  IDWriteFontFace **out_face,
  uint8_t **out_family_name,
  int32_t *out_family_name_len
) {
  DWRITE_FONT_WEIGHT weight = moui_windows_weight(spec->weight);
  DWRITE_FONT_STYLE style = moui_windows_style(spec->style);
  float em_size = (float)((double)spec->size_key / 64.0);
  int32_t offset = 0;
  for (int32_t i = 0; i < spec->family_count; i++) {
    if (offset > spec->families_len - 4) {
      return E_INVALIDARG;
    }
    int32_t name_len = moui_read_i32_le(spec->families + offset);
    offset += 4;
    const uint8_t *name = spec->families + offset;
    offset += name_len;

    const WCHAR *alias = moui_windows_family_alias(name, name_len);
    MouiScratchPtr<WCHAR> owned_name;
    if (alias == nullptr) {
      owned_name.value = moui_windows_utf8_name_to_wide(name, name_len);
    }
    const WCHAR *family_name =
      alias != nullptr ? alias : owned_name.get();
    if (family_name == NULL) {
      continue;
    }

    UINT32 family_index = 0;
    BOOL exists = FALSE;
    HRESULT hr = collection->FindFamilyName(
      family_name,
      &family_index,
      &exists
    );
    if (FAILED(hr) || !exists) {
      continue;
    }

    MouiComPtr<IDWriteFontFamily> family;
    MouiComPtr<IDWriteFont> font;
    MouiComPtr<IDWriteFontFace> face;
    MouiComPtr<IDWriteTextFormat> format;
    hr = collection->GetFontFamily(family_index, family.put());
    if (SUCCEEDED(hr) && family.get() != nullptr) {
      hr = family->GetFirstMatchingFont(
        weight,
        DWRITE_FONT_STRETCH_NORMAL,
        style,
        font.put()
      );
    }
    if (SUCCEEDED(hr) && font.get() != nullptr) {
      hr = font->CreateFontFace(face.put());
    }
    if (SUCCEEDED(hr) && face.get() != nullptr) {
      hr = factory->CreateTextFormat(
        family_name,
        collection,
        weight,
        style,
        DWRITE_FONT_STRETCH_NORMAL,
        em_size,
        L"en-us",
        format.put()
      );
    }
    if (SUCCEEDED(hr) &&
        font.get() != nullptr &&
        face.get() != nullptr &&
        format.get() != nullptr) {
      if (out_family_name != nullptr && out_family_name_len != nullptr) {
        if (alias != nullptr) {
          *out_family_name = moui_windows_wide_name_to_utf8(
            alias,
            out_family_name_len
          );
        } else {
          *out_family_name = moui_windows_copy_bytes(name, name_len);
          *out_family_name_len = name_len;
        }
        if (*out_family_name == nullptr || *out_family_name_len <= 0) {
          return E_OUTOFMEMORY;
        }
      } else {
        if (out_family_name != nullptr) {
          *out_family_name = nullptr;
        }
        if (out_family_name_len != nullptr) {
          *out_family_name_len = 0;
        }
      }
      *out_format = format.detach();
      *out_font = font.detach();
      *out_face = face.detach();
      return S_OK;
    }
  }
  return E_FAIL;
}

static int32_t moui_windows_fill_measure_carets(
  const uint32_t *scalar_starts,
  int32_t char_count,
  const DWRITE_CLUSTER_METRICS *clusters,
  uint32_t cluster_count,
  double *carets
) {
  if (char_count == 0) {
    carets[0] = 0.0;
    return 1;
  }
  if (clusters == NULL || cluster_count == 0) {
    return 0;
  }
  uint32_t cluster_index = 0;
  uint32_t cluster_end = clusters[0].length;
  double before = 0.0;
  double width = clusters[0].width > 0.0f ? (double)clusters[0].width : 0.0;
  for (int32_t i = 0; i <= char_count; i++) {
    uint32_t position = scalar_starts[i];
    while (cluster_index < cluster_count && position > cluster_end) {
      before += width;
      cluster_index++;
      if (cluster_index < cluster_count) {
        cluster_end += clusters[cluster_index].length;
        width = clusters[cluster_index].width > 0.0f
          ? (double)clusters[cluster_index].width
          : 0.0;
      }
    }
    if (cluster_index >= cluster_count) {
      carets[i] = before;
    } else if (position == cluster_end) {
      carets[i] = before + width;
    } else {
      carets[i] = before;
    }
  }
  return 1;
}

static void moui_windows_font_line_metrics(
  IDWriteFontFace *face,
  float em_size,
  double *height,
  double *baseline
) {
  DWRITE_FONT_METRICS metrics = {};
  face->GetMetrics(&metrics);
  if (metrics.designUnitsPerEm == 0) {
    return;
  }
  double scale = (double)em_size / (double)metrics.designUnitsPerEm;
  double ascent = (double)metrics.ascent * scale;
  double descent = (double)metrics.descent * scale;
  double gap = metrics.lineGap > 0 ? (double)metrics.lineGap * scale : 0.0;
  if (ascent + descent + gap > 0.0) {
    *height = ascent + descent + gap;
    *baseline = ascent;
  }
}

struct MouiDWriteScriptRun {
  UINT32 text_start;
  UINT32 text_length;
  DWRITE_SCRIPT_ANALYSIS script;
};

struct MouiDWritePlacement {
  double x;
  double y;
  UINT16 glyph_id;
};

struct MouiDWritePlacementArray {
  MouiDWritePlacement *items = nullptr;
  int32_t length = 0;
  int32_t capacity = 0;

  ~MouiDWritePlacementArray() {
    free(items);
  }

  int32_t push(MouiDWritePlacement placement) {
    if (length >= capacity) {
      int32_t next_capacity = capacity == 0 ? 16 : capacity * 2;
      if (next_capacity < capacity ||
          next_capacity > INT32_MAX / (int32_t)sizeof(MouiDWritePlacement)) {
        return 0;
      }
      MouiDWritePlacement *next = (MouiDWritePlacement *)realloc(
        items,
        (size_t)next_capacity * sizeof(MouiDWritePlacement)
      );
      if (next == nullptr) {
        return 0;
      }
      items = next;
      capacity = next_capacity;
    }
    items[length++] = placement;
    return 1;
  }
};

class MouiDWriteAnalysis
  : public IDWriteTextAnalysisSource,
    public IDWriteTextAnalysisSink {
 public:
  MouiDWriteAnalysis(
    const WCHAR *text,
    UINT32 text_length,
    MouiDWriteScriptRun *runs,
    UINT32 run_capacity
  ) : text_(text),
      text_length_(text_length),
      runs_(runs),
      run_capacity_(run_capacity),
      run_count_(0),
      has_rtl_(false),
      failed_(false) {}

  STDMETHODIMP QueryInterface(REFIID iid, void **object) {
    if (object == nullptr) {
      return E_POINTER;
    }
    if (iid == __uuidof(IDWriteTextAnalysisSource) ||
        iid == __uuidof(IUnknown)) {
      *object = static_cast<IDWriteTextAnalysisSource *>(this);
      AddRef();
      return S_OK;
    }
    if (iid == __uuidof(IDWriteTextAnalysisSink)) {
      *object = static_cast<IDWriteTextAnalysisSink *>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  STDMETHODIMP_(ULONG) AddRef() {
    return 1;
  }

  STDMETHODIMP_(ULONG) Release() {
    return 1;
  }

  STDMETHODIMP GetTextAtPosition(
    UINT32 text_position,
    const WCHAR **text_string,
    UINT32 *text_length
  ) {
    if (text_string == nullptr || text_length == nullptr) {
      return E_POINTER;
    }
    if (text_ == nullptr || text_position >= text_length_) {
      *text_string = nullptr;
      *text_length = 0;
      return S_OK;
    }
    *text_string = text_ + text_position;
    *text_length = text_length_ - text_position;
    return S_OK;
  }

  STDMETHODIMP GetTextBeforePosition(
    UINT32 text_position,
    const WCHAR **text_string,
    UINT32 *text_length
  ) {
    if (text_string == nullptr || text_length == nullptr) {
      return E_POINTER;
    }
    if (text_ == nullptr || text_position == 0) {
      *text_string = nullptr;
      *text_length = 0;
      return S_OK;
    }
    if (text_position > text_length_) {
      text_position = text_length_;
    }
    *text_string = text_;
    *text_length = text_position;
    return S_OK;
  }

  STDMETHODIMP_(DWRITE_READING_DIRECTION) GetParagraphReadingDirection() {
    return DWRITE_READING_DIRECTION_LEFT_TO_RIGHT;
  }

  STDMETHODIMP GetLocaleName(
    UINT32 text_position,
    UINT32 *text_length,
    const WCHAR **locale_name
  ) {
    if (text_length == nullptr || locale_name == nullptr) {
      return E_POINTER;
    }
    if (text_position >= text_length_) {
      *text_length = 0;
      *locale_name = nullptr;
      return S_OK;
    }
    *text_length = text_length_ - text_position;
    *locale_name = L"en-us";
    return S_OK;
  }

  STDMETHODIMP GetNumberSubstitution(
    UINT32 text_position,
    UINT32 *text_length,
    IDWriteNumberSubstitution **number_substitution
  ) {
    if (text_length == nullptr || number_substitution == nullptr) {
      return E_POINTER;
    }
    if (text_position >= text_length_) {
      *text_length = 0;
    } else {
      *text_length = text_length_ - text_position;
    }
    *number_substitution = nullptr;
    return S_OK;
  }

  STDMETHODIMP SetScriptAnalysis(
    UINT32 text_position,
    UINT32 text_length,
    const DWRITE_SCRIPT_ANALYSIS *script_analysis
  ) {
    if (script_analysis == nullptr ||
        text_position > text_length_ ||
        text_length > text_length_ - text_position) {
      failed_ = true;
      return S_OK;
    }
    if (text_length == 0) {
      return S_OK;
    }
    if (run_count_ >= run_capacity_) {
      failed_ = true;
      return S_OK;
    }
    runs_[run_count_].text_start = text_position;
    runs_[run_count_].text_length = text_length;
    runs_[run_count_].script = *script_analysis;
    run_count_++;
    return S_OK;
  }

  STDMETHODIMP SetLineBreakpoints(
    UINT32 text_position,
    UINT32 text_length,
    const DWRITE_LINE_BREAKPOINT *line_breakpoints
  ) {
    (void)text_position;
    (void)text_length;
    (void)line_breakpoints;
    return S_OK;
  }

  STDMETHODIMP SetBidiLevel(
    UINT32 text_position,
    UINT32 text_length,
    UINT8 explicit_level,
    UINT8 resolved_level
  ) {
    (void)explicit_level;
    if (text_position > text_length_ ||
        text_length > text_length_ - text_position) {
      failed_ = true;
      return S_OK;
    }
    if ((resolved_level & 1u) != 0u) {
      has_rtl_ = true;
    }
    return S_OK;
  }

  STDMETHODIMP SetNumberSubstitution(
    UINT32 text_position,
    UINT32 text_length,
    IDWriteNumberSubstitution *number_substitution
  ) {
    (void)text_position;
    (void)text_length;
    (void)number_substitution;
    return S_OK;
  }

  UINT32 run_count() const {
    return run_count_;
  }

  bool has_rtl() const {
    return has_rtl_;
  }

  bool failed() const {
    return failed_;
  }

 private:
  const WCHAR *text_;
  UINT32 text_length_;
  MouiDWriteScriptRun *runs_;
  UINT32 run_capacity_;
  UINT32 run_count_;
  bool has_rtl_;
  bool failed_;
};

static int32_t moui_windows_create_glyph_analysis(
  IDWriteFactory *factory,
  IDWriteFontFace *face,
  UINT16 glyph_id,
  float em_size,
  IDWriteGlyphRunAnalysis **out_analysis
) {
  if (factory == nullptr || face == nullptr || out_analysis == nullptr) {
    return 0;
  }
  DWRITE_GLYPH_RUN run = {};
  run.fontFace = face;
  run.fontEmSize = em_size;
  run.glyphCount = 1;
  run.glyphIndices = &glyph_id;
  run.isSideways = FALSE;
  run.bidiLevel = 0;
  MouiComPtr<IDWriteGlyphRunAnalysis> analysis;
  HRESULT hr = factory->CreateGlyphRunAnalysis(
    &run,
    1.0f,
    nullptr,
    DWRITE_RENDERING_MODE_NATURAL,
    DWRITE_MEASURING_MODE_NATURAL,
    0.0f,
    0.0f,
    analysis.put()
  );
  if (FAILED(hr) || analysis.get() == nullptr) {
    return 0;
  }
  *out_analysis = analysis.detach();
  return 1;
}

static int32_t moui_windows_glyph_has_visible_alpha(
  IDWriteFactory *factory,
  IDWriteFontFace *face,
  UINT16 glyph_id,
  float em_size
) {
  MouiComPtr<IDWriteGlyphRunAnalysis> analysis;
  if (!moui_windows_create_glyph_analysis(
        factory,
        face,
        glyph_id,
        em_size,
        analysis.put()
      )) {
    return -1;
  }
  RECT bounds = {};
  HRESULT hr = analysis->GetAlphaTextureBounds(
    DWRITE_TEXTURE_CLEARTYPE_3x1,
    &bounds
  );
  if (FAILED(hr)) {
    return -1;
  }
  return bounds.right > bounds.left && bounds.bottom > bounds.top ? 1 : 0;
}

static int32_t moui_windows_shape_script_run(
  IDWriteFactory *factory,
  IDWriteTextAnalyzer *analyzer,
  IDWriteFontFace *face,
  const WCHAR *text,
  UINT32 utf16_len,
  const MouiDWriteScriptRun *script_run,
  double scale,
  double *cursor,
  float em_size,
  MouiDWritePlacementArray *placements
) {
  if (factory == nullptr ||
      analyzer == nullptr ||
      face == nullptr ||
      script_run == nullptr ||
      cursor == nullptr ||
      placements == nullptr ||
      script_run->text_length == 0) {
    return 1;
  }
  if (script_run->text_start > utf16_len ||
      script_run->text_length > utf16_len - script_run->text_start) {
    return 0;
  }

  UINT32 max_glyph_count =
    script_run->text_length > (UINT32_MAX - 16u) / 3u
      ? UINT32_MAX
      : script_run->text_length * 3u + 16u;
  if (max_glyph_count < 16u) {
    max_glyph_count = 16u;
  }

  for (int32_t attempt = 0; attempt < 5; attempt++) {
    UINT16 *cluster_map = (UINT16 *)calloc(
      (size_t)script_run->text_length,
      sizeof(UINT16)
    );
    DWRITE_SHAPING_TEXT_PROPERTIES *text_props =
      (DWRITE_SHAPING_TEXT_PROPERTIES *)calloc(
        (size_t)script_run->text_length,
        sizeof(DWRITE_SHAPING_TEXT_PROPERTIES)
      );
    DWRITE_SHAPING_GLYPH_PROPERTIES *glyph_props =
      (DWRITE_SHAPING_GLYPH_PROPERTIES *)calloc(
        (size_t)max_glyph_count,
        sizeof(DWRITE_SHAPING_GLYPH_PROPERTIES)
      );
    UINT16 *glyph_indices = (UINT16 *)calloc(
      (size_t)max_glyph_count,
      sizeof(UINT16)
    );
    FLOAT *advances = (FLOAT *)calloc(
      (size_t)max_glyph_count,
      sizeof(FLOAT)
    );
    DWRITE_GLYPH_OFFSET *offsets = (DWRITE_GLYPH_OFFSET *)calloc(
      (size_t)max_glyph_count,
      sizeof(DWRITE_GLYPH_OFFSET)
    );
    if (cluster_map == nullptr ||
        text_props == nullptr ||
        glyph_props == nullptr ||
        glyph_indices == nullptr ||
        advances == nullptr ||
        offsets == nullptr) {
      free(cluster_map);
      free(text_props);
      free(glyph_props);
      free(glyph_indices);
      free(advances);
      free(offsets);
      return 0;
    }

    UINT32 actual_glyph_count = 0;
    HRESULT hr = analyzer->GetGlyphs(
      text + script_run->text_start,
      script_run->text_length,
      face,
      FALSE,
      FALSE,
      &script_run->script,
      L"en-us",
      nullptr,
      nullptr,
      nullptr,
      0,
      max_glyph_count,
      cluster_map,
      text_props,
      glyph_indices,
      glyph_props,
      &actual_glyph_count
    );
    if (hr == E_NOT_SUFFICIENT_BUFFER) {
      free(cluster_map);
      free(text_props);
      free(glyph_props);
      free(glyph_indices);
      free(advances);
      free(offsets);
      if (max_glyph_count > UINT32_MAX / 2u) {
        return 0;
      }
      max_glyph_count *= 2u;
      continue;
    }
    if (FAILED(hr)) {
      free(cluster_map);
      free(text_props);
      free(glyph_props);
      free(glyph_indices);
      free(advances);
      free(offsets);
      return 0;
    }

    hr = analyzer->GetGlyphPlacements(
      text + script_run->text_start,
      cluster_map,
      text_props,
      script_run->text_length,
      glyph_indices,
      glyph_props,
      actual_glyph_count,
      face,
      em_size,
      FALSE,
      FALSE,
      &script_run->script,
      L"en-us",
      nullptr,
      nullptr,
      0,
      advances,
      offsets
    );
    if (FAILED(hr)) {
      free(cluster_map);
      free(text_props);
      free(glyph_props);
      free(glyph_indices);
      free(advances);
      free(offsets);
      return 0;
    }

    for (UINT32 i = 0; i < actual_glyph_count; i++) {
      UINT16 glyph_id = glyph_indices[i];
      if (glyph_id == 0 || advances[i] < 0.0f) {
        free(cluster_map);
        free(text_props);
        free(glyph_props);
        free(glyph_indices);
        free(advances);
        free(offsets);
        return 0;
      }
      double glyph_x = *cursor + (double)offsets[i].advanceOffset;
      double glyph_y = -(double)offsets[i].ascenderOffset;
      *cursor += (double)advances[i];
      int32_t visible = moui_windows_glyph_has_visible_alpha(
        factory,
        face,
        glyph_id,
        em_size
      );
      if (visible < 0) {
        free(cluster_map);
        free(text_props);
        free(glyph_props);
        free(glyph_indices);
        free(advances);
        free(offsets);
        return 0;
      }
      if (visible > 0) {
        MouiDWritePlacement placement = {};
        placement.x = glyph_x / scale;
        placement.y = glyph_y / scale;
        placement.glyph_id = glyph_id;
        if (!placements->push(placement)) {
          free(cluster_map);
          free(text_props);
          free(glyph_props);
          free(glyph_indices);
          free(advances);
          free(offsets);
          return 0;
        }
      }
    }

    free(cluster_map);
    free(text_props);
    free(glyph_props);
    free(glyph_indices);
    free(advances);
    free(offsets);
    return 1;
  }
  return 0;
}

MOUI_FFI_EXPORT
moonbit_bytes_t moui_windows_directwrite_measure_utf32(
  moonbit_bytes_t utf32,
  moonbit_bytes_t font_spec,
  int32_t direction
) {
  moonbit_bytes_t empty = moonbit_make_bytes(0, 0);
  MouiNativeFontSpec spec = {};
  if (!moui_windows_parse_font_spec(font_spec, &spec)) {
    return empty;
  }
  if (direction != 0 && direction != 1) {
    return empty;
  }

  MouiDWriteLibrary dwrite_module;
  MouiScratchPtr<WCHAR> utf16;
  MouiScratchPtr<uint32_t> scalar_starts;
  uint32_t utf16_len = 0;
  int32_t char_count = 0;
  if (!moui_windows_utf32_to_utf16(
        utf32,
        utf16.out(),
        &utf16_len,
        scalar_starts.out(),
        &char_count
      )) {
    return empty;
  }
  if (char_count > (INT32_MAX - 24) / 8 - 1) {
    return empty;
  }

  dwrite_module.handle = LoadLibraryW(L"dwrite.dll");
  if (dwrite_module.handle == nullptr) {
    return empty;
  }
  MouiDWriteCreateFactoryFn create_factory =
    reinterpret_cast<MouiDWriteCreateFactoryFn>(
      GetProcAddress(dwrite_module.handle, "DWriteCreateFactory")
    );
  if (create_factory == nullptr) {
    return empty;
  }

  MouiComPtr<IDWriteFactory> factory;
  MouiComPtr<IDWriteFontCollection> collection;
  MouiComPtr<IDWriteTextFormat> format;
  MouiComPtr<IDWriteFont> font;
  MouiComPtr<IDWriteFontFace> face;
  MouiComPtr<IDWriteTextLayout> layout;
  MouiScratchPtr<DWRITE_CLUSTER_METRICS> clusters;
  MouiScratchPtr<double> carets;

  HRESULT hr = create_factory(
    DWRITE_FACTORY_TYPE_SHARED,
    moui_windows_iid_idwrite_factory,
    reinterpret_cast<IUnknown **>(factory.put())
  );
  if (FAILED(hr) || factory.get() == nullptr) {
    return empty;
  }
  hr = factory->GetSystemFontCollection(collection.put(), FALSE);
  if (FAILED(hr) || collection.get() == nullptr) {
    return empty;
  }

  IDWriteTextFormat *raw_format = nullptr;
  IDWriteFont *raw_font = nullptr;
  IDWriteFontFace *raw_face = nullptr;
  hr = moui_windows_resolve_font(
    factory.get(),
    collection.get(),
    &spec,
    &raw_format,
    &raw_font,
    &raw_face,
    nullptr,
    nullptr
  );
  if (FAILED(hr) ||
      raw_format == nullptr ||
      raw_font == nullptr ||
      raw_face == nullptr) {
    return empty;
  }
  format.attach(raw_format);
  font.attach(raw_font);
  face.attach(raw_face);

  hr = format->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
  if (FAILED(hr)) {
    return empty;
  }
  hr = format->SetReadingDirection(
    direction == 1
      ? DWRITE_READING_DIRECTION_RIGHT_TO_LEFT
      : DWRITE_READING_DIRECTION_LEFT_TO_RIGHT
  );
  if (FAILED(hr)) {
    return empty;
  }
  hr = factory->CreateTextLayout(
    utf16.get(),
    utf16_len,
    format.get(),
    1.0e9f,
    1.0e9f,
    layout.put()
  );
  if (FAILED(hr) || layout.get() == nullptr) {
    return empty;
  }

  DWRITE_LINE_METRICS line_metrics = {};
  UINT32 line_count = 0;
  double height = 0.0;
  double baseline = 0.0;
  hr = layout->GetLineMetrics(&line_metrics, 1, &line_count);
  if (SUCCEEDED(hr) && line_count > 0) {
    height = (double)line_metrics.height;
    baseline = (double)line_metrics.baseline;
  }
  if (height <= 0.0 || baseline <= 0.0) {
    double face_height = 0.0;
    double face_baseline = 0.0;
    moui_windows_font_line_metrics(
      face.get(),
      (float)((double)spec.size_key / 64.0),
      &face_height,
      &face_baseline
    );
    if (face_height > 0.0 && face_baseline > 0.0) {
      height = face_height;
      baseline = face_baseline;
    }
  }
  if (height <= 0.0) {
    height = (double)spec.size_key / 64.0 * 1.25;
  }
  if (baseline <= 0.0) {
    baseline = (double)spec.size_key / 64.0 * 0.8;
  }
  if (baseline > height) {
    baseline = height;
  }
  if (height <= 0.0 || baseline <= 0.0) {
    return empty;
  }

  UINT32 cluster_count = 0;
  if (char_count > 0) {
    hr = layout->GetClusterMetrics(nullptr, 0, &cluster_count);
    if (FAILED(hr) && hr != E_NOT_SUFFICIENT_BUFFER) {
      return empty;
    }
    if (cluster_count == 0) {
      return empty;
    }
    clusters.value = static_cast<DWRITE_CLUSTER_METRICS *>(
      calloc((size_t)cluster_count, sizeof(DWRITE_CLUSTER_METRICS))
    );
    if (clusters.get() == nullptr) {
      return empty;
    }
    UINT32 actual_count = 0;
    hr = layout->GetClusterMetrics(
      clusters.get(),
      cluster_count,
      &actual_count
    );
    if (FAILED(hr) || actual_count != cluster_count) {
      return empty;
    }
    uint32_t covered = 0;
    for (uint32_t i = 0; i < cluster_count; i++) {
      covered += clusters.get()[i].length;
    }
    if (covered != utf16_len) {
      return empty;
    }
  }

  carets.value = static_cast<double *>(
    calloc((size_t)char_count + 1u, sizeof(double))
  );
  if (carets.get() == nullptr) {
    return empty;
  }
  if (!moui_windows_fill_measure_carets(
        scalar_starts.get(),
        char_count,
        clusters.get(),
        cluster_count,
        carets.get()
      )) {
    return empty;
  }

  int32_t out_len = 24 + (char_count + 1) * 8;
  moonbit_bytes_t out = moonbit_make_bytes(out_len, 0);
  uint8_t *dst = out;
  moui_write_i32_le(dst, char_count);
  moui_write_i32_le(dst + 4, MOUI_NATIVE_MEASURE_VERSION);
  moui_write_double_le(dst + 8, height);
  moui_write_double_le(dst + 16, baseline);
  for (int32_t i = 0; i <= char_count; i++) {
    moui_write_double_le(dst + 24 + i * 8, carets.get()[i]);
  }
  return out;
}

static int32_t moui_windows_open_dwrite(
  MouiDWriteLibrary *library,
  MouiComPtr<IDWriteFactory> *factory,
  MouiComPtr<IDWriteFontCollection> *collection
) {
  if (library == nullptr || factory == nullptr || collection == nullptr) {
    return 0;
  }
  library->handle = LoadLibraryW(L"dwrite.dll");
  if (library->handle == nullptr) {
    return 0;
  }
  MouiDWriteCreateFactoryFn create_factory =
    reinterpret_cast<MouiDWriteCreateFactoryFn>(
      GetProcAddress(library->handle, "DWriteCreateFactory")
    );
  if (create_factory == nullptr) {
    return 0;
  }
  HRESULT hr = create_factory(
    DWRITE_FACTORY_TYPE_SHARED,
    moui_windows_iid_idwrite_factory,
    reinterpret_cast<IUnknown **>(factory->put())
  );
  if (FAILED(hr) || factory->get() == nullptr) {
    return 0;
  }
  hr = factory->get()->GetSystemFontCollection(collection->put(), FALSE);
  if (FAILED(hr) || collection->get() == nullptr) {
    return 0;
  }
  return 1;
}

static int32_t moui_windows_validate_single_line(
  const WCHAR *text,
  UINT32 text_length
) {
  if (text == nullptr && text_length != 0) {
    return 0;
  }
  for (UINT32 i = 0; i < text_length; i++) {
    WCHAR code_unit = text[i];
    if (code_unit == 0x0009u ||
        code_unit == 0x000au ||
        code_unit == 0x000bu ||
        code_unit == 0x000cu ||
        code_unit == 0x000du ||
        code_unit == 0x2028u ||
        code_unit == 0x2029u) {
      return 0;
    }
  }
  return 1;
}

static int32_t moui_windows_build_glyph_key(
  char *out,
  int32_t out_capacity,
  const uint8_t *family,
  int32_t family_len,
  UINT16 glyph_id,
  const MouiNativeFontSpec *spec,
  int32_t scale_key
) {
  if (out == nullptr || out_capacity <= 0 || spec == nullptr) {
    return 0;
  }
  uint32_t family_hash = moui_hash_bytes(family, family_len);
  int key_len = snprintf(
    out,
    (size_t)out_capacity,
    "directwrite:1:%08x:%u:%d:%d:%d:%d",
    (unsigned int)family_hash,
    (unsigned int)glyph_id,
    spec->size_key,
    spec->weight,
    spec->style,
    scale_key
  );
  return key_len > 0 && key_len < out_capacity ? key_len : 0;
}

static void moui_windows_write_glyph_payload(
  uint8_t *dst,
  const MouiNativeFontSpec *spec,
  int32_t scale_key,
  UINT16 glyph_id,
  const uint8_t *family,
  int32_t family_len
) {
  moui_write_i32_le(dst, MOUI_DIRECTWRITE_GLYPH_PAYLOAD_VERSION);
  moui_write_i32_le(dst + 4, (int32_t)glyph_id);
  moui_write_i32_le(dst + 8, spec->size_key);
  moui_write_i32_le(dst + 12, spec->weight);
  moui_write_i32_le(dst + 16, spec->style);
  moui_write_i32_le(dst + 20, scale_key);
  moui_write_i32_le(dst + 24, family_len);
  if (family_len > 0) {
    memcpy(dst + 28, family, (size_t)family_len);
  }
}

static moonbit_bytes_t moui_windows_build_run_payload(
  const MouiDWritePlacementArray *placements,
  const MouiNativeFontSpec *spec,
  int32_t scale_key,
  const uint8_t *family,
  int32_t family_len,
  double width,
  double height,
  double baseline
) {
  moonbit_bytes_t empty = moonbit_make_bytes(0, 0);
  if (placements == nullptr ||
      spec == nullptr ||
      family == nullptr ||
      family_len <= 0 ||
      placements->length < 0) {
    return empty;
  }
  int32_t payload_len = 28 + family_len;
  int64_t out_len = 32;
  char cache_key[192] = {};
  for (int32_t i = 0; i < placements->length; i++) {
    int32_t key_len = moui_windows_build_glyph_key(
      cache_key,
      (int32_t)sizeof(cache_key),
      family,
      family_len,
      placements->items[i].glyph_id,
      spec,
      scale_key
    );
    if (key_len <= 0) {
      return empty;
    }
    out_len += 24 + key_len + payload_len;
    if (out_len > INT32_MAX) {
      return empty;
    }
  }

  moonbit_bytes_t out = moonbit_make_bytes((int32_t)out_len, 0);
  uint8_t *dst = out;
  moui_write_i32_le(dst, MOUI_NATIVE_RUN_VERSION);
  moui_write_i32_le(dst + 4, placements->length);
  moui_write_double_le(dst + 8, width);
  moui_write_double_le(dst + 16, height);
  moui_write_double_le(dst + 24, baseline);
  int32_t offset = 32;
  for (int32_t i = 0; i < placements->length; i++) {
    int32_t key_len = moui_windows_build_glyph_key(
      cache_key,
      (int32_t)sizeof(cache_key),
      family,
      family_len,
      placements->items[i].glyph_id,
      spec,
      scale_key
    );
    if (key_len <= 0) {
      return empty;
    }
    moui_write_double_le(dst + offset, placements->items[i].x);
    moui_write_double_le(dst + offset + 8, placements->items[i].y);
    moui_write_i32_le(dst + offset + 16, key_len);
    moui_write_i32_le(dst + offset + 20, payload_len);
    memcpy(dst + offset + 24, cache_key, (size_t)key_len);
    moui_windows_write_glyph_payload(
      dst + offset + 24 + key_len,
      spec,
      scale_key,
      placements->items[i].glyph_id,
      family,
      family_len
    );
    offset += 24 + key_len + payload_len;
  }
  return out;
}

MOUI_FFI_EXPORT
moonbit_bytes_t moui_windows_directwrite_layout_run_utf32(
  moonbit_bytes_t utf32,
  moonbit_bytes_t font_spec,
  double max_width,
  double scale_factor
) {
  moonbit_bytes_t empty = moonbit_make_bytes(0, 0);
  MouiNativeFontSpec spec = {};
  if (!moui_windows_parse_font_spec(font_spec, &spec)) {
    return empty;
  }
  double scale = scale_factor > 0.0 ? scale_factor : 1.0;
  int32_t scale_key = moui_directwrite_scale_key(scale);
  if (scale_key <= 0) {
    return empty;
  }

  MouiScratchPtr<WCHAR> utf16;
  MouiScratchPtr<uint32_t> scalar_starts;
  uint32_t utf16_len = 0;
  int32_t char_count = 0;
  if (!moui_windows_utf32_to_utf16(
        utf32,
        utf16.out(),
        &utf16_len,
        scalar_starts.out(),
        &char_count
      )) {
    return empty;
  }
  if (!moui_windows_validate_single_line(utf16.get(), utf16_len)) {
    return empty;
  }

  MouiDWriteLibrary dwrite_module;
  MouiComPtr<IDWriteFactory> factory;
  MouiComPtr<IDWriteFontCollection> collection;
  if (!moui_windows_open_dwrite(
        &dwrite_module,
        &factory,
        &collection
      )) {
    return empty;
  }

  MouiScratchPtr<uint8_t> family_name;
  int32_t family_name_len = 0;
  MouiComPtr<IDWriteTextFormat> format;
  MouiComPtr<IDWriteFont> font;
  MouiComPtr<IDWriteFontFace> face;
  IDWriteTextFormat *raw_format = nullptr;
  IDWriteFont *raw_font = nullptr;
  IDWriteFontFace *raw_face = nullptr;
  HRESULT hr = moui_windows_resolve_font(
    factory.get(),
    collection.get(),
    &spec,
    &raw_format,
    &raw_font,
    &raw_face,
    family_name.out(),
    &family_name_len
  );
  if (FAILED(hr) ||
      raw_format == nullptr ||
      raw_font == nullptr ||
      raw_face == nullptr ||
      family_name.get() == nullptr ||
      family_name_len <= 0) {
    return empty;
  }
  format.attach(raw_format);
  font.attach(raw_font);
  face.attach(raw_face);
  if (moui_windows_is_color_font(face.get())) {
    return empty;
  }

  double em_size_logical = (double)spec.size_key / 64.0;
  float em_size = (float)(em_size_logical * scale);
  double height = 0.0;
  double baseline = 0.0;
  moui_windows_font_line_metrics(face.get(), em_size, &height, &baseline);
  height /= scale;
  baseline /= scale;
  if (height <= 0.0) {
    height = em_size_logical * 1.25;
  }
  if (baseline <= 0.0) {
    baseline = em_size_logical * 0.8;
  }
  if (baseline > height) {
    baseline = height;
  }
  if (height <= 0.0 || baseline <= 0.0 || baseline > height) {
    return empty;
  }

  MouiDWritePlacementArray placements;
  double width = 0.0;
  if (utf16_len > 0) {
    MouiScratchPtr<MouiDWriteScriptRun> script_runs;
    script_runs.value = (MouiDWriteScriptRun *)calloc(
      (size_t)utf16_len,
      sizeof(MouiDWriteScriptRun)
    );
    if (script_runs.get() == nullptr) {
      return empty;
    }
    MouiDWriteAnalysis analysis(
      utf16.get(),
      utf16_len,
      script_runs.get(),
      utf16_len
    );
    MouiComPtr<IDWriteTextAnalyzer> analyzer;
    hr = factory.get()->CreateTextAnalyzer(analyzer.put());
    if (FAILED(hr) || analyzer.get() == nullptr) {
      return empty;
    }
    hr = analyzer->AnalyzeBidi(
      &analysis,
      0,
      utf16_len,
      &analysis
    );
    if (FAILED(hr) || analysis.failed() || analysis.has_rtl()) {
      return empty;
    }
    hr = analyzer->AnalyzeScript(
      &analysis,
      0,
      utf16_len,
      &analysis
    );
    if (FAILED(hr) || analysis.failed() || analysis.run_count() == 0) {
      return empty;
    }

    UINT32 expected_start = 0;
    for (UINT32 i = 0; i < analysis.run_count(); i++) {
      if (script_runs.get()[i].text_start != expected_start ||
          script_runs.get()[i].text_length == 0) {
        return empty;
      }
      expected_start += script_runs.get()[i].text_length;
    }
    if (expected_start != utf16_len) {
      return empty;
    }

    double cursor = 0.0;
    for (UINT32 i = 0; i < analysis.run_count(); i++) {
      if (!moui_windows_shape_script_run(
            factory.get(),
            analyzer.get(),
            face.get(),
            utf16.get(),
            utf16_len,
            &script_runs.get()[i],
            scale,
            &cursor,
            em_size,
            &placements
          )) {
        return empty;
      }
    }
    width = cursor / scale;
  }

  if (utf16_len > 0 && (placements.length == 0 || width <= 0.0)) {
    return empty;
  }
  if (max_width > 0.0 && width > max_width) {
    width = max_width;
  }
  return moui_windows_build_run_payload(
    &placements,
    &spec,
    scale_key,
    family_name.get(),
    family_name_len,
    width,
    height,
    baseline
  );
}

MOUI_FFI_EXPORT
moonbit_bytes_t moui_windows_directwrite_raster_glyph(moonbit_bytes_t payload) {
  moonbit_bytes_t empty = moonbit_make_bytes(0, 0);
  int32_t len = (int32_t)Moonbit_array_length(payload);
  if (len < 28) {
    return empty;
  }
  const uint8_t *src = (const uint8_t *)payload;
  int32_t version = moui_read_i32_le(src);
  int32_t glyph_id = moui_read_i32_le(src + 4);
  int32_t size_key = moui_read_i32_le(src + 8);
  int32_t weight = moui_read_i32_le(src + 12);
  int32_t style = moui_read_i32_le(src + 16);
  int32_t scale_key = moui_read_i32_le(src + 20);
  int32_t family_len = moui_read_i32_le(src + 24);
  if (version != MOUI_DIRECTWRITE_GLYPH_PAYLOAD_VERSION ||
      glyph_id <= 0 ||
      glyph_id > 65535 ||
      size_key <= 0 ||
      (style != 0 && style != 1) ||
      scale_key <= 0 ||
      family_len <= 0 ||
      family_len > len - 28 ||
      len != 28 + family_len) {
    return empty;
  }

  MouiNativeFontSpec spec = {};
  spec.size_key = size_key;
  spec.weight = weight;
  spec.style = style;
  spec.family_count = 1;
  MouiScratchPtr<uint8_t> family_record;
  family_record.value = (uint8_t *)malloc((size_t)family_len + 4u);
  if (family_record.get() == nullptr) {
    return empty;
  }
  moui_write_i32_le(family_record.get(), family_len);
  memcpy(family_record.get() + 4, src + 28, (size_t)family_len);
  spec.families = family_record.get();
  spec.families_len = family_len + 4;

  MouiDWriteLibrary dwrite_module;
  MouiComPtr<IDWriteFactory> factory;
  MouiComPtr<IDWriteFontCollection> collection;
  if (!moui_windows_open_dwrite(
        &dwrite_module,
        &factory,
        &collection
      )) {
    return empty;
  }

  MouiComPtr<IDWriteTextFormat> format;
  MouiComPtr<IDWriteFont> font;
  MouiComPtr<IDWriteFontFace> face;
  IDWriteTextFormat *raw_format = nullptr;
  IDWriteFont *raw_font = nullptr;
  IDWriteFontFace *raw_face = nullptr;
  HRESULT hr = moui_windows_resolve_font(
    factory.get(),
    collection.get(),
    &spec,
    &raw_format,
    &raw_font,
    &raw_face,
    nullptr,
    nullptr
  );
  if (FAILED(hr) || raw_format == nullptr || raw_face == nullptr) {
    return empty;
  }
  format.attach(raw_format);
  if (raw_font != nullptr) {
    font.attach(raw_font);
  }
  face.attach(raw_face);
  if (moui_windows_is_color_font(face.get())) {
    return empty;
  }

  double scale = (double)scale_key /
    (double)MOUI_DIRECTWRITE_GLYPH_SCALE_UNITS;
  float em_size = (float)((double)size_key / 64.0 * scale);
  MouiComPtr<IDWriteGlyphRunAnalysis> analysis;
  if (!moui_windows_create_glyph_analysis(
        factory.get(),
        face.get(),
        (UINT16)glyph_id,
        em_size,
        analysis.put()
      )) {
    return empty;
  }
  RECT bounds = {};
  hr = analysis->GetAlphaTextureBounds(
    DWRITE_TEXTURE_CLEARTYPE_3x1,
    &bounds
  );
  if (FAILED(hr) ||
      bounds.right <= bounds.left ||
      bounds.bottom <= bounds.top) {
    return empty;
  }
  int64_t width_64 = (int64_t)bounds.right - (int64_t)bounds.left;
  int64_t height_64 = (int64_t)bounds.bottom - (int64_t)bounds.top;
  if (width_64 <= 0 ||
      height_64 <= 0 ||
      width_64 > 8192 ||
      height_64 > 8192) {
    return empty;
  }
  int64_t pixel_count = width_64 * height_64;
  if (pixel_count > (int64_t)(INT32_MAX - 32)) {
    return empty;
  }
  int32_t width = (int32_t)width_64;
  int32_t height = (int32_t)height_64;
  int64_t mask_len_64 = pixel_count * 3;
  if (mask_len_64 > INT32_MAX) {
    return empty;
  }
  MouiScratchPtr<uint8_t> mask;
  mask.value = (uint8_t *)calloc((size_t)mask_len_64, 1);
  if (mask.get() == nullptr) {
    return empty;
  }
  hr = analysis->CreateAlphaTexture(
    DWRITE_TEXTURE_CLEARTYPE_3x1,
    &bounds,
    mask.get(),
    (UINT32)mask_len_64
  );
  if (FAILED(hr)) {
    return empty;
  }
  int32_t nonzero = 0;
  for (int64_t i = 0; i < pixel_count; i++) {
    uint32_t alpha =
      (uint32_t)mask.get()[i * 3] +
      (uint32_t)mask.get()[i * 3 + 1] +
      (uint32_t)mask.get()[i * 3 + 2];
    if (alpha != 0u) {
      nonzero = 1;
      break;
    }
  }
  if (!nonzero) {
    return empty;
  }

  moonbit_bytes_t out = moonbit_make_bytes(32 + (int32_t)pixel_count, 0);
  uint8_t *dst = (uint8_t *)out;
  moui_write_i32_le(dst, width);
  moui_write_i32_le(dst + 4, height);
  moui_write_i32_le(dst + 8, (int32_t)bounds.left);
  moui_write_i32_le(dst + 12, (int32_t)bounds.top);
  moui_write_i32_le(dst + 16, MOUI_NATIVE_RASTER_VERSION);
  moui_write_i32_le(dst + 20, 0);
  for (int64_t i = 0; i < pixel_count; i++) {
    uint32_t alpha =
      (uint32_t)mask.get()[i * 3] +
      (uint32_t)mask.get()[i * 3 + 1] +
      (uint32_t)mask.get()[i * 3 + 2];
    alpha = (alpha + 1u) / 3u;
    dst[32 + i] = (uint8_t)(alpha > 255u ? 255u : alpha);
  }
  return out;
}

MOUI_FFI_EXPORT
int32_t moui_windows_directwrite_register_font_data(
  moonbit_bytes_t payload
) {
  return moui_windows_parse_font_registration(payload, NULL);
}

#else

MOUI_FFI_EXPORT
moonbit_bytes_t moui_windows_directwrite_measure_utf32(
  moonbit_bytes_t utf32,
  moonbit_bytes_t font_spec,
  int32_t direction
) {
  (void)utf32;
  (void)direction;
  if (!moui_windows_parse_font_spec(font_spec, NULL)) {
    return moonbit_make_bytes(0, 0);
  }
  return moonbit_make_bytes(0, 0);
}

MOUI_FFI_EXPORT
moonbit_bytes_t moui_windows_directwrite_layout_run_utf32(
  moonbit_bytes_t utf32,
  moonbit_bytes_t font_spec,
  double max_width,
  double scale_factor
) {
  (void)utf32;
  (void)max_width;
  (void)scale_factor;
  if (!moui_windows_parse_font_spec(font_spec, NULL)) {
    return moonbit_make_bytes(0, 0);
  }
  return moonbit_make_bytes(0, 0);
}

MOUI_FFI_EXPORT
moonbit_bytes_t moui_windows_directwrite_raster_glyph(moonbit_bytes_t payload) {
  (void)payload;
  return moonbit_make_bytes(0, 0);
}

MOUI_FFI_EXPORT
int32_t moui_windows_directwrite_register_font_data(
  moonbit_bytes_t payload
) {
  return moui_windows_parse_font_registration(payload, NULL);
}

#endif
