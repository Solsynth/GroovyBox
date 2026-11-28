#include "include/web_cookie_auth/web_cookie_auth_plugin_c_api.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <windows.h>
#include <wrl.h>

#if WEB_COOKIE_AUTH_HAS_WEBVIEW2
#include <WebView2.h>
#endif

#include <algorithm>
#include <cctype>
#include <memory>
#include <set>
#include <string>
#include <vector>

namespace {

std::wstring Utf8ToWide(const std::string& str) {
  if (str.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, str.c_str(), -1, nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(len - 1, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, str.c_str(), -1, out.data(), len);
  return out;
}

std::string WideToUtf8(const std::wstring& str) {
  if (str.empty()) return "";
  int len = WideCharToMultiByte(CP_UTF8, 0, str.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (len <= 0) return "";
  std::string out(len - 1, '\0');
  WideCharToMultiByte(CP_UTF8, 0, str.c_str(), -1, out.data(), len, nullptr, nullptr);
  return out;
}

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(),
                 [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  return s;
}

std::string ExtractHost(const std::string& url) {
  auto scheme_end = url.find("://");
  size_t start = scheme_end == std::string::npos ? 0 : scheme_end + 3;
  auto path_start = url.find('/', start);
  std::string authority = url.substr(start, path_start == std::string::npos ? std::string::npos : path_start - start);
  auto port_start = authority.find(':');
  if (port_start != std::string::npos) {
    authority = authority.substr(0, port_start);
  }
  return ToLowerAscii(authority);
}

#if WEB_COOKIE_AUTH_HAS_WEBVIEW2

const wchar_t* kWebCookieAuthWindowClass = L"GroovyBoxWebCookieAuthWindow";

class WebCookieAuthSession {
 public:
  WebCookieAuthSession(
      std::string url,
      std::string target_host,
      std::set<std::string> required_cookies,
      std::string title,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result)
      : url_(std::move(url)),
        target_host_(ToLowerAscii(std::move(target_host))),
        required_cookies_(std::move(required_cookies)),
        title_(std::move(title)),
        result_(std::move(result)) {}

  ~WebCookieAuthSession() {
    Cleanup();
  }

  void Start() {
    WNDCLASSW wc = {};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = kWebCookieAuthWindowClass;
    RegisterClassW(&wc);

    std::wstring wide_title = Utf8ToWide(title_);
    hwnd_ = CreateWindowExW(
        0,
        kWebCookieAuthWindowClass,
        wide_title.c_str(),
        WS_OVERLAPPEDWINDOW,
        CW_USEDEFAULT, CW_USEDEFAULT, 540, 720,
        nullptr, nullptr, GetModuleHandle(nullptr), this);

    if (!hwnd_) {
      FinishNull();
      return;
    }

    ShowWindow(hwnd_, SW_SHOW);
    UpdateWindow(hwnd_);

    wchar_t temp_dir[MAX_PATH];
    GetTempPathW(MAX_PATH, temp_dir);
    std::wstring user_data = std::wstring(temp_dir) + L"GroovyBoxWebCookieAuth_" +
                             std::to_wstring(GetTickCount64());

    CreateCoreWebView2EnvironmentWithOptions(
        nullptr, user_data.c_str(), nullptr,
        Microsoft::WRL::Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [this](HRESULT hr, ICoreWebView2Environment* env) -> HRESULT {
              if (FAILED(hr) || !env || !hwnd_) {
                FinishNull();
                return S_OK;
              }
              env_ = env;
              env->CreateCoreWebView2Controller(
                  hwnd_,
                  Microsoft::WRL::Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                      [this](HRESULT hr2, ICoreWebView2Controller* controller) -> HRESULT {
                        if (FAILED(hr2) || !controller || !hwnd_) {
                          FinishNull();
                          return S_OK;
                        }
                        controller_ = controller;
                        controller_->get_CoreWebView2(&webview_);
                        if (!webview_) {
                          FinishNull();
                          return S_OK;
                        }

                        RECT bounds;
                        GetClientRect(hwnd_, &bounds);
                        controller_->put_Bounds(bounds);

                        EventRegistrationToken token;
                        webview_->add_NavigationCompleted(
                            Microsoft::WRL::Callback<ICoreWebView2NavigationCompletedEventHandler>(
                                [this](ICoreWebView2* sender, ICoreWebView2NavigationCompletedEventArgs*) -> HRESULT {
                                  OnNavigationCompleted(sender);
                                  return S_OK;
                                }).Get(),
                            &token);

                        std::wstring wide_url = Utf8ToWide(url_);
                        webview_->Navigate(wide_url.c_str());
                        return S_OK;
                      }).Get());
              return S_OK;
            }).Get());
  }

 private:
  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
    WebCookieAuthSession* self = nullptr;
    if (msg == WM_NCCREATE) {
      auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
      self = static_cast<WebCookieAuthSession*>(cs->lpCreateParams);
      SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
    } else {
      self = reinterpret_cast<WebCookieAuthSession*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    }

    if (self) {
      switch (msg) {
        case WM_SIZE:
          if (self->controller_) {
            RECT bounds;
            GetClientRect(hwnd, &bounds);
            self->controller_->put_Bounds(bounds);
          }
          break;
        case WM_CLOSE:
          self->FinishNull();
          return 0;
      }
    }
    return DefWindowProcW(hwnd, msg, wparam, lparam);
  }

  void OnNavigationCompleted(ICoreWebView2* sender) {
    if (!result_ || !sender) return;
    LPWSTR raw_uri = nullptr;
    if (FAILED(sender->get_Source(&raw_uri)) || !raw_uri) return;
    std::string current_url = WideToUtf8(raw_uri);
    CoTaskMemFree(raw_uri);

    std::string host = ExtractHost(current_url);
    if (!target_host_.empty() && host != target_host_ &&
        (host.size() <= target_host_.size() + 1 ||
         host.compare(host.size() - target_host_.size() - 1, target_host_.size() + 1, "." + target_host_) != 0)) {
      return;
    }

    Microsoft::WRL::ComPtr<ICoreWebView2_2> webview2;
    if (FAILED(sender->QueryInterface(IID_PPV_ARGS(&webview2))) || !webview2) return;

    Microsoft::WRL::ComPtr<ICoreWebView2CookieManager> cookie_manager;
    if (FAILED(webview2->get_CookieManager(&cookie_manager)) || !cookie_manager) return;

    std::wstring wide_url = Utf8ToWide(current_url);
    cookie_manager->GetCookies(
        wide_url.c_str(),
        Microsoft::WRL::Callback<ICoreWebView2GetCookiesCompletedHandler>(
            [this](HRESULT hr, ICoreWebView2CookieList* list) -> HRESULT {
              if (FAILED(hr) || !list || !result_) return S_OK;
              UINT count = 0;
              list->get_Count(&count);

              bool has_required = required_cookies_.empty();
              std::string header;
              for (UINT i = 0; i < count; ++i) {
                Microsoft::WRL::ComPtr<ICoreWebView2Cookie> cookie;
                if (FAILED(list->GetValueAtIndex(i, &cookie)) || !cookie) continue;
                LPWSTR name_w = nullptr;
                LPWSTR value_w = nullptr;
                cookie->get_Name(&name_w);
                cookie->get_Value(&value_w);
                std::string name = name_w ? WideToUtf8(name_w) : "";
                std::string value = value_w ? WideToUtf8(value_w) : "";
                if (name_w) CoTaskMemFree(name_w);
                if (value_w) CoTaskMemFree(value_w);
                if (name.empty() || value.empty()) continue;
                if (required_cookies_.count(name)) has_required = true;
                if (!header.empty()) header += "; ";
                header += name + "=" + value;
              }

              if (has_required && !header.empty()) {
                FinishWithCookie(header);
              }
              return S_OK;
            }).Get());
  }

  void FinishWithCookie(const std::string& cookie) {
    if (!result_) return;
    auto res = std::move(result_);
    Cleanup();
    res->Success(flutter::EncodableValue(cookie));
  }

  void FinishNull() {
    if (!result_) return;
    auto res = std::move(result_);
    Cleanup();
    res->Success(flutter::EncodableValue());
  }

  void Cleanup() {
    if (controller_) {
      controller_->Close();
      controller_.Reset();
    }
    webview_.Reset();
    env_.Reset();
    if (hwnd_) {
      DestroyWindow(hwnd_);
      hwnd_ = nullptr;
    }
  }

  std::string url_;
  std::string target_host_;
  std::set<std::string> required_cookies_;
  std::string title_;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result_;
  HWND hwnd_ = nullptr;
  Microsoft::WRL::ComPtr<ICoreWebView2Environment> env_;
  Microsoft::WRL::ComPtr<ICoreWebView2Controller> controller_;
  Microsoft::WRL::ComPtr<ICoreWebView2> webview_;
};

#endif

class WebCookieAuthPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar) {
    auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        registrar->messenger(), "dev.solsynth.groovybox/web_cookie_auth",
        &flutter::StandardMethodCodec::GetInstance());

    auto plugin = std::make_unique<WebCookieAuthPlugin>();
    channel->SetMethodCallHandler(
        [plugin_pointer = plugin.get()](const auto& call, auto result) {
          plugin_pointer->HandleMethodCall(call, std::move(result));
        });
    registrar->AddPlugin(std::move(plugin));
  }

  WebCookieAuthPlugin() = default;
  ~WebCookieAuthPlugin() override = default;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    if (method_call.method_name() != "signInAndGetCookies") {
      result->NotImplemented();
      return;
    }

#if !WEB_COOKIE_AUTH_HAS_WEBVIEW2
    result->Error("UNSUPPORTED", "WebView2 SDK was not linked at build time.");
    return;
#else
    const auto* args = std::get_if<flutter::EncodableMap>(method_call.arguments());
    if (!args) {
      result->Error("INVALID_ARGS", "Expected arguments map.");
      return;
    }

    auto get_str = [args](const char* key) -> std::string {
      auto it = args->find(flutter::EncodableValue(key));
      if (it == args->end()) return "";
      const auto* val = std::get_if<std::string>(&it->second);
      return val ? *val : "";
    };

    std::string url = get_str("url");
    std::string target_host = get_str("targetHost");
    std::string title = get_str("title");
    if (title.empty()) title = "Sign In";

    std::set<std::string> required_cookies;
    auto req_it = args->find(flutter::EncodableValue("requiredCookieNames"));
    if (req_it != args->end()) {
      if (const auto* list = std::get_if<flutter::EncodableList>(&req_it->second)) {
        for (const auto& item : *list) {
          if (const auto* s = std::get_if<std::string>(&item)) {
            required_cookies.insert(*s);
          }
        }
      }
    }

    if (url.empty()) {
      result->Error("INVALID_ARGS", "Missing url.");
      return;
    }

    session_ = std::make_unique<WebCookieAuthSession>(
        std::move(url), std::move(target_host), std::move(required_cookies),
        std::move(title), std::move(result));
    session_->Start();
#endif
  }

#if WEB_COOKIE_AUTH_HAS_WEBVIEW2
  std::unique_ptr<WebCookieAuthSession> session_;
#endif
};

}  // namespace

void WebCookieAuthPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  WebCookieAuthPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
