#include <moonbit.h>
#include <stdint.h>
#include <stdlib.h>

#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <dwrite.h>
#endif

#define MOUI_NATIVE_FONT_SPEC_VERSION 1
#define MOUI_NATIVE_FONT_REGISTRATION_VERSION 1
#define MOUI_NATIVE_MEASURE_VERSION 1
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
  IDWriteFontFace **out_face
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
    &raw_face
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
