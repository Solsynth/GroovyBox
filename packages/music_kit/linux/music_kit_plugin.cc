#include "include/music_kit/music_kit_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <limits.h>
#include <unistd.h>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>

#if MUSIC_KIT_HAS_WEBKITGTK
#include <webkit2/webkit2.h>
#endif

#define MUSIC_KIT_PLUGIN(obj) \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), music_kit_plugin_get_type(), \
                              MusicKitPlugin))

struct PendingCall {
  std::string command_type;
  FlMethodCall* method_call;
};

struct _MusicKitPlugin {
  GObject parent_instance;

  FlMethodChannel* method_channel;
  FlEventChannel* player_state_channel;
  FlEventChannel* player_queue_channel;
  FlEventChannel* subscription_channel;
  FlEventChannel* error_channel;

  bool player_state_listening;
  bool player_queue_listening;
  bool subscription_listening;
  bool error_listening;

  std::string developer_token;
  std::string music_user_token;
  std::string app_name;
  std::string app_build;
  std::string storefront_id;
  bool is_authorized;
  bool auth_warning_sent;
  double current_playback_time;
  double current_duration;
  int current_playback_status;
  int current_repeat_mode;
  int current_shuffle_mode;

  uint64_t next_id;
  bool webview_ready;
  GtkWidget* host_window;
#if MUSIC_KIT_HAS_WEBKITGTK
  WebKitWebView* webview;
#endif
  std::map<std::string, PendingCall>* pending_calls;
  std::vector<std::string>* queued_commands;
};

G_DEFINE_TYPE(MusicKitPlugin, music_kit_plugin, g_object_get_type())

namespace {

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
      result.push_back(json[pos++]);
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

std::string FlValueToJson(FlValue* val) {
  if (!val) return "null";
  switch (fl_value_get_type(val)) {
    case FL_VALUE_TYPE_NULL:
      return "null";
    case FL_VALUE_TYPE_BOOL:
      return fl_value_get_bool(val) ? "true" : "false";
    case FL_VALUE_TYPE_INT:
      return std::to_string(fl_value_get_int(val));
    case FL_VALUE_TYPE_FLOAT: {
      char buf[64];
      std::snprintf(buf, sizeof(buf), "%.6g", fl_value_get_float(val));
      return buf;
    }
    case FL_VALUE_TYPE_STRING:
      return "\"" + JsonEscape(fl_value_get_string(val)) + "\"";
    case FL_VALUE_TYPE_LIST: {
      std::string out = "[";
      size_t len = fl_value_get_length(val);
      for (size_t i = 0; i < len; ++i) {
        if (i > 0) out += ",";
        out += FlValueToJson(fl_value_get_list_value(val, i));
      }
      out += "]";
      return out;
    }
    case FL_VALUE_TYPE_MAP: {
      std::string out = "{";
      size_t len = fl_value_get_length(val);
      bool first = true;
      for (size_t i = 0; i < len; ++i) {
        FlValue* k = fl_value_get_map_key(val, i);
        if (fl_value_get_type(k) != FL_VALUE_TYPE_STRING) continue;
        if (!first) out += ",";
        first = false;
        out += "\"" + JsonEscape(fl_value_get_string(k)) + "\":" +
               FlValueToJson(fl_value_get_map_value(val, i));
      }
      out += "}";
      return out;
    }
    default:
      return "null";
  }
}

std::string ResolvePlayerAssetUri() {
  char exe_path[PATH_MAX] = {0};
  ssize_t len = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
  if (len <= 0) return "";
  exe_path[len] = '\0';
  std::string dir(exe_path);
  size_t slash = dir.find_last_of('/');
  if (slash != std::string::npos) {
    dir = dir.substr(0, slash);
  }
  return "file://" + dir +
         "/data/flutter_assets/packages/music_kit/assets/musickit_player.html";
}

void EmitError(MusicKitPlugin* self, const std::string& code,
               const std::string& message) {
  if (!self->error_listening || !self->error_channel) return;
  g_autoptr(FlValue) payload = fl_value_new_map();
  fl_value_set_string_take(payload, "code", fl_value_new_string(code.c_str()));
  fl_value_set_string_take(payload, "message",
                           fl_value_new_string(message.c_str()));
  fl_event_channel_send(self->error_channel, payload, nullptr, nullptr);
}

#if MUSIC_KIT_HAS_WEBKITGTK
void EvalBridgeEnvelope(MusicKitPlugin* self, const std::string& envelope) {
  if (!self->webview) return;
  std::string js = "window.__musicKitReceive && window.__musicKitReceive(" +
                   envelope + ");";
  webkit_web_view_evaluate_javascript(self->webview, js.c_str(),
                                      static_cast<gssize>(js.length()),
                                      nullptr, nullptr, nullptr, nullptr,
                                      nullptr);
}

void HandleBridgeMessage(MusicKitPlugin* self, const std::string& raw_json) {
  std::string kind = ExtractJsonString(raw_json, "kind");
  if (kind == "event") {
    std::string type = ExtractJsonString(raw_json, "type");
    if (type == "HOST_LOADED") {
      self->webview_ready = true;
      if (!self->developer_token.empty()) {
        std::string init_env =
            "{\"type\":\"INIT\",\"payload\":{\"developerToken\":\"" +
            JsonEscape(self->developer_token) + "\",\"musicUserToken\":\"" +
            JsonEscape(self->music_user_token) + "\",\"storefrontId\":\"" +
            JsonEscape(self->storefront_id) + "\",\"appName\":\"" +
            JsonEscape(self->app_name) + "\",\"appBuild\":\"" +
            JsonEscape(self->app_build) + "\"}}";
        EvalBridgeEnvelope(self, init_env);
      }
      for (const auto& cmd : *self->queued_commands) {
        EvalBridgeEnvelope(self, cmd);
      }
      self->queued_commands->clear();
    } else if (type == "READY" || type == "AUTH_CHANGED") {
      self->is_authorized =
          ExtractJsonBool(raw_json, "isAuthorized", self->is_authorized);
      std::string tok = ExtractJsonString(raw_json, "musicUserToken");
      if (!tok.empty()) self->music_user_token = tok;
      std::string sf = ExtractJsonString(raw_json, "storefrontId");
      if (!sf.empty()) self->storefront_id = sf;
      if (self->is_authorized && self->host_window) {
        gtk_widget_hide(self->host_window);
      }
      // A token in hand proves nothing: MusicKit JS only reports whether it
      // accepted it here. An instance that did not accept it streams previews.
      if (self->is_authorized) {
        self->auth_warning_sent = false;
      } else if (!self->music_user_token.empty() && !self->auth_warning_sent) {
        self->auth_warning_sent = true;
        EmitError(self, "ERR_AUTH_REQUIRED",
                  "The Apple Music web player did not accept the stored "
                  "session, so it can only stream previews. Sign in again.");
      }
    } else if (type == "STATE_CHANGED") {
      self->current_playback_status =
          static_cast<int>(ExtractJsonNumber(raw_json, "playbackStatus", 0));
      self->current_repeat_mode =
          static_cast<int>(ExtractJsonNumber(raw_json, "repeatMode", 0));
      self->current_shuffle_mode =
          static_cast<int>(ExtractJsonNumber(raw_json, "shuffleMode", 0));
      double rate = ExtractJsonNumber(raw_json, "playbackRate", 1.0);
      if (self->player_state_listening && self->player_state_channel) {
        g_autoptr(FlValue) state = fl_value_new_map();
        fl_value_set_string_take(state, "playbackRate",
                                 fl_value_new_float(rate));
        fl_value_set_string_take(
            state, "playbackStatus",
            fl_value_new_int(self->current_playback_status));
        fl_value_set_string_take(state, "repeatMode",
                                 fl_value_new_int(self->current_repeat_mode));
        fl_value_set_string_take(state, "shuffleMode",
                                 fl_value_new_int(self->current_shuffle_mode));
        fl_event_channel_send(self->player_state_channel, state, nullptr,
                              nullptr);
      }
    } else if (type == "TIME_UPDATED") {
      self->current_playback_time =
          ExtractJsonNumber(raw_json, "currentPlaybackTime", 0.0);
      self->current_duration =
          ExtractJsonNumber(raw_json, "currentPlaybackDuration", 0.0);
    } else if (type == "ERROR") {
      EmitError(self, ExtractJsonString(raw_json, "code"),
                ExtractJsonString(raw_json, "message"));
    }
    return;
  }

  if (kind == "response") {
    std::string id = ExtractJsonString(raw_json, "id");
    auto it = self->pending_calls->find(id);
    if (it == self->pending_calls->end()) return;
    PendingCall pending = it->second;
    self->pending_calls->erase(it);

    if (raw_json.find("\"error\"") != std::string::npos) {
      if (self->host_window) gtk_widget_hide(self->host_window);
      std::string code = ExtractJsonString(raw_json, "code");
      std::string msg = ExtractJsonString(raw_json, "message");
      g_autoptr(FlMethodResponse) resp = FL_METHOD_RESPONSE(
          fl_method_error_response_new(code.empty() ? "ERR_BRIDGE" : code.c_str(),
                                       msg.empty() ? "Bridge error" : msg.c_str(),
                                       nullptr));
      fl_method_call_respond(pending.method_call, resp, nullptr);
      g_object_unref(pending.method_call);
      return;
    }

    if (pending.command_type == "AUTHORIZE") {
      if (self->host_window) gtk_widget_hide(self->host_window);
      self->is_authorized = ExtractJsonBool(raw_json, "isAuthorized", false);
      std::string tok = ExtractJsonString(raw_json, "musicUserToken");
      if (!tok.empty()) self->music_user_token = tok;
      g_autoptr(FlValue) auth = fl_value_new_map();
      fl_value_set_string_take(auth, "status",
                               fl_value_new_int(self->is_authorized ? 0 : 1));
      fl_value_set_string_take(
          auth, "musicUserToken",
          fl_value_new_string(self->music_user_token.c_str()));
      g_autoptr(FlMethodResponse) resp =
          FL_METHOD_RESPONSE(fl_method_success_response_new(auth));
      fl_method_call_respond(pending.method_call, resp, nullptr);
    } else if (pending.command_type == "GET_LYRICS") {
      std::string ttml = ExtractJsonString(raw_json, "ttml");
      g_autoptr(FlValue) val =
          ttml.empty() ? nullptr : fl_value_new_string(ttml.c_str());
      g_autoptr(FlMethodResponse) resp =
          FL_METHOD_RESPONSE(fl_method_success_response_new(val));
      fl_method_call_respond(pending.method_call, resp, nullptr);
    } else {
      g_autoptr(FlMethodResponse) resp =
          FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
      fl_method_call_respond(pending.method_call, resp, nullptr);
    }
    g_object_unref(pending.method_call);
  }
}

void OnScriptMessageReceived(WebKitUserContentManager*,
                             WebKitJavascriptResult* js_result,
                             gpointer user_data) {
  auto* self = MUSIC_KIT_PLUGIN(user_data);
  JSCValue* value = webkit_javascript_result_get_js_value(js_result);
  if (jsc_value_is_string(value)) {
    gchar* str = jsc_value_to_string(value);
    if (str) {
      HandleBridgeMessage(self, str);
      g_free(str);
    }
  }
}

void EnsureWebView(MusicKitPlugin* self) {
  if (self->webview) return;

  self->host_window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_title(GTK_WINDOW(self->host_window), "Apple Music Sign-In");
  gtk_window_set_default_size(GTK_WINDOW(self->host_window), 520, 680);
  g_signal_connect(self->host_window, "delete-event",
                   G_CALLBACK(gtk_widget_hide_on_delete), nullptr);

  WebKitUserContentManager* manager = webkit_user_content_manager_new();
  g_signal_connect(manager, "script-message-received::musicKitBridge",
                   G_CALLBACK(OnScriptMessageReceived), self);
  webkit_user_content_manager_register_script_message_handler(
      manager, "musicKitBridge");

  self->webview = WEBKIT_WEB_VIEW(
      webkit_web_view_new_with_user_content_manager(manager));
  WebKitSettings* settings = webkit_web_view_get_settings(self->webview);
  webkit_settings_set_enable_encrypted_media(settings, TRUE);
  webkit_settings_set_enable_mediasource(settings, TRUE);
  webkit_settings_set_enable_media_stream(settings, TRUE);
  // Playback is started from a bridge command, not a click inside this page,
  // so WebKit's gesture requirement would refuse to start the track.
  webkit_settings_set_media_playback_requires_user_gesture(settings, FALSE);
  webkit_settings_set_media_playback_allows_inline(settings, TRUE);

  gtk_container_add(GTK_CONTAINER(self->host_window),
                    GTK_WIDGET(self->webview));

  std::string uri = ResolvePlayerAssetUri();
  if (!uri.empty()) {
    webkit_web_view_load_uri(self->webview, uri.c_str());
  }
}
#endif

void PostCommand(MusicKitPlugin* self, const std::string& type,
                 const std::string& payload_json, FlMethodCall* method_call,
                 bool show_window = false) {
#if !MUSIC_KIT_HAS_WEBKITGTK
  if (method_call) {
    g_autoptr(FlMethodResponse) resp = FL_METHOD_RESPONSE(
        fl_method_error_response_new(
            "ERR_WEBVIEW_UNAVAILABLE",
            "Linux WebKitGTK was not available at build time.", nullptr));
    fl_method_call_respond(method_call, resp, nullptr);
  }
  return;
#else
  EnsureWebView(self);
  std::string id = "linux-" + std::to_string(self->next_id++);
  if (method_call) {
    g_object_ref(method_call);
    (*self->pending_calls)[id] = PendingCall{type, method_call};
  }
  std::string envelope = "{\"type\":\"" + JsonEscape(type) + "\",\"id\":\"" +
                         id + "\",\"payload\":" + payload_json + "}";
  if (show_window && self->host_window) {
    gtk_widget_show_all(self->host_window);
  }
  if (self->webview_ready) {
    EvalBridgeEnvelope(self, envelope);
  } else {
    self->queued_commands->push_back(envelope);
  }
#endif
}

}  // namespace

static void music_kit_plugin_handle_method_call(MusicKitPlugin* self,
                                                FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (strcmp(method, "configure") == 0) {
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* dev = fl_value_lookup_string(args, "developerToken");
      if (dev && fl_value_get_type(dev) == FL_VALUE_TYPE_STRING) {
        self->developer_token = fl_value_get_string(dev);
      }
      FlValue* user = fl_value_lookup_string(args, "musicUserToken");
      if (user && fl_value_get_type(user) == FL_VALUE_TYPE_STRING) {
        // Storing a token is not the same as MusicKit JS accepting it; the
        // READY/AUTH_CHANGED events report the instance's own verdict, and an
        // unauthorized instance only streams previews.
        self->music_user_token = fl_value_get_string(user);
        self->auth_warning_sent = false;
      }
      FlValue* name = fl_value_lookup_string(args, "appName");
      if (name && fl_value_get_type(name) == FL_VALUE_TYPE_STRING) {
        self->app_name = fl_value_get_string(name);
      }
      FlValue* build = fl_value_lookup_string(args, "appBuild");
      if (build && fl_value_get_type(build) == FL_VALUE_TYPE_STRING) {
        self->app_build = fl_value_get_string(build);
      }
      FlValue* storefront = fl_value_lookup_string(args, "storefrontId");
      if (storefront && fl_value_get_type(storefront) == FL_VALUE_TYPE_STRING) {
        const char* value = fl_value_get_string(storefront);
        if (value && value[0]) self->storefront_id = value;
      }
    }
    std::string payload =
        "{\"developerToken\":\"" + JsonEscape(self->developer_token) +
        "\",\"musicUserToken\":\"" + JsonEscape(self->music_user_token) +
        "\",\"storefrontId\":\"" + JsonEscape(self->storefront_id) +
        "\",\"appName\":\"" + JsonEscape(self->app_name) +
        "\",\"appBuild\":\"" + JsonEscape(self->app_build) + "\"}";
    PostCommand(self, "INIT", payload, method_call);
    return;
  }

  if (strcmp(method, "unauthorize") == 0) {
    self->is_authorized = false;
    self->music_user_token.clear();
    PostCommand(self, "UNAUTHORIZE", "{}", method_call);
    return;
  }

  if (strcmp(method, "fetchLyrics") == 0) {
    std::string song_id;
    std::string storefront = self->storefront_id;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* id = fl_value_lookup_string(args, "songId");
      if (id && fl_value_get_type(id) == FL_VALUE_TYPE_STRING) {
        song_id = fl_value_get_string(id);
      }
      FlValue* sf = fl_value_lookup_string(args, "storefront");
      if (sf && fl_value_get_type(sf) == FL_VALUE_TYPE_STRING) {
        std::string s = fl_value_get_string(sf);
        if (!s.empty()) storefront = s;
      }
    }
    std::string payload = "{\"songId\":\"" + JsonEscape(song_id) +
                          "\",\"storefront\":\"" + JsonEscape(storefront) +
                          "\"}";
    PostCommand(self, "GET_LYRICS", payload, method_call);
    return;
  }

  if (strcmp(method, "authorizationStatus") == 0) {
    g_autoptr(FlValue) resp_val = fl_value_new_map();
    fl_value_set_string_take(resp_val, "status",
                             fl_value_new_int(self->is_authorized ? 0 : 2));
    fl_value_set_string_take(
        resp_val, "musicUserToken",
        fl_value_new_string(self->music_user_token.c_str()));
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(resp_val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "requestAuthorizationStatus") == 0) {
    if (self->is_authorized && !self->music_user_token.empty()) {
      g_autoptr(FlValue) resp_val = fl_value_new_map();
      fl_value_set_string_take(resp_val, "status", fl_value_new_int(0));
      fl_value_set_string_take(
          resp_val, "musicUserToken",
          fl_value_new_string(self->music_user_token.c_str()));
      g_autoptr(FlMethodResponse) resp =
          FL_METHOD_RESPONSE(fl_method_success_response_new(resp_val));
      fl_method_call_respond(method_call, resp, nullptr);
      return;
    }
    PostCommand(self, "AUTHORIZE", "{}", method_call, /*show_window=*/true);
    return;
  }

  if (strcmp(method, "requestDeveloperToken") == 0) {
    g_autoptr(FlValue) val = fl_value_new_string(self->developer_token.c_str());
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "requestUserToken") == 0) {
    g_autoptr(FlValue) val =
        fl_value_new_string(self->music_user_token.c_str());
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "currentCountryCode") == 0) {
    g_autoptr(FlValue) val = fl_value_new_string(self->storefront_id.c_str());
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "isPreparedToPlay") == 0) {
    g_autoptr(FlValue) val = fl_value_new_bool(self->webview_ready);
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "playbackTime") == 0) {
    g_autoptr(FlValue) val = fl_value_new_float(self->current_playback_time);
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "duration") == 0) {
    g_autoptr(FlValue) val = fl_value_new_float(self->current_duration);
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "musicPlayerState") == 0) {
    g_autoptr(FlValue) state = fl_value_new_map();
    fl_value_set_string_take(state, "playbackRate", fl_value_new_float(1.0));
    fl_value_set_string_take(state, "playbackStatus",
                             fl_value_new_int(self->current_playback_status));
    fl_value_set_string_take(state, "repeatMode",
                             fl_value_new_int(self->current_repeat_mode));
    fl_value_set_string_take(state, "shuffleMode",
                             fl_value_new_int(self->current_shuffle_mode));
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(state));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  if (strcmp(method, "seekToPosition") == 0) {
    double secs = (args && fl_value_get_type(args) == FL_VALUE_TYPE_FLOAT)
                      ? fl_value_get_float(args)
                      : 0.0;
    char buf[96];
    std::snprintf(buf, sizeof(buf), "{\"seconds\":%.6f}", secs);
    PostCommand(self, "SEEK", buf, method_call);
    return;
  }

  if (strcmp(method, "setVolume") == 0) {
    double vol = (args && fl_value_get_type(args) == FL_VALUE_TYPE_FLOAT)
                     ? std::clamp(fl_value_get_float(args), 0.0, 1.0)
                     : 1.0;
    char buf[96];
    std::snprintf(buf, sizeof(buf), "{\"volume\":%.4f}", vol);
    PostCommand(self, "SET_VOLUME", buf, method_call);
    return;
  }

  if (strcmp(method, "play") == 0) {
    PostCommand(self, "PLAY", "{}", method_call);
    return;
  }
  if (strcmp(method, "pause") == 0) {
    PostCommand(self, "PAUSE", "{}", method_call);
    return;
  }
  if (strcmp(method, "stop") == 0) {
    PostCommand(self, "STOP", "{}", method_call);
    return;
  }
  if (strcmp(method, "clearQueue") == 0) {
    PostCommand(self, "CLEAR_QUEUE", "{}", method_call);
    return;
  }
  if (strcmp(method, "restartCurrentEntry") == 0) {
    PostCommand(self, "RESTART", "{}", method_call);
    return;
  }
  if (strcmp(method, "skipToNextEntry") == 0) {
    PostCommand(self, "NEXT", "{}", method_call);
    return;
  }
  if (strcmp(method, "skipToPreviousEntry") == 0) {
    PostCommand(self, "PREV", "{}", method_call);
    return;
  }

  if (strcmp(method, "setQueue") == 0 ||
      strcmp(method, "setQueueWithItems") == 0) {
    std::string item_type = "songs";
    int starting_at = 0;
    std::string items_json = "[]";
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* t = fl_value_lookup_string(args, "type");
      if (t && fl_value_get_type(t) == FL_VALUE_TYPE_STRING) {
        item_type = fl_value_get_string(t);
      }
      FlValue* s = fl_value_lookup_string(args, "startingAt");
      if (s && fl_value_get_type(s) == FL_VALUE_TYPE_INT) {
        starting_at = static_cast<int>(fl_value_get_int(s));
      }
      if (strcmp(method, "setQueue") == 0) {
        FlValue* item = fl_value_lookup_string(args, "item");
        if (item) items_json = "[" + FlValueToJson(item) + "]";
      } else {
        FlValue* items = fl_value_lookup_string(args, "items");
        if (items) items_json = FlValueToJson(items);
      }
    }
    std::string payload = "{\"itemType\":\"" + JsonEscape(item_type) +
                          "\",\"startingAt\":" + std::to_string(starting_at) +
                          ",\"items\":" + items_json + "}";
    PostCommand(self, "SET_QUEUE", payload, method_call);
    return;
  }

  if (strcmp(method, "repeatMode") == 0) {
    g_autoptr(FlValue) val = fl_value_new_int(self->current_repeat_mode);
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }
  if (strcmp(method, "setRepeatMode") == 0) {
    int mode = (args && fl_value_get_type(args) == FL_VALUE_TYPE_INT)
                   ? static_cast<int>(fl_value_get_int(args))
                   : 0;
    self->current_repeat_mode = mode;
    PostCommand(self, "SET_REPEAT_MODE",
                "{\"mode\":" + std::to_string(mode) + "}", method_call);
    return;
  }
  if (strcmp(method, "toggleRepeatMode") == 0) {
    self->current_repeat_mode = (self->current_repeat_mode + 1) % 3;
    PostCommand(self, "SET_REPEAT_MODE",
                "{\"mode\":" + std::to_string(self->current_repeat_mode) + "}",
                nullptr);
    g_autoptr(FlValue) val = fl_value_new_int(self->current_repeat_mode);
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }
  if (strcmp(method, "shuffleMode") == 0) {
    g_autoptr(FlValue) val = fl_value_new_int(self->current_shuffle_mode);
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }
  if (strcmp(method, "setShuffleMode") == 0) {
    int mode = (args && fl_value_get_type(args) == FL_VALUE_TYPE_INT)
                   ? static_cast<int>(fl_value_get_int(args))
                   : 0;
    self->current_shuffle_mode = mode ? 1 : 0;
    PostCommand(self, "SET_SHUFFLE_MODE",
                "{\"mode\":" + std::to_string(self->current_shuffle_mode) + "}",
                method_call);
    return;
  }
  if (strcmp(method, "toggleShuffleMode") == 0) {
    self->current_shuffle_mode = self->current_shuffle_mode == 0 ? 1 : 0;
    PostCommand(self, "SET_SHUFFLE_MODE",
                "{\"mode\":" + std::to_string(self->current_shuffle_mode) + "}",
                nullptr);
    g_autoptr(FlValue) val = fl_value_new_int(self->current_shuffle_mode);
    g_autoptr(FlMethodResponse) resp =
        FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  g_autoptr(FlMethodResponse) resp =
      FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  fl_method_call_respond(method_call, resp, nullptr);
}

static void method_call_cb(FlMethodChannel*, FlMethodCall* method_call,
                           gpointer user_data) {
  music_kit_plugin_handle_method_call(MUSIC_KIT_PLUGIN(user_data), method_call);
}

static FlMethodErrorResponse* state_listen_cb(FlEventChannel*, FlValue*,
                                              gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->player_state_listening = true;
  return nullptr;
}
static FlMethodErrorResponse* state_cancel_cb(FlEventChannel*, FlValue*,
                                              gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->player_state_listening = false;
  return nullptr;
}

static FlMethodErrorResponse* queue_listen_cb(FlEventChannel*, FlValue*,
                                              gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->player_queue_listening = true;
  return nullptr;
}
static FlMethodErrorResponse* queue_cancel_cb(FlEventChannel*, FlValue*,
                                              gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->player_queue_listening = false;
  return nullptr;
}

static FlMethodErrorResponse* sub_listen_cb(FlEventChannel*, FlValue*,
                                            gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->subscription_listening = true;
  return nullptr;
}
static FlMethodErrorResponse* sub_cancel_cb(FlEventChannel*, FlValue*,
                                            gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->subscription_listening = false;
  return nullptr;
}

static FlMethodErrorResponse* err_listen_cb(FlEventChannel*, FlValue*,
                                            gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->error_listening = true;
  return nullptr;
}
static FlMethodErrorResponse* err_cancel_cb(FlEventChannel*, FlValue*,
                                            gpointer user_data) {
  MUSIC_KIT_PLUGIN(user_data)->error_listening = false;
  return nullptr;
}

static void music_kit_plugin_dispose(GObject* object) {
  MusicKitPlugin* self = MUSIC_KIT_PLUGIN(object);
  g_clear_object(&self->method_channel);
  g_clear_object(&self->player_state_channel);
  g_clear_object(&self->player_queue_channel);
  g_clear_object(&self->subscription_channel);
  g_clear_object(&self->error_channel);
  if (self->host_window) {
    gtk_widget_destroy(self->host_window);
    self->host_window = nullptr;
  }
  delete self->pending_calls;
  self->pending_calls = nullptr;
  delete self->queued_commands;
  self->queued_commands = nullptr;
  G_OBJECT_CLASS(music_kit_plugin_parent_class)->dispose(object);
}

static void music_kit_plugin_class_init(MusicKitPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = music_kit_plugin_dispose;
}

static void music_kit_plugin_init(MusicKitPlugin* self) {
  self->app_name = "GroovyBox";
  self->app_build = "1.0.0";
  self->storefront_id = "us";
  self->is_authorized = false;
  self->auth_warning_sent = false;
  self->current_playback_time = 0.0;
  self->current_duration = 0.0;
  self->current_playback_status = 0;
  self->current_repeat_mode = 0;
  self->current_shuffle_mode = 0;
  self->next_id = 1;
  self->webview_ready = false;
  self->host_window = nullptr;
#if MUSIC_KIT_HAS_WEBKITGTK
  self->webview = nullptr;
#endif
  self->pending_calls = new std::map<std::string, PendingCall>();
  self->queued_commands = new std::vector<std::string>();
}

void music_kit_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  MusicKitPlugin* plugin = MUSIC_KIT_PLUGIN(
      g_object_new(music_kit_plugin_get_type(), nullptr));

  FlBinaryMessenger* messenger = fl_plugin_registrar_get_messenger(registrar);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();

  plugin->method_channel = fl_method_channel_new(
      messenger, "plugins.misi.app/music_kit", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      plugin->method_channel, method_call_cb, g_object_ref(plugin),
      g_object_unref);

  plugin->player_state_channel = fl_event_channel_new(
      messenger, "plugins.misi.app/music_kit/player_state",
      FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(plugin->player_state_channel,
                                       state_listen_cb, state_cancel_cb,
                                       g_object_ref(plugin), g_object_unref);

  plugin->player_queue_channel = fl_event_channel_new(
      messenger, "plugins.misi.app/music_kit/player_queue",
      FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(plugin->player_queue_channel,
                                       queue_listen_cb, queue_cancel_cb,
                                       g_object_ref(plugin), g_object_unref);

  plugin->subscription_channel = fl_event_channel_new(
      messenger, "plugins.misi.app/music_kit/music_subscription",
      FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(plugin->subscription_channel,
                                       sub_listen_cb, sub_cancel_cb,
                                       g_object_ref(plugin), g_object_unref);

  plugin->error_channel = fl_event_channel_new(
      messenger, "plugins.misi.app/music_kit/error", FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(plugin->error_channel, err_listen_cb,
                                       err_cancel_cb, g_object_ref(plugin),
                                       g_object_unref);

  g_object_unref(plugin);
}
