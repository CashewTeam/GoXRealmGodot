#pragma once

#import <AppKit/AppKit.h>
#include "../gdext_api.h"

namespace gox {

inline NSWindow *godot_main_window() {
    // Godot 4.8 DisplayServer.window_get_native_handle(WINDOW_HANDLE, MAIN_WINDOW_ID).
    auto singleton = reinterpret_cast<GDExtensionInterfaceGlobalGetSingleton>(g_api.get_proc("global_get_singleton"));
    ScopedStringName display("DisplayServer");
    ScopedStringName get_handle("window_get_native_handle");
    auto method = g_api.classdb_get_method_bind(display.cptr(), get_handle.cptr(), 1096425680);
    auto server = singleton(display.cptr());
    if (!server || !method) return nil;
    const int64_t window_handle = 1, main_window_id = 0;
    const GDExtensionConstTypePtr args[] = {&window_handle, &main_window_id};
    int64_t handle = 0;
    g_api.object_method_bind_ptrcall(method, server, args, &handle);
    return (__bridge NSWindow *)reinterpret_cast<void *>(handle);
}

} // namespace gox
