#include "gdext_api.h"
#include "gox_webview.h"

#if defined(__APPLE__)
namespace gox { void register_taa_progress(); }
#endif

#if defined(_WIN32)
#define GOX_EXPORT extern "C" __declspec(dllexport)
#else
#define GOX_EXPORT extern "C" __attribute__((visibility("default")))
#endif

namespace {

void initialize_goxrealm_webview_module(void *, GDExtensionInitializationLevel p_level) {
    if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
        return;
    }
    if (!gox::g_api.init_scene_binds()) {
        gox::gd_log_error("goxrealm_webview: failed to bind Godot scene APIs (Image/ImageTexture/Object).");
        return;
    }
    gox::GoxWebView::register_class();
#if defined(__APPLE__)
    gox::register_taa_progress();
#endif
}

void uninitialize_goxrealm_webview_module(void *, GDExtensionInitializationLevel p_level) {
    if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
        return;
    }
    if (gox::g_api.classdb_unregister_extension_class) {
#if defined(__APPLE__)
        gox::ScopedStringName progress("GoxTaaProgress");
        gox::g_api.classdb_unregister_extension_class(gox::g_api.library, progress.cptr());
#endif
        gox::ScopedStringName sn_class("GoxWebView");
        gox::g_api.classdb_unregister_extension_class(gox::g_api.library, sn_class.cptr());
    }
}

} // namespace

GOX_EXPORT GDExtensionBool goxrealm_webview_library_init(
    GDExtensionInterfaceGetProcAddress p_get_proc_address,
    GDExtensionClassLibraryPtr p_library,
    GDExtensionInitialization *r_initialization) {
    if (!p_get_proc_address || !p_library || !r_initialization) {
        return 0;
    }
    if (!gox::g_api.init(p_get_proc_address, p_library)) {
        return 0;
    }

    r_initialization->initialize = initialize_goxrealm_webview_module;
    r_initialization->deinitialize = uninitialize_goxrealm_webview_module;
    r_initialization->userdata = nullptr;
    r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    return 1;
}
