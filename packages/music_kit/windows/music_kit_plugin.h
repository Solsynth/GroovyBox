#ifndef FLUTTER_PLUGIN_MUSIC_KIT_PLUGIN_H_
#define FLUTTER_PLUGIN_MUSIC_KIT_PLUGIN_H_

#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <windows.h>

#include <map>
#include <memory>
#include <string>
#include <vector>

#if MUSIC_KIT_HAS_WEBVIEW2
#include <WebView2.h>
#include <wrl.h>
#endif

namespace music_kit {

class MusicKitPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  explicit MusicKitPlugin(flutter::PluginRegistrarWindows* registrar);
  virtual ~MusicKitPlugin();

  MusicKitPlugin(const MusicKitPlugin&) = delete;
  MusicKitPlugin& operator=(const MusicKitPlugin&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void EnsureWebViewInitialized();
  void PostBridgeCommand(
      const std::string& type,
      const std::string& payload_json,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
      bool show_window_for_auth = false);
  void OnBridgeMessage(const std::string& raw_json);

  void ShowAuthWindow(bool show);
  void EmitError(const std::string& code, const std::string& message);

  std::wstring ResolvePlayerAssetDirectory() const;
  std::string NextCommandId();

  flutter::PluginRegistrarWindows* registrar_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      method_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
      player_state_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
      player_queue_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
      subscription_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
      error_channel_;

  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>
      player_state_sink_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>
      player_queue_sink_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>
      subscription_sink_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> error_sink_;

  std::string developer_token_;
  std::string music_user_token_;
  std::string app_name_ = "GroovyBox";
  std::string app_build_ = "1.0.0";
  std::string storefront_id_ = "us";
  bool is_authorized_ = false;
  bool auth_warning_sent_ = false;
  double current_playback_time_ = 0.0;
  double current_duration_ = 0.0;
  int current_playback_status_ = 0;
  int current_repeat_mode_ = 0;
  int current_shuffle_mode_ = 0;

  uint64_t next_id_ = 1;
  bool webview_ready_ = false;
  bool webview_initializing_ = false;
  bool auth_window_visible_ = false;
  HWND host_hwnd_ = nullptr;

  struct PendingRequest {
    std::string command_type;
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
  };
  std::map<std::string, PendingRequest> pending_requests_;
  std::vector<std::string> queued_messages_;

#if MUSIC_KIT_HAS_WEBVIEW2
  Microsoft::WRL::ComPtr<ICoreWebView2Environment> webview_env_;
  Microsoft::WRL::ComPtr<ICoreWebView2Controller> webview_controller_;
  Microsoft::WRL::ComPtr<ICoreWebView2> webview_;
#endif
};

}  // namespace music_kit

#endif  // FLUTTER_PLUGIN_MUSIC_KIT_PLUGIN_H_
