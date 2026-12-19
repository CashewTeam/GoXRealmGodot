cmake_minimum_required(VERSION 3.20)
project(goxrealm_webview LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

if(APPLE)
    enable_language(OBJCXX)
    set(CMAKE_OBJCXX_STANDARD 17)
    set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)
endif()

set(GOX_COMMON_SOURCES
    src/gdext_api.cpp
    src/gox_webview.cpp
    src/register_types.cpp
)

if(WIN32)
    set(GOX_PLATFORM_SOURCES src/win/webview2_backend.cpp)
elseif(APPLE)
    set(GOX_PLATFORM_SOURCES src/macos/wkwebview_backend.mm)
else()
    message(FATAL_ERROR "goxrealm_webview supports Windows (WebView2) and macOS (WKWebView).")
endif()

add_library(goxrealm_webview SHARED
    ${GOX_COMMON_SOURCES}
    ${GOX_PLATFORM_SOURCES}
)

target_include_directories(goxrealm_webview PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party/godot_api
)

if(WIN32)
    target_include_directories(goxrealm_webview PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}/third_party/webview2/include
    )
    target_compile_definitions(goxrealm_webview PRIVATE
        UNICODE
        _UNICODE
        NOMINMAX
        WIN32_LEAN_AND_MEAN
    )
    target_link_libraries(goxrealm_webview PRIVATE
        ole32
        shell32
        gdi32
        user32
        d3d11
        dxgi
        dcomp
    )
    if(MINGW)
        target_compile_options(goxrealm_webview PRIVATE -fno-devirtualize)
        target_link_libraries(goxrealm_webview PRIVATE uuid)
        target_link_options(goxrealm_webview PRIVATE
            -static
            -static-libgcc
            -static-libstdc++
        )
        set_target_properties(goxrealm_webview PROPERTIES PREFIX "")
    elseif(MSVC)
        target_compile_options(goxrealm_webview PRIVATE /W4 /EHsc /utf-8)
    endif()

    set_target_properties(goxrealm_webview PROPERTIES
        OUTPUT_NAME "goxrealm_webview"
    )
elseif(APPLE)
    set_source_files_properties(src/macos/wkwebview_backend.mm PROPERTIES
        COMPILE_FLAGS "-fobjc-arc"
    )
    target_link_libraries(goxrealm_webview PRIVATE
        "-framework WebKit"
        "-framework AppKit"
        "-framework CoreGraphics"
        "-framework Foundation"
    )
    set_target_properties(goxrealm_webview PROPERTIES
        OUTPUT_NAME "goxrealm_webview"
        MACOSX_RPATH ON
    )
endif()
