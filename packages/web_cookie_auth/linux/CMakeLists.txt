cmake_minimum_required(VERSION 3.10)

set(PROJECT_NAME "web_cookie_auth")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "web_cookie_auth_plugin")

find_package(PkgConfig REQUIRED)
pkg_check_modules(WEBKIT2GTK IMPORTED_TARGET webkit2gtk-4.1)
if(NOT WEBKIT2GTK_FOUND)
  pkg_check_modules(WEBKIT2GTK IMPORTED_TARGET webkit2gtk-4.0)
endif()

add_library(${PLUGIN_NAME} SHARED
  "web_cookie_auth_plugin.cc"
)

apply_standard_settings(${PLUGIN_NAME})

set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter)
target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::GTK)

if(WEBKIT2GTK_FOUND)
  target_compile_definitions(${PLUGIN_NAME} PRIVATE WEB_COOKIE_AUTH_HAS_WEBKITGTK=1)
  target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::WEBKIT2GTK)
else()
  message(WARNING "web_cookie_auth: webkit2gtk-4.1/4.0 not found; building without WebView support.")
  target_compile_definitions(${PLUGIN_NAME} PRIVATE WEB_COOKIE_AUTH_HAS_WEBKITGTK=0)
endif()

set(web_cookie_auth_bundled_libraries
  ""
  PARENT_SCOPE
)
