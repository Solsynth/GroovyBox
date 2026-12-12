#include "music_kit_plugin.h"
#include "include/music_kit/music_kit_plugin_c_api.h"

#include <flutter/event_stream_handler_functions.h>
#include <shlwapi.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <sstream>

#if MUSIC_KIT_HAS_WEBVIEW2
#include <WebView2EnvironmentOptions.h>
#endif

namespace music_kit {

namespace {

std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, input.data(),
                                static_cast<int>(input.size()), nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, input.data(),
                      static_cast<int>(input.size()), &out[0], len);
  return out;
}

std::string WideToUtf8(const std::wstring& input) {
  if (input.empty()) return "";
  int len = WideCharToMultiByte(CP_UTF8, 0, input.data(),
                                static_cast<int>(input.size()), nullptr, 0,
                                nullptr, nullptr);
  if (len <= 0) return "";
  std::string out(static_cast<size_t>(len), '\0');
  WideCharToMultiByte(CP_UTF8, 0, input.data(),
                      static_cast<int>(input.size()), &out[0], len, nullptr,
                      nullptr);
  return out;
}

std::string JsonEscape(const std::string& s) {
  std::string out;
  out.reserve(s.size() + 8);
  for (char c : s) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\b':
        out += "\\b";
        break;
      case '\f':
        out += "\\f";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        out.push_back(c);
        break;
    }
  }
  return out;
}

// Lightweight JSON value extractor for flat bridge fields (exception-free).
std::string ExtractJsonString(const std::string& json, const std::string& key) {
  std::string needle = "\"" + key + "\"";
  size_t pos = json.find(needle);
  if (pos == std::string::npos) return "";
  pos = json.find(':', pos + needle.size());
  if (pos == std::string::npos) return "";
  pos = json.find_first_not_of(" \t\r\n", pos + 1);
  if (pos == std::string::npos || json[pos] != '"') return "";
  ++pos;
  std::string result;
  while (pos < json.size()) {
    char c = json[pos++];
    if (c == '\\' && pos < json.size()) {
      char next = json[pos++];
      switch (next) {
        case '"':
        case '\\':
        case '/':
          result.push_back(next);
          break;
        case 'n':
          result.push_back('\n');
          break;
        case 'r':
          result.push_back('\r');
          break;
        case 't':
          result.push_back('\t');
          break;
        default:
          result.push_back(next);
          break;
      }
    } else if (c == '"') {
      break;
    } else {
      result.push_back(c);
    }
  }
  return result;
}

bool ExtractJsonBool(const std::string& json, const std::string& key,
                     bool fallback = false) {
  std::string needle = "\"" + key + "\"";
  size_t pos = json.find(needle);
  if (pos == std::string::npos) return fallback;
  pos = json.find(':', pos + needle.size());
  if (pos == std::string::npos) return fallback;
  pos = json.find_first_not_of(" \t\r\n", pos + 1);
  if (pos == std::string::npos) return fallback;
  if (json.compare(pos, 4, "true") == 0) return true;
  if (json.compare(pos, 5, "false") == 0) return false;
  return fallback;
}

double ExtractJsonNumber(const std::string& json, const std::string& key,
                         double fallback = 0.0) {
  std::string needle = "\"" + key + "\"";
  size_t pos = json.find(needle);
  if (pos == std::string::npos) return fallback;
  pos = json.find(':', pos + needle.size());
  if (pos == std::string::npos) return fallback;
  pos = json.find_first_not_of(" \t\r\n", pos + 1);
  if (pos == std::string::npos) return fallback;
  char* end_ptr = nullptr;
  double val = std::strtod(json.c_str() + pos, &end_ptr);
  if (end_ptr == json.c_str() + pos) return fallback;
  return val;
}

std::string EncodableToJson(const flutter::EncodableValue& value) {
  if (value.IsNull()) return "null";
  if (const auto* b = std::get_if<bool>(&value)) {
    return *b ? "true" : "false";
  }
  if (const auto* i32 = std::get_if<int32_t>(&value)) {
    return std::to_string(*i32);
  }
  if (const auto* i64 = std::get_if<int64_t>(&value)) {
    return std::to_string(*i64);
  }
  if (const auto* d = std::get_if<double>(&value)) {
    char buf[64];
    std::snprintf(buf, sizeof(buf), "%.6g", *d);
    return buf;
  }
  if (const auto* s = std::get_if<std::string>(&value)) {
    return "\"" + JsonEscape(*s) + "\"";
  }
  if (const auto* list = std::get_if<flutter::EncodableList>(&value)) {
    std::string out = "[";
    for (size_t i = 0; i < list->size(); ++i) {
      if (i > 0) out += ",";
      out += EncodableToJson((*list)[i]);
    }
    out += "]";
    return out;
  }
  if (const auto* map = std::get_if<flutter::EncodableMap>(&value)) {
    std::string out = "{";
    bool first = true;
    for (const auto& kv : *map) {
      const auto* key_str = std::get_if<std::string>(&kv.first);
      if (!key_str) continue;
      if (!first) out += ",";
      first = false;
      out += "\"" + JsonEscape(*key_str) + "\":" + EncodableToJson(kv.second);
    }
    out += "}";
    return out;
  }
  return "null";
}

LRESULT CALLBACK MusicKitHostWndProc(HWND hwnd, UINT msg, WPARAM wparam,
                                     LPARAM lparam) {
  if (msg == WM_CLOSE) {
    SetWindowLongW(hwnd, GWL_STYLE, WS_POPUP);
    SetWindowLongW(hwnd, GWL_EXSTYLE,
                   WS_EX_TOOLWINDOW | WS_EX_LAYERED | WS_EX_TRANSPARENT |
                       WS_EX_NOACTIVATE);
    SetLayeredWindowAttributes(hwnd, 0, 1, LWA_ALPHA);
    SetWindowPos(hwnd, nullptr, 0, 0, 2, 2,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    ShowWindow(hwnd, SW_SHOWNOACTIVATE);
    return 0;
  }
  return DefWindowProcW(hwnd, msg, wparam, lparam);
}

const wchar_t* kHostWindowClass = L"GroovyBoxMusicKitWebViewHost";

}  // namespace

void MusicKitPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows* registrar) {
  auto plugin = std::make_unique<MusicKitPlugin>(registrar);
  registrar->AddPlugin(std::move(plugin));
}

MusicKitPlugin::MusicKitPlugin(flutter::PluginRegistrarWindows* registrar)
    : registrar_(registrar) {
  auto* messenger = registrar_->messenger();
  const auto& codec = flutter::StandardMethodCodec::GetInstance();

  method_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "plugins.misi.app/music_kit", &codec);
  method_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });

  player_state_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, "plugins.misi.app/music_kit/player_state", &codec);
  player_state_channel_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                     events) {
            player_state_sink_ = std::move(events);
            return nullptr;
          },
          [this](const flutter::EncodableValue*) {
            player_state_sink_.reset();
            return nullptr;
          }));

  player_queue_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, "plugins.misi.app/music_kit/player_queue", &codec);
  player_queue_channel_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                     events) {
            player_queue_sink_ = std::move(events);
            return nullptr;
          },
          [this](const flutter::EncodableValue*) {
            player_queue_sink_.reset();
            return nullptr;
          }));

  subscription_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, "plugins.misi.app/music_kit/music_subscription", &codec);
  subscription_channel_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                     events) {
            subscription_sink_ = std::move(events);
            return nullptr;
          },
          [this](const flutter::EncodableValue*) {
            subscription_sink_.reset();
            return nullptr;
          }));

  error_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, "plugins.misi.app/music_kit/error", &codec);
  error_channel_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                     events) {
            error_sink_ = std::move(events);
            return nullptr;
          },
          [this](const flutter::EncodableValue*) {
            error_sink_.reset();
            return nullptr;
          }));
}

MusicKitPlugin::~MusicKitPlugin() {
#if MUSIC_KIT_HAS_WEBVIEW2
  if (webview_controller_) {
    webview_controller_->Close();
    webview_controller_.Reset();
  }
  webview_.Reset();
  webview_env_.Reset();
#endif
  if (host_hwnd_) {
    DestroyWindow(host_hwnd_);
    host_hwnd_ = nullptr;
  }
}

std::string MusicKitPlugin::NextCommandId() {
  return "win-" + std::to_string(next_id_++);
}

std::wstring MusicKitPlugin::ResolvePlayerAssetDirectory() const {
  wchar_t exe_path[MAX_PATH] = {0};
  GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  PathRemoveFileSpecW(exe_path);
  std::wstring dir(exe_path);
  dir += L"\\data\\flutter_assets\\packages\\music_kit\\assets";
  return dir;
}

void MusicKitPlugin::ShowAuthWindow(bool show) {
  auth_window_visible_ = show;
  if (!host_hwnd_) return;
  if (show) {
    const int width = 520;
    const int height = 680;
    const int x = (GetSystemMetrics(SM_CXSCREEN) - width) / 2;
    const int y = (GetSystemMetrics(SM_CYSCREEN) - height) / 2;
    SetWindowLongW(host_hwnd_, GWL_STYLE, WS_OVERLAPPEDWINDOW);
    SetWindowLongW(host_hwnd_, GWL_EXSTYLE, WS_EX_TOOLWINDOW | WS_EX_LAYERED);
    SetLayeredWindowAttributes(host_hwnd_, 0, 255, LWA_ALPHA);
    SetWindowPos(host_hwnd_, nullptr, x, y, width, height,
                 SWP_NOZORDER | SWP_FRAMECHANGED);
    ShowWindow(host_hwnd_, SW_SHOWNORMAL);
    SetForegroundWindow(host_hwnd_);
  } else {
    // Keep the player window on-screen as a 2x2 click-through, nearly
    // invisible layered popup so Chromium keeps document.visibilityState ==
    // "visible". Off-screen (-32000) or hidden windows leave visibilityState
    // "hidden", which defers MediaSource `sourceopen` indefinitely.
    SetWindowLongW(host_hwnd_, GWL_STYLE, WS_POPUP);
    SetWindowLongW(host_hwnd_, GWL_EXSTYLE,
                   WS_EX_TOOLWINDOW | WS_EX_LAYERED | WS_EX_TRANSPARENT |
                       WS_EX_NOACTIVATE);
    SetLayeredWindowAttributes(host_hwnd_, 0, 1, LWA_ALPHA);
    SetWindowPos(host_hwnd_, nullptr, 0, 0, 2, 2,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    ShowWindow(host_hwnd_, SW_SHOWNOACTIVATE);
  }
#if MUSIC_KIT_HAS_WEBVIEW2
  if (webview_controller_) {
    RECT bounds = {};
    GetClientRect(host_hwnd_, &bounds);
    webview_controller_->put_Bounds(bounds);
    webview_controller_->put_IsVisible(TRUE);
  }
#endif
}

void MusicKitPlugin::EmitError(const std::string& code,
                               const std::string& message) {
  if (!error_sink_) return;
  flutter::EncodableMap payload;
  payload[flutter::EncodableValue("code")] = flutter::EncodableValue(code);
  payload[flutter::EncodableValue("message")] =
      flutter::EncodableValue(message);
  error_sink_->Success(flutter::EncodableValue(payload));
}

void MusicKitPlugin::EnsureWebViewInitialized() {
#if MUSIC_KIT_HAS_WEBVIEW2
  if (webview_ready_ || webview_initializing_) return;
  webview_initializing_ = true;

  WNDCLASSW wc = {};
  wc.lpfnWndProc = MusicKitHostWndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = kHostWindowClass;
  RegisterClassW(&wc);

  host_hwnd_ = CreateWindowExW(
      WS_EX_TOOLWINDOW | WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE,
      kHostWindowClass, L"Apple Music Sign-In", WS_POPUP, 0, 0, 2, 2, nullptr,
      nullptr, GetModuleHandleW(nullptr), nullptr);
  if (host_hwnd_) {
    SetLayeredWindowAttributes(host_hwnd_, 0, 1, LWA_ALPHA);
    ShowWindow(host_hwnd_, SW_SHOWNOACTIVATE);
  }

  wchar_t temp_dir[MAX_PATH] = {0};
  GetTempPathW(MAX_PATH, temp_dir);
  std::wstring user_data = std::wstring(temp_dir) + L"GroovyBoxMusicKitWebView2";

  // Edge's default autoplay policy refuses audible playback without a user
  // gesture, and the play() call arrives over the bridge, not from a click
  // inside this page. The player lives in a hidden window too, so the
  // background-throttling switches keep the renderer decoding while it is not
  // on screen. Without these a queue resolves and then never starts.
  auto options = Microsoft::WRL::Make<CoreWebView2EnvironmentOptions>();
  options->put_AdditionalBrowserArguments(
      L"--autoplay-policy=no-user-gesture-required "
      L"--disable-background-media-suspend "
      L"--disable-background-timer-throttling "
      L"--disable-renderer-backgrounding "
      L"--disable-backgrounding-occluded-windows "
      L"--disable-features=CalculateNativeWinOcclusion,HardwareMediaKeyHandling");

  CreateCoreWebView2EnvironmentWithOptions(
      nullptr, user_data.c_str(), options.Get(),
      Microsoft::WRL::Callback<
          ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
          [this](HRESULT result, ICoreWebView2Environment* env) -> HRESULT {
            if (FAILED(result) || !env) {
              webview_initializing_ = false;
              EmitError("ERR_WEBVIEW_UNAVAILABLE",
                        "Failed to initialize WebView2 environment.");
              return S_OK;
            }
            webview_env_ = env;
            env->CreateCoreWebView2Controller(
                host_hwnd_,
                Microsoft::WRL::Callback<
                    ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                    [this](HRESULT ctrl_res,
                           ICoreWebView2Controller* controller) -> HRESULT {
                      if (FAILED(ctrl_res) || !controller) {
                        webview_initializing_ = false;
                        EmitError("ERR_WEBVIEW_UNAVAILABLE",
                                  "Failed to create WebView2 controller.");
                        return S_OK;
                      }
                      webview_controller_ = controller;
                      webview_controller_->get_CoreWebView2(&webview_);

                      ShowAuthWindow(auth_window_visible_);

                      Microsoft::WRL::ComPtr<ICoreWebView2_3> webview3;
                      if (SUCCEEDED(webview_.As(&webview3)) && webview3) {
                        std::wstring asset_dir = ResolvePlayerAssetDirectory();
                        webview3->SetVirtualHostNameToFolderMapping(
                            L"musickit.local", asset_dir.c_str(),
                            COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW);
                      }

                      EventRegistrationToken perm_token = {};
                      webview_->add_PermissionRequested(
                          Microsoft::WRL::Callback<
                              ICoreWebView2PermissionRequestedEventHandler>(
                              [](ICoreWebView2*,
                                 ICoreWebView2PermissionRequestedEventArgs*
                                     args) -> HRESULT {
                                COREWEBVIEW2_PERMISSION_KIND kind =
                                    COREWEBVIEW2_PERMISSION_KIND_UNKNOWN_PERMISSION;
                                if (SUCCEEDED(args->get_PermissionKind(&kind)) &&
                                    kind !=
                                        COREWEBVIEW2_PERMISSION_KIND_MICROPHONE &&
                                    kind !=
                                        COREWEBVIEW2_PERMISSION_KIND_CAMERA &&
                                    kind !=
                                        COREWEBVIEW2_PERMISSION_KIND_GEOLOCATION &&
                                    kind !=
                                        COREWEBVIEW2_PERMISSION_KIND_NOTIFICATIONS &&
                                    kind !=
                                        COREWEBVIEW2_PERMISSION_KIND_CLIPBOARD_READ) {
                                  args->put_State(
                                      COREWEBVIEW2_PERMISSION_STATE_ALLOW);
                                }
                                return S_OK;
                              })
                              .Get(),
                          &perm_token);

                      EventRegistrationToken msg_token = {};
                      webview_->add_WebMessageReceived(
                          Microsoft::WRL::Callback<
                              ICoreWebView2WebMessageReceivedEventHandler>(
                              [this](ICoreWebView2*,
                                     ICoreWebView2WebMessageReceivedEventArgs*
                                         args) -> HRESULT {
                                LPWSTR raw_msg = nullptr;
                                if (SUCCEEDED(
                                        args->TryGetWebMessageAsString(
                                            &raw_msg)) &&
                                    raw_msg) {
                                  std::string utf8 = WideToUtf8(raw_msg);
                                  CoTaskMemFree(raw_msg);
                                  OnBridgeMessage(utf8);
                                }
                                return S_OK;
                              })
                              .Get(),
                          &msg_token);

                      webview_->Navigate(
                          L"https://musickit.local/musickit_player.html");
                      return S_OK;
                    })
                    .Get());
            return S_OK;
          })
          .Get());
#else
  EmitError("ERR_WEBVIEW_UNAVAILABLE",
            "Windows WebView2 SDK was not linked at build time.");
#endif
}

void MusicKitPlugin::PostBridgeCommand(
    const std::string& type, const std::string& payload_json,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
    bool show_window_for_auth) {
#if !MUSIC_KIT_HAS_WEBVIEW2
  if (result) {
    result->Error("ERR_WEBVIEW_UNAVAILABLE",
                  "Windows WebView2 SDK was not linked at build time.");
  }
  return;
#else
  EnsureWebViewInitialized();

  std::string cmd_id = NextCommandId();
  if (result) {
    pending_requests_[cmd_id] = PendingRequest{type, std::move(result)};
  }

  std::string envelope = "{\"type\":\"" + JsonEscape(type) + "\",\"id\":\"" +
                         cmd_id + "\",\"payload\":" + payload_json + "}";

  if (show_window_for_auth) {
    ShowAuthWindow(true);
  }

  if (webview_ready_ && webview_) {
    std::wstring wide = Utf8ToWide(envelope);
    webview_->PostWebMessageAsJson(wide.c_str());
  } else {
    queued_messages_.push_back(envelope);
  }
#endif
}

void MusicKitPlugin::OnBridgeMessage(const std::string& raw_json) {
  std::string kind = ExtractJsonString(raw_json, "kind");
  if (kind == "event") {
    std::string type = ExtractJsonString(raw_json, "type");
    if (type == "HOST_LOADED") {
      webview_ready_ = true;
      webview_initializing_ = false;
#if MUSIC_KIT_HAS_WEBVIEW2
      if (!developer_token_.empty() && webview_) {
        std::string init_payload =
            "{\"developerToken\":\"" + JsonEscape(developer_token_) +
            "\",\"musicUserToken\":\"" + JsonEscape(music_user_token_) +
            "\",\"storefrontId\":\"" + JsonEscape(storefront_id_) +
            "\",\"appName\":\"" + JsonEscape(app_name_) +
            "\",\"appBuild\":\"" + JsonEscape(app_build_) + "\"}";
        std::string init_env = "{\"type\":\"INIT\",\"payload\":" +
                               init_payload + "}";
        webview_->PostWebMessageAsJson(Utf8ToWide(init_env).c_str());
      }
      if (webview_) {
        for (const auto& msg : queued_messages_) {
          webview_->PostWebMessageAsJson(Utf8ToWide(msg).c_str());
        }
        queued_messages_.clear();
      }
#endif
    } else if (type == "READY" || type == "AUTH_CHANGED") {
      is_authorized_ = ExtractJsonBool(raw_json, "isAuthorized", is_authorized_);
      std::string tok = ExtractJsonString(raw_json, "musicUserToken");
      if (!tok.empty()) music_user_token_ = tok;
      std::string sf = ExtractJsonString(raw_json, "storefrontId");
      if (!sf.empty()) storefront_id_ = sf;
      // The token string is only what was handed over; this flag is what
      // MusicKit JS accepted. A refused session streams previews, and the app
      // needs to hear that instead of a silent downgrade.
      if (is_authorized_) {
        auth_warning_sent_ = false;
      } else if (!music_user_token_.empty() && !auth_warning_sent_) {
        auth_warning_sent_ = true;
        EmitError("ERR_AUTH_REQUIRED",
                  "The Apple Music web player did not accept the stored "
                  "session, so it can only stream previews. Sign in again.");
      }
      if (is_authorized_) {
        ShowAuthWindow(false);
      }
      if (subscription_sink_) {
        flutter::EncodableMap sub;
        sub[flutter::EncodableValue("canPlayCatalogContent")] =
            flutter::EncodableValue(is_authorized_);
        sub[flutter::EncodableValue("hasCloudLibraryEnabled")] =
            flutter::EncodableValue(is_authorized_);
        sub[flutter::EncodableValue("canBecomeSubscriber")] =
            flutter::EncodableValue(!is_authorized_);
        subscription_sink_->Success(flutter::EncodableValue(sub));
      }
    } else if (type == "STATE_CHANGED") {
      current_playback_status_ =
          static_cast<int>(ExtractJsonNumber(raw_json, "playbackStatus", 0));
      current_repeat_mode_ =
          static_cast<int>(ExtractJsonNumber(raw_json, "repeatMode", 0));
      current_shuffle_mode_ =
          static_cast<int>(ExtractJsonNumber(raw_json, "shuffleMode", 0));
      double rate = ExtractJsonNumber(raw_json, "playbackRate", 1.0);
      if (player_state_sink_) {
        flutter::EncodableMap state;
        state[flutter::EncodableValue("playbackRate")] =
            flutter::EncodableValue(rate);
        state[flutter::EncodableValue("playbackStatus")] =
            flutter::EncodableValue(current_playback_status_);
        state[flutter::EncodableValue("repeatMode")] =
            flutter::EncodableValue(current_repeat_mode_);
        state[flutter::EncodableValue("shuffleMode")] =
            flutter::EncodableValue(current_shuffle_mode_);
        player_state_sink_->Success(flutter::EncodableValue(state));
      }
    } else if (type == "TIME_UPDATED") {
      current_playback_time_ =
          ExtractJsonNumber(raw_json, "currentPlaybackTime", 0.0);
      current_duration_ =
          ExtractJsonNumber(raw_json, "currentPlaybackDuration", 0.0);
    } else if (type == "ERROR") {
      std::string code = ExtractJsonString(raw_json, "code");
      std::string msg = ExtractJsonString(raw_json, "message");
      EmitError(code.empty() ? "ERR_BRIDGE" : code,
                msg.empty() ? "Apple Music WebView error" : msg);
    }
    return;
  }

  if (kind == "response") {
    std::string id = ExtractJsonString(raw_json, "id");
    auto it = pending_requests_.find(id);
    if (it == pending_requests_.end()) return;
    auto req = std::move(it->second);
    pending_requests_.erase(it);

    if (raw_json.find("\"error\"") != std::string::npos) {
      ShowAuthWindow(false);
      std::string code = ExtractJsonString(raw_json, "code");
      std::string msg = ExtractJsonString(raw_json, "message");
      req.result->Error(code.empty() ? "ERR_BRIDGE" : code,
                        msg.empty() ? "Bridge command failed" : msg);
      return;
    }

    if (req.command_type == "AUTHORIZE") {
      ShowAuthWindow(false);
      is_authorized_ = ExtractJsonBool(raw_json, "isAuthorized", false);
      std::string tok = ExtractJsonString(raw_json, "musicUserToken");
      if (!tok.empty()) music_user_token_ = tok;
      flutter::EncodableMap auth;
      auth[flutter::EncodableValue("status")] =
          flutter::EncodableValue(is_authorized_ ? 0 : 1);
      auth[flutter::EncodableValue("musicUserToken")] =
          flutter::EncodableValue(music_user_token_);
      req.result->Success(flutter::EncodableValue(auth));
    } else if (req.command_type == "GET_TIME") {
      current_playback_time_ =
          ExtractJsonNumber(raw_json, "currentPlaybackTime", 0.0);
      current_duration_ =
          ExtractJsonNumber(raw_json, "currentPlaybackDuration", 0.0);
      req.result->Success(flutter::EncodableValue(current_playback_time_));
    } else if (req.command_type == "GET_LYRICS") {
      std::string ttml = ExtractJsonString(raw_json, "ttml");
      if (ttml.empty()) {
        req.result->Success();
      } else {
        req.result->Success(flutter::EncodableValue(ttml));
      }
    } else {
      req.result->Success();
    }
  }
}

void MusicKitPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = method_call.method_name();

  if (method == "configure") {
    if (const auto* args =
            std::get_if<flutter::EncodableMap>(method_call.arguments())) {
      auto dev_it = args->find(flutter::EncodableValue("developerToken"));
      if (dev_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&dev_it->second)) {
          developer_token_ = *s;
        }
      }
      auto user_it = args->find(flutter::EncodableValue("musicUserToken"));
      if (user_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&user_it->second)) {
          // A token string is not proof of a session: MusicKit JS may refuse
          // it, and an unauthorized instance streams 30-second previews. The
          // READY/AUTH_CHANGED events carry the instance's own answer; only
          // that may mark the connection authorized.
          music_user_token_ = *s;
          auth_warning_sent_ = false;
        }
      }
      auto name_it = args->find(flutter::EncodableValue("appName"));
      if (name_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&name_it->second)) {
          app_name_ = *s;
        }
      }
      auto build_it = args->find(flutter::EncodableValue("appBuild"));
      if (build_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&build_it->second)) {
          app_build_ = *s;
        }
      }
      auto storefront_it = args->find(flutter::EncodableValue("storefrontId"));
      if (storefront_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&storefront_it->second)) {
          if (!s->empty()) storefront_id_ = *s;
        }
      }
    }
    std::string payload =
        "{\"developerToken\":\"" + JsonEscape(developer_token_) +
        "\",\"musicUserToken\":\"" + JsonEscape(music_user_token_) +
        "\",\"storefrontId\":\"" + JsonEscape(storefront_id_) +
        "\",\"appName\":\"" + JsonEscape(app_name_) + "\",\"appBuild\":\"" +
        JsonEscape(app_build_) + "\"}";
    PostBridgeCommand("INIT", payload, std::move(result));
    return;
  }

  if (method == "unauthorize") {
    is_authorized_ = false;
    music_user_token_.clear();
    PostBridgeCommand("UNAUTHORIZE", "{}", std::move(result));
    return;
  }

  if (method == "fetchLyrics") {
    std::string song_id;
    std::string storefront = storefront_id_;
    if (const auto* args =
            std::get_if<flutter::EncodableMap>(method_call.arguments())) {
      auto id_it = args->find(flutter::EncodableValue("songId"));
      if (id_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&id_it->second)) {
          song_id = *s;
        }
      }
      auto sf_it = args->find(flutter::EncodableValue("storefront"));
      if (sf_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&sf_it->second)) {
          if (!s->empty()) storefront = *s;
        }
      }
    }
    std::string payload = "{\"songId\":\"" + JsonEscape(song_id) +
                          "\",\"storefront\":\"" + JsonEscape(storefront) +
                          "\"}";
    PostBridgeCommand("GET_LYRICS", payload, std::move(result));
    return;
  }

  if (method == "authorizationStatus") {
    flutter::EncodableMap resp;
    resp[flutter::EncodableValue("status")] =
        flutter::EncodableValue(is_authorized_ ? 0 : 2);
    resp[flutter::EncodableValue("musicUserToken")] =
        flutter::EncodableValue(music_user_token_);
    result->Success(flutter::EncodableValue(resp));
    return;
  }

  if (method == "requestAuthorizationStatus") {
    if (is_authorized_ && !music_user_token_.empty()) {
      flutter::EncodableMap resp;
      resp[flutter::EncodableValue("status")] = flutter::EncodableValue(0);
      resp[flutter::EncodableValue("musicUserToken")] =
          flutter::EncodableValue(music_user_token_);
      result->Success(flutter::EncodableValue(resp));
      return;
    }
    PostBridgeCommand("AUTHORIZE", "{}", std::move(result),
                      /*show_window_for_auth=*/true);
    return;
  }

  if (method == "requestDeveloperToken") {
    result->Success(flutter::EncodableValue(developer_token_));
    return;
  }

  if (method == "requestUserToken") {
    if (!music_user_token_.empty()) {
      result->Success(flutter::EncodableValue(music_user_token_));
      return;
    }
    result->Error("ERR_AUTH_REQUIRED",
                  "Call requestAuthorizationStatus before requestUserToken.");
    return;
  }

  if (method == "currentCountryCode") {
    result->Success(flutter::EncodableValue(storefront_id_));
    return;
  }

  if (method == "isPreparedToPlay") {
    result->Success(flutter::EncodableValue(webview_ready_));
    return;
  }

  if (method == "playbackTime") {
    result->Success(flutter::EncodableValue(current_playback_time_));
    return;
  }

  if (method == "duration") {
    result->Success(flutter::EncodableValue(current_duration_));
    return;
  }

  if (method == "musicPlayerState") {
    flutter::EncodableMap state;
    state[flutter::EncodableValue("playbackRate")] =
        flutter::EncodableValue(1.0);
    state[flutter::EncodableValue("playbackStatus")] =
        flutter::EncodableValue(current_playback_status_);
    state[flutter::EncodableValue("repeatMode")] =
        flutter::EncodableValue(current_repeat_mode_);
    state[flutter::EncodableValue("shuffleMode")] =
        flutter::EncodableValue(current_shuffle_mode_);
    result->Success(flutter::EncodableValue(state));
    return;
  }

  if (method == "seekToPosition") {
    double seconds = 0.0;
    if (const auto* d = std::get_if<double>(method_call.arguments())) {
      seconds = *d;
    }
    char buf[96];
    std::snprintf(buf, sizeof(buf), "{\"seconds\":%.6f}", seconds);
    PostBridgeCommand("SEEK", buf, std::move(result));
    return;
  }

  if (method == "setVolume") {
    double vol = 1.0;
    if (const auto* d = std::get_if<double>(method_call.arguments())) {
      vol = std::clamp(*d, 0.0, 1.0);
    }
    char buf[96];
    std::snprintf(buf, sizeof(buf), "{\"volume\":%.4f}", vol);
    PostBridgeCommand("SET_VOLUME", buf, std::move(result));
    return;
  }

  if (method == "play") {
    PostBridgeCommand("PLAY", "{}", std::move(result));
    return;
  }
  if (method == "pause") {
    PostBridgeCommand("PAUSE", "{}", std::move(result));
    return;
  }
  if (method == "stop") {
    PostBridgeCommand("STOP", "{}", std::move(result));
    return;
  }
  if (method == "clearQueue") {
    PostBridgeCommand("CLEAR_QUEUE", "{}", std::move(result));
    return;
  }
  if (method == "prepareToPlay") {
    EnsureWebViewInitialized();
    result->Success();
    return;
  }
  if (method == "restartCurrentEntry") {
    PostBridgeCommand("RESTART", "{}", std::move(result));
    return;
  }
  if (method == "skipToNextEntry") {
    PostBridgeCommand("NEXT", "{}", std::move(result));
    return;
  }
  if (method == "skipToPreviousEntry") {
    PostBridgeCommand("PREV", "{}", std::move(result));
    return;
  }

  if (method == "setQueue" || method == "setQueueWithItems") {
    std::string payload = "{}";
    if (const auto* args =
            std::get_if<flutter::EncodableMap>(method_call.arguments())) {
      std::string item_type = "songs";
      auto type_it = args->find(flutter::EncodableValue("type"));
      if (type_it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&type_it->second)) {
          item_type = *s;
        }
      }
      int starting_at = 0;
      auto start_it = args->find(flutter::EncodableValue("startingAt"));
      if (start_it != args->end()) {
        if (const auto* i = std::get_if<int32_t>(&start_it->second)) {
          starting_at = *i;
        }
      }
      std::string items_json = "[]";
      if (method == "setQueue") {
        auto item_it = args->find(flutter::EncodableValue("item"));
        if (item_it != args->end()) {
          items_json = "[" + EncodableToJson(item_it->second) + "]";
        }
      } else {
        auto items_it = args->find(flutter::EncodableValue("items"));
        if (items_it != args->end()) {
          items_json = EncodableToJson(items_it->second);
        }
      }
      payload = "{\"itemType\":\"" + JsonEscape(item_type) +
                "\",\"startingAt\":" + std::to_string(starting_at) +
                ",\"items\":" + items_json + "}";
    }
    PostBridgeCommand("SET_QUEUE", payload, std::move(result));
    return;
  }

  if (method == "repeatMode") {
    result->Success(flutter::EncodableValue(current_repeat_mode_));
    return;
  }
  if (method == "setRepeatMode") {
    int mode = 0;
    if (const auto* i = std::get_if<int32_t>(method_call.arguments())) {
      mode = *i;
    }
    current_repeat_mode_ = mode;
    PostBridgeCommand("SET_REPEAT_MODE",
                      "{\"mode\":" + std::to_string(mode) + "}",
                      std::move(result));
    return;
  }
  if (method == "toggleRepeatMode") {
    current_repeat_mode_ = (current_repeat_mode_ + 1) % 3;
    PostBridgeCommand("SET_REPEAT_MODE",
                      "{\"mode\":" + std::to_string(current_repeat_mode_) +
                          "}",
                      nullptr);
    result->Success(flutter::EncodableValue(current_repeat_mode_));
    return;
  }

  if (method == "shuffleMode") {
    result->Success(flutter::EncodableValue(current_shuffle_mode_));
    return;
  }
  if (method == "setShuffleMode") {
    int mode = 0;
    if (const auto* i = std::get_if<int32_t>(method_call.arguments())) {
      mode = *i;
    }
    current_shuffle_mode_ = mode ? 1 : 0;
    PostBridgeCommand("SET_SHUFFLE_MODE",
                      "{\"mode\":" + std::to_string(current_shuffle_mode_) +
                          "}",
                      std::move(result));
    return;
  }
  if (method == "toggleShuffleMode") {
    current_shuffle_mode_ = current_shuffle_mode_ == 0 ? 1 : 0;
    PostBridgeCommand("SET_SHUFFLE_MODE",
                      "{\"mode\":" + std::to_string(current_shuffle_mode_) +
                          "}",
                      nullptr);
    result->Success(flutter::EncodableValue(current_shuffle_mode_));
    return;
  }

  result->NotImplemented();
}

}  // namespace music_kit

void MusicKitPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  music_kit::MusicKitPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
