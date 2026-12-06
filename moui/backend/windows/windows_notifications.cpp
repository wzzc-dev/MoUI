#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <hstring.h>
#include <roapi.h>
#include <wrl/client.h>
#include <wrl/wrappers/corewrappers.h>
#include <windows.data.xml.dom.h>
#include <windows.ui.notifications.h>
#include <moonbit.h>
#include <cstdint>
#include <map>
#include <mutex>
#include <string>

#pragma comment(lib, "RuntimeObject.lib")

using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Wrappers::HStringReference;
using namespace ABI::Windows::Foundation;
using namespace ABI::Windows::Data::Xml::Dom;
using namespace ABI::Windows::UI::Notifications;

struct MouiWindowsToastRecord {
  ComPtr<IToastNotifier> notifier;
  ComPtr<IToastNotification> toast;
};

static std::mutex g_moui_toast_mutex;
static std::map<std::wstring, MouiWindowsToastRecord> g_moui_toasts;
static bool g_moui_winrt_initialized = false;

static bool moui_windows_ensure_winrt(void) {
  if (g_moui_winrt_initialized) {
    return true;
  }
  HRESULT result = RoInitialize(RO_INIT_MULTITHREADED);
  if (FAILED(result) && result != RPC_E_CHANGED_MODE) {
    return false;
  }
  g_moui_winrt_initialized = true;
  return true;
}

static std::wstring moui_windows_utf8(moonbit_bytes_t bytes,
                                      const wchar_t *fallback) {
  if (bytes == NULL || Moonbit_array_length(bytes) <= 0) {
    return std::wstring(fallback);
  }
  int32_t length = (int32_t)Moonbit_array_length(bytes);
  int wide_length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                        (const char *)bytes, length, NULL, 0);
  if (wide_length <= 0) {
    return std::wstring(fallback);
  }
  std::wstring value((size_t)wide_length, L'\0');
  if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)bytes,
                          length, value.data(), wide_length) <= 0) {
    return std::wstring(fallback);
  }
  return value;
}

static std::wstring moui_windows_xml_escape(const std::wstring &value) {
  std::wstring escaped;
  escaped.reserve(value.size());
  for (wchar_t ch : value) {
    switch (ch) {
    case L'&':
      escaped += L"&amp;";
      break;
    case L'<':
      escaped += L"&lt;";
      break;
    case L'>':
      escaped += L"&gt;";
      break;
    case L'"':
      escaped += L"&quot;";
      break;
    case L'\'':
      escaped += L"&apos;";
      break;
    default:
      escaped.push_back(ch);
      break;
    }
  }
  return escaped;
}

static HRESULT moui_windows_activate_toast_manager(
    ComPtr<IToastNotificationManagerStatics> *manager) {
  return RoGetActivationFactory(
      HStringReference(
          RuntimeClass_Windows_UI_Notifications_ToastNotificationManager)
          .Get(),
      IID_PPV_ARGS(manager->ReleaseAndGetAddressOf()));
}

static HRESULT moui_windows_create_xml_document(
    const std::wstring &xml,
    ComPtr<IXmlDocument> *document) {
  ComPtr<IInspectable> inspectable;
  HRESULT result = RoActivateInstance(
      HStringReference(RuntimeClass_Windows_Data_Xml_Dom_XmlDocument).Get(),
      inspectable.ReleaseAndGetAddressOf());
  if (FAILED(result)) {
    return result;
  }
  result = inspectable.As(&document);
  if (FAILED(result)) {
    return result;
  }
  ComPtr<IXmlDocumentIO> document_io;
  result = document.As(&document_io);
  if (FAILED(result)) {
    return result;
  }
  HSTRING xml_string = NULL;
  result = WindowsCreateString(xml.c_str(), (UINT32)xml.size(), &xml_string);
  if (FAILED(result)) {
    return result;
  }
  ComPtr<IInspectable> parse_error;
  result = document_io->LoadXml(xml_string, parse_error.ReleaseAndGetAddressOf());
  WindowsDeleteString(xml_string);
  return result;
}

static std::wstring moui_windows_toast_xml(const std::wstring &title,
                                           const std::wstring &body) {
  std::wstring xml =
      L"<toast activationType=\"foreground\"><visual><binding template=\"ToastGeneric\"><text>";
  xml += moui_windows_xml_escape(title);
  xml += L"</text><text>";
  xml += moui_windows_xml_escape(body);
  xml += L"</text></binding></visual></toast>";
  return xml;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_notification_send(moonbit_bytes_t identifier,
                                       moonbit_bytes_t title,
                                       moonbit_bytes_t body,
                                       moonbit_bytes_t aumid) {
  std::wstring notification_id =
      moui_windows_utf8(identifier, L"");
  std::wstring application_id = moui_windows_utf8(aumid, L"");
  if (notification_id.empty() || application_id.empty()) {
    return -1;
  }
  if (!moui_windows_ensure_winrt()) {
    return -1;
  }
  ComPtr<IToastNotificationManagerStatics> manager;
  if (FAILED(moui_windows_activate_toast_manager(&manager))) {
    return 0;
  }
  HSTRING aumid_string = NULL;
  if (FAILED(WindowsCreateString(application_id.c_str(),
                                 (UINT32)application_id.size(),
                                 &aumid_string))) {
    return 0;
  }
  ComPtr<IToastNotifier> notifier;
  HRESULT result =
      manager->CreateToastNotifierWithId(aumid_string,
                                         notifier.ReleaseAndGetAddressOf());
  WindowsDeleteString(aumid_string);
  if (FAILED(result)) {
    return -2;
  }
  std::wstring xml =
      moui_windows_toast_xml(moui_windows_utf8(title, L"MoUI"),
                             moui_windows_utf8(body, L""));
  ComPtr<IXmlDocument> document;
  if (FAILED(moui_windows_create_xml_document(xml, &document))) {
    return 0;
  }
  ComPtr<IToastNotificationFactory> factory;
  result = RoGetActivationFactory(
      HStringReference(
          RuntimeClass_Windows_UI_Notifications_ToastNotification)
          .Get(),
      IID_PPV_ARGS(factory.ReleaseAndGetAddressOf()));
  if (FAILED(result)) {
    return 0;
  }
  ComPtr<IToastNotification> toast;
  result = factory->CreateToastNotification(
      document.Get(), toast.ReleaseAndGetAddressOf());
  if (FAILED(result)) {
    return 0;
  }
  result = notifier->Show(toast.Get());
  if (FAILED(result)) {
    return 0;
  }
  std::lock_guard<std::mutex> guard(g_moui_toast_mutex);
  g_moui_toasts[notification_id] = { notifier, toast };
  return 1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_notification_cancel(moonbit_bytes_t identifier,
                                         moonbit_bytes_t aumid) {
  std::wstring notification_id =
      moui_windows_utf8(identifier, L"");
  std::wstring application_id = moui_windows_utf8(aumid, L"");
  if (notification_id.empty() || application_id.empty()) {
    return -1;
  }
  std::lock_guard<std::mutex> guard(g_moui_toast_mutex);
  auto found = g_moui_toasts.find(notification_id);
  if (found == g_moui_toasts.end()) {
    return 1;
  }
  HRESULT result = found->second.notifier->Hide(found->second.toast.Get());
  g_moui_toasts.erase(found);
  return SUCCEEDED(result) ? 1 : 0;
}

#else

#include <moonbit.h>
#include <stdint.h>

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_notification_send(moonbit_bytes_t identifier,
                                       moonbit_bytes_t title,
                                       moonbit_bytes_t body,
                                       moonbit_bytes_t aumid) {
  (void)identifier;
  (void)title;
  (void)body;
  (void)aumid;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_notification_cancel(moonbit_bytes_t identifier,
                                         moonbit_bytes_t aumid) {
  (void)identifier;
  (void)aumid;
  return -1;
}

#endif
