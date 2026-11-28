cmake_minimum_required(VERSION 3.14)

set(PROJECT_NAME "music_kit")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "music_kit_plugin")

# Attempt to locate WebView2 SDK (NuGet package or preinstalled SDK)
set(WEBVIEW2_NUGET_VERSION "1.0.2903.40")
set(WEBVIEW2_PACKAGE_DIR "${CMAKE_BINARY_DIR}/packages/Microsoft.Web.WebView2.${WEBVIEW2_NUGET_VERSION}")
set(WEBVIEW2_INCLUDE_DIR "${WEBVIEW2_PACKAGE_DIR}/build/native/include")
set(WEBVIEW2_ARCH "x64")
if(CMAKE_GENERATOR_PLATFORM MATCHES "ARM64|arm64")
  set(WEBVIEW2_ARCH "arm64")
elseif(CMAKE_SIZEOF_VOID_P EQUAL 4)
  set(WEBVIEW2_ARCH "x86")
endif()
set(WEBVIEW2_LIB_DIR "${WEBVIEW2_PACKAGE_DIR}/build/native/${WEBVIEW2_ARCH}")

find_program(NUGET_EXE NAMES nuget)
if(NOT EXISTS "${WEBVIEW2_INCLUDE_DIR}/WebView2.h" AND NUGET_EXE)
  execute_process(
    COMMAND ${NUGET_EXE} install Microsoft.Web.WebView2
            -Version ${WEBVIEW2_NUGET_VERSION}
            -OutputDirectory "${CMAKE_BINARY_DIR}/packages"
    RESULT_VARIABLE NUGET_RESULT
  )
endif()

add_library(${PLUGIN_NAME} SHARED
  "music_kit_plugin.cpp"
  "music_kit_plugin.h"
  "include/music_kit/music_kit_plugin_c_api.h"
)

apply_standard_settings(${PLUGIN_NAME})

set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter flutter_wrapper_plugin ole32 shlwapi)

if(EXISTS "${WEBVIEW2_INCLUDE_DIR}/WebView2.h" AND EXISTS "${WEBVIEW2_LIB_DIR}/WebView2LoaderStatic.lib")
  target_compile_definitions(${PLUGIN_NAME} PRIVATE MUSIC_KIT_HAS_WEBVIEW2=1)
  target_include_directories(${PLUGIN_NAME} PRIVATE "${WEBVIEW2_INCLUDE_DIR}")
  target_link_libraries(${PLUGIN_NAME} PRIVATE "${WEBVIEW2_LIB_DIR}/WebView2LoaderStatic.lib")
  set(music_kit_bundled_libraries "" PARENT_SCOPE)
elseif(EXISTS "${WEBVIEW2_INCLUDE_DIR}/WebView2.h" AND EXISTS "${WEBVIEW2_LIB_DIR}/WebView2Loader.dll.lib")
  target_compile_definitions(${PLUGIN_NAME} PRIVATE MUSIC_KIT_HAS_WEBVIEW2=1)
  target_include_directories(${PLUGIN_NAME} PRIVATE "${WEBVIEW2_INCLUDE_DIR}")
  target_link_libraries(${PLUGIN_NAME} PRIVATE "${WEBVIEW2_LIB_DIR}/WebView2Loader.dll.lib")
  set(music_kit_bundled_libraries
    "${WEBVIEW2_LIB_DIR}/WebView2Loader.dll"
    PARENT_SCOPE
  )
else()
  message(WARNING "music_kit: WebView2 SDK not found; building Windows MusicKit plugin without WebView2 runtime support. Install nuget or Microsoft.Web.WebView2 to enable.")
  target_compile_definitions(${PLUGIN_NAME} PRIVATE MUSIC_KIT_HAS_WEBVIEW2=0)
  set(music_kit_bundled_libraries "" PARENT_SCOPE)
endif()
