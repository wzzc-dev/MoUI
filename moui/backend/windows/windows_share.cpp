#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shobjidl_core.h>
#include <hstring.h>
#include <roapi.h>
#include <wrl/client.h>
#include <wrl/implements.h>
#include <wrl/wrappers/corewrappers.h>
#include <windows.applicationmodel.datatransfer.h>
#include <windows.foundation.h>
#include <moonbit.h>
#include <cstdint>
#include <cstdlib>
#include <map>
#include <string>

#pragma comment(lib, "RuntimeObject.lib")

using Microsoft::WRL::ClassicCom;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Make;
using Microsoft::WRL::RuntimeClass;
using Microsoft::WRL::RuntimeClassFlags;
using Microsoft::WRL::Wrappers::HStringReference;
using namespace ABI::Windows::ApplicationModel::DataTransfer;
using namespace ABI::Windows::Foundation;

// Native result codes shared with `dispatch_windows_platform_channel`.
enum {
  MOUI_WINDOWS_SHARE_OK = 1,
  MOUI_WINDOWS_SHARE_FAILED = 0,
  MOUI_WINDOWS_SHARE_UNAVAILABLE = -1,
  MOUI_WINDOWS_SHARE_INVALID_URL = -2,
  MOUI_WINDOWS_SHARE_INTEROP_UNAVAILABLE = -3,
  MOUI_WINDOWS_SHARE_PRESENT_FAILED = -4,
};

static std::wstring moui_share_wide_from_bytes(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return std::wstring();
  }
  int wide_len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                     (const char *)bytes, len, NULL, 0);
  if (wide_len <= 0) {
    return std::wstring();
  }
  std::wstring value;
  value.resize((size_t)wide_len);
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)bytes, len,
                      &value[0], wide_len);
  return value;
}

struct MouiWindowsSharePayload {
  std::wstring title;
  std::wstring text;
  ComPtr<IUriRuntimeClass> uri;
};

class MouiWindowsShareDataRequestedHandler
    : public RuntimeClass<RuntimeClassFlags<ClassicCom>,
                          ITypedEventHandler<DataTransferManager *,
                                              DataRequestedEventArgs *>> {
 public:
  HRESULT STDMETHODCALLTYPE Invoke(IDataTransferManager *,
                                   IDataRequestedEventArgs *args) override {
    if (args == nullptr) {
      return E_INVALIDARG;
    }
    ComPtr<IDataRequest> request;
    HRESULT result =
        args->get_Request(request.ReleaseAndGetAddressOf());
    if (FAILED(result)) {
      return result;
    }
    ComPtr<IDataPackage> package;
    result = request->get_Data(package.ReleaseAndGetAddressOf());
    if (FAILED(result)) {
      return result;
    }
    if (!payload_.title.empty()) {
      ComPtr<IDataPackagePropertySet> properties;
      result = package->get_Properties(properties.ReleaseAndGetAddressOf());
      if (FAILED(result)) {
        return result;
      }
      HSTRING title = NULL;
      result = WindowsCreateString(payload_.title.c_str(),
                                   (UINT32)payload_.title.size(), &title);
      if (FAILED(result)) {
        return result;
      }
      result = properties->put_Title(title);
      WindowsDeleteString(title);
      if (FAILED(result)) {
        return result;
      }
    }
    if (!payload_.text.empty()) {
      HSTRING text = NULL;
      result = WindowsCreateString(payload_.text.c_str(),
                                   (UINT32)payload_.text.size(), &text);
      if (FAILED(result)) {
        return result;
      }
      result = package->SetText(text);
      WindowsDeleteString(text);
      if (FAILED(result)) {
        return result;
      }
    }
    if (payload_.uri != nullptr) {
      ComPtr<IDataPackage2> package2;
      result = package.As(&package2);
      if (FAILED(result)) {
        return result;
      }
      result = package2->SetWebLink(payload_.uri.Get());
      if (FAILED(result)) {
        return result;
      }
    }
    return S_OK;
  }

  void set_payload(const MouiWindowsSharePayload &payload) {
    payload_ = payload;
  }

 private:
  MouiWindowsSharePayload payload_;
};

struct MouiWindowsShareContext {
  ComPtr<IDataTransferManager> manager;
  ComPtr<MouiWindowsShareDataRequestedHandler> handler;
  EventRegistrationToken token = {};
};

static std::map<HWND, MouiWindowsShareContext *> g_moui_share_contexts;
static bool g_moui_share_cleanup_installed = false;
static bool g_moui_share_winrt_initialized = false;

static void moui_windows_share_release_context(
    MouiWindowsShareContext *context) {
  if (context == nullptr) {
    return;
  }
  if (context->manager != nullptr) {
    context->manager->remove_DataRequested(context->token);
  }
  delete context;
}

static void moui_windows_share_cleanup(void) {
  for (std::map<HWND, MouiWindowsShareContext *>::iterator it =
           g_moui_share_contexts.begin();
       it != g_moui_share_contexts.end(); ++it) {
    moui_windows_share_release_context(it->second);
  }
  g_moui_share_contexts.clear();
}

static void moui_windows_share_prune_dead_windows(void) {
  std::map<HWND, MouiWindowsShareContext *>::iterator it =
      g_moui_share_contexts.begin();
  while (it != g_moui_share_contexts.end()) {
    if (IsWindow(it->first)) {
      ++it;
      continue;
    }
    moui_windows_share_release_context(it->second);
    it = g_moui_share_contexts.erase(it);
  }
}

static void moui_share_install_cleanup(void) {
  if (!g_moui_share_cleanup_installed) {
    g_moui_share_cleanup_installed = true;
    std::atexit(moui_windows_share_cleanup);
  }
}

static bool moui_share_window_usable(HWND window) {
  if (window == NULL || !IsWindow(window) || !IsWindowVisible(window)) {
    return false;
  }
  if (GetWindow(window, GW_OWNER) != NULL) {
    return false;
  }
  DWORD process_id = 0;
  DWORD thread_id = GetWindowThreadProcessId(window, &process_id);
  return thread_id == GetCurrentThreadId() &&
         process_id == GetCurrentProcessId();
}

struct MouiShareWindowSearch {
  HWND first;
};

static BOOL CALLBACK moui_share_enum_window(HWND window, LPARAM raw_search) {
  MouiShareWindowSearch *search =
      reinterpret_cast<MouiShareWindowSearch *>(raw_search);
  if (moui_share_window_usable(window)) {
    search->first = window;
    return FALSE;
  }
  return TRUE;
}

static HWND moui_share_pick_window(void) {
  HWND foreground = GetForegroundWindow();
  if (moui_share_window_usable(foreground)) {
    return foreground;
  }
  MouiShareWindowSearch search = {NULL};
  EnumThreadWindows(GetCurrentThreadId(), moui_share_enum_window,
                    reinterpret_cast<LPARAM>(&search));
  return search.first;
}

static bool moui_share_create_uri(const std::wstring &value,
                                  ComPtr<IUriRuntimeClass> *uri) {
  ComPtr<IUriRuntimeClassFactory> factory;
  HRESULT result = RoGetActivationFactory(
      HStringReference(RuntimeClass_Windows_Foundation_Uri).Get(),
      IID_PPV_ARGS(factory.ReleaseAndGetAddressOf()));
  if (FAILED(result)) {
    return false;
  }
  HSTRING string = NULL;
  result = WindowsCreateString(value.c_str(), (UINT32)value.size(), &string);
  if (FAILED(result)) {
    return false;
  }
  result = factory->CreateUri(string, uri->ReleaseAndGetAddressOf());
  WindowsDeleteString(string);
  return SUCCEEDED(result) && *uri != nullptr;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_share_open(moonbit_bytes_t title,
                                moonbit_bytes_t text,
                                moonbit_bytes_t url) {
  HWND window = moui_share_pick_window();
  if (window == NULL) {
    return MOUI_WINDOWS_SHARE_UNAVAILABLE;
  }
  // DataRequested can run after ShowShareUIForWindow returns. Keep the
  // process-lifetime apartment like the notification bridge so retained COM
  // objects never outlive the initialization that created them.
  if (!g_moui_share_winrt_initialized) {
    HRESULT apartment_result = RoInitialize(RO_INIT_MULTITHREADED);
    if (FAILED(apartment_result) && apartment_result != RPC_E_CHANGED_MODE) {
      return MOUI_WINDOWS_SHARE_UNAVAILABLE;
    }
    g_moui_share_winrt_initialized = true;
  }
  moui_windows_share_prune_dead_windows();
  ComPtr<IDataTransferManagerInterop> interop;
  HRESULT result = RoGetActivationFactory(
      HStringReference(
          RuntimeClass_Windows_ApplicationModel_DataTransfer_DataTransferManager)
          .Get(),
      IID_PPV_ARGS(interop.ReleaseAndGetAddressOf()));
  if (FAILED(result)) {
    return MOUI_WINDOWS_SHARE_INTEROP_UNAVAILABLE;
  }
  ComPtr<IDataTransferManager> manager;
  result = interop->GetForWindow(window, IID_PPV_ARGS(
                                             manager.ReleaseAndGetAddressOf()));
  if (FAILED(result)) {
    return MOUI_WINDOWS_SHARE_INTEROP_UNAVAILABLE;
  }
  MouiWindowsSharePayload payload;
  payload.title = moui_share_wide_from_bytes(title);
  payload.text = moui_share_wide_from_bytes(text);
  std::wstring url_string = moui_share_wide_from_bytes(url);
  if (!url_string.empty() &&
      !moui_share_create_uri(url_string, &payload.uri)) {
    return MOUI_WINDOWS_SHARE_INVALID_URL;
  }
  MouiWindowsShareContext *context = nullptr;
  std::map<HWND, MouiWindowsShareContext *>::iterator found =
      g_moui_share_contexts.find(window);
  if (found == g_moui_share_contexts.end()) {
    context = new MouiWindowsShareContext();
    context->manager = manager;
    context->handler = Make<MouiWindowsShareDataRequestedHandler>();
    if (context->handler == nullptr) {
      delete context;
      return MOUI_WINDOWS_SHARE_INTEROP_UNAVAILABLE;
    }
    result = context->manager->add_DataRequested(
        context->handler.Get(), &context->token);
    if (FAILED(result)) {
      delete context;
      return MOUI_WINDOWS_SHARE_INTEROP_UNAVAILABLE;
    }
    g_moui_share_contexts[window] = context;
    moui_share_install_cleanup();
  } else {
    context = found->second;
  }
  context->handler->set_payload(payload);
  result = interop->ShowShareUIForWindow(window);
  if (FAILED(result)) {
    return MOUI_WINDOWS_SHARE_PRESENT_FAILED;
  }
  return MOUI_WINDOWS_SHARE_OK;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_share_teardown(uint64_t raw_window) {
  HWND window = reinterpret_cast<HWND>(static_cast<uintptr_t>(raw_window));
  if (window == NULL) {
    return;
  }
  std::map<HWND, MouiWindowsShareContext *>::iterator found =
      g_moui_share_contexts.find(window);
  if (found == g_moui_share_contexts.end()) {
    return;
  }
  moui_windows_share_release_context(found->second);
  g_moui_share_contexts.erase(found);
}

#else

#include <moonbit.h>
#include <stdint.h>

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_share_open(moonbit_bytes_t title,
                                moonbit_bytes_t text,
                                moonbit_bytes_t url) {
  (void)title;
  (void)text;
  (void)url;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_share_teardown(uint64_t raw_window) {
  (void)raw_window;
}

#endif
