#include "include/web_cookie_auth/web_cookie_auth_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#if WEB_COOKIE_AUTH_HAS_WEBKITGTK
#include <libsoup/soup.h>
#include <webkit2/webkit2.h>
#endif

#include <algorithm>
#include <cctype>
#include <set>
#include <string>

#define WEB_COOKIE_AUTH_PLUGIN(obj) \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), web_cookie_auth_plugin_get_type(), \
                              WebCookieAuthPlugin))

struct _WebCookieAuthPlugin {
  GObject parent_instance;
};

G_DEFINE_TYPE(WebCookieAuthPlugin, web_cookie_auth_plugin, g_object_get_type())

#if WEB_COOKIE_AUTH_HAS_WEBKITGTK

namespace {

struct AuthSession {
  FlMethodCall* method_call = nullptr;
  GtkWidget* window = nullptr;
  WebKitWebView* webview = nullptr;
  std::string target_host;
  std::set<std::string> required_cookies;
};

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(),
                 [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  return s;
}

std::string ExtractHost(const std::string& url) {
  auto scheme_end = url.find("://");
  size_t start = scheme_end == std::string::npos ? 0 : scheme_end + 3;
  auto path_start = url.find('/', start);
  std::string authority = url.substr(
      start, path_start == std::string::npos ? std::string::npos : path_start - start);
  auto port_start = authority.find(':');
  if (port_start != std::string::npos) {
    authority = authority.substr(0, port_start);
  }
  return ToLowerAscii(authority);
}

void FinishSession(AuthSession* session, const char* cookie_header) {
  if (!session) return;
  if (session->method_call) {
    g_autoptr(FlValue) val =
        cookie_header ? fl_value_new_string(cookie_header) : fl_value_new_null();
    g_autoptr(FlMethodResponse) resp = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
    fl_method_call_respond(session->method_call, resp, nullptr);
    g_object_unref(session->method_call);
    session->method_call = nullptr;
  }
  if (session->window) {
    GtkWidget* win = session->window;
    session->window = nullptr;
    gtk_widget_destroy(win);
  }
  delete session;
}

void OnCookiesReady(GObject* source_object, GAsyncResult* res, gpointer user_data) {
  auto* session = static_cast<AuthSession*>(user_data);
  if (!session->method_call) return;

  g_autoptr(GError) error = nullptr;
  GList* cookies = webkit_cookie_manager_get_cookies_finish(
      WEBKIT_COOKIE_MANAGER(source_object), res, &error);
  if (error || !cookies) return;

  bool has_required = session->required_cookies.empty();
  std::string header;

  for (GList* l = cookies; l != nullptr; l = l->next) {
    auto* cookie = static_cast<SoupCookie*>(l->data);
    const char* name_c = soup_cookie_get_name(cookie);
    const char* val_c = soup_cookie_get_value(cookie);
    if (!name_c || !val_c) continue;
    std::string name(name_c);
    std::string value(val_c);
    if (name.empty() || value.empty()) continue;
    if (session->required_cookies.count(name)) has_required = true;
    if (!header.empty()) header += "; ";
    header += name + "=" + value;
  }

  g_list_free_full(cookies, reinterpret_cast<GDestroyNotify>(soup_cookie_free));

  if (has_required && !header.empty()) {
    FinishSession(session, header.c_str());
  }
}

void OnLoadChanged(WebKitWebView* webview, WebKitLoadEvent event, gpointer user_data) {
  if (event != WEBKIT_LOAD_FINISHED) return;
  auto* session = static_cast<AuthSession*>(user_data);
  if (!session->method_call) return;

  const char* uri = webkit_web_view_get_uri(webview);
  if (!uri) return;
  std::string current_url(uri);
  std::string host = ExtractHost(current_url);

  if (!session->target_host.empty() && host != session->target_host &&
      (host.size() <= session->target_host.size() + 1 ||
       host.compare(host.size() - session->target_host.size() - 1,
                    session->target_host.size() + 1,
                    "." + session->target_host) != 0)) {
    return;
  }

  WebKitWebContext* context = webkit_web_view_get_context(webview);
  WebKitCookieManager* cookie_manager = webkit_web_context_get_cookie_manager(context);
  webkit_cookie_manager_get_cookies(cookie_manager, uri, nullptr, OnCookiesReady, session);
}

gboolean OnWindowDelete(GtkWidget*, GdkEvent*, gpointer user_data) {
  auto* session = static_cast<AuthSession*>(user_data);
  session->window = nullptr;  // GTK will destroy it.
  FinishSession(session, nullptr);
  return FALSE;
}

}  // namespace

#endif

static void web_cookie_auth_plugin_handle_method_call(
    WebCookieAuthPlugin* self,
    FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  if (g_strcmp0(method, "signInAndGetCookies") != 0) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }

#if !WEB_COOKIE_AUTH_HAS_WEBKITGTK
  g_autoptr(FlMethodResponse) resp = FL_METHOD_RESPONSE(
      fl_method_error_response_new("UNSUPPORTED", "WebKitGTK was not found at build time.", nullptr));
  fl_method_call_respond(method_call, resp, nullptr);
#else
  FlValue* args = fl_method_call_get_args(method_call);
  if (!args || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    g_autoptr(FlMethodResponse) resp = FL_METHOD_RESPONSE(
        fl_method_error_response_new("INVALID_ARGS", "Expected map arguments.", nullptr));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  FlValue* url_val = fl_value_lookup_string(args, "url");
  FlValue* host_val = fl_value_lookup_string(args, "targetHost");
  FlValue* title_val = fl_value_lookup_string(args, "title");
  FlValue* req_val = fl_value_lookup_string(args, "requiredCookieNames");

  if (!url_val || fl_value_get_type(url_val) != FL_VALUE_TYPE_STRING) {
    g_autoptr(FlMethodResponse) resp = FL_METHOD_RESPONSE(
        fl_method_error_response_new("INVALID_ARGS", "Missing url.", nullptr));
    fl_method_call_respond(method_call, resp, nullptr);
    return;
  }

  const char* url_str = fl_value_get_string(url_val);
  const char* title_str =
      (title_val && fl_value_get_type(title_val) == FL_VALUE_TYPE_STRING)
          ? fl_value_get_string(title_val)
          : "Sign In";

  auto* session = new AuthSession();
  session->method_call = FL_METHOD_CALL(g_object_ref(method_call));
  if (host_val && fl_value_get_type(host_val) == FL_VALUE_TYPE_STRING) {
    session->target_host = ToLowerAscii(fl_value_get_string(host_val));
  }
  if (req_val && fl_value_get_type(req_val) == FL_VALUE_TYPE_LIST) {
    size_t len = fl_value_get_length(req_val);
    for (size_t i = 0; i < len; ++i) {
      FlValue* item = fl_value_get_list_value(req_val, i);
      if (item && fl_value_get_type(item) == FL_VALUE_TYPE_STRING) {
        session->required_cookies.insert(fl_value_get_string(item));
      }
    }
  }

  WebKitWebContext* context = webkit_web_context_new_ephemeral();
  session->webview = WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(context));
  g_object_unref(context);

  session->window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_title(GTK_WINDOW(session->window), title_str);
  gtk_window_set_default_size(GTK_WINDOW(session->window), 540, 720);
  gtk_container_add(GTK_CONTAINER(session->window), GTK_WIDGET(session->webview));

  g_signal_connect(session->webview, "load-changed", G_CALLBACK(OnLoadChanged), session);
  g_signal_connect(session->window, "delete-event", G_CALLBACK(OnWindowDelete), session);

  webkit_web_view_load_uri(session->webview, url_str);
  gtk_widget_show_all(session->window);
#endif
}

static void web_cookie_auth_plugin_dispose(GObject* object) {
  G_OBJECT_CLASS(web_cookie_auth_plugin_parent_class)->dispose(object);
}

static void web_cookie_auth_plugin_class_init(WebCookieAuthPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = web_cookie_auth_plugin_dispose;
}

static void web_cookie_auth_plugin_init(WebCookieAuthPlugin* self) {}

static void method_call_cb(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data) {
  WebCookieAuthPlugin* plugin = WEB_COOKIE_AUTH_PLUGIN(user_data);
  web_cookie_auth_plugin_handle_method_call(plugin, method_call);
}

void web_cookie_auth_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  WebCookieAuthPlugin* plugin = WEB_COOKIE_AUTH_PLUGIN(
      g_object_new(web_cookie_auth_plugin_get_type(), nullptr));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar),
      "dev.solsynth.groovybox/web_cookie_auth",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      channel, method_call_cb, g_object_ref(plugin), g_object_unref);

  g_object_unref(plugin);
}
